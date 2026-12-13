"""Compare two frozen benchmark runs including every prediction, not just chosen actions."""
import argparse
import csv
import json
import re
from pathlib import Path
from benchmark import PERF_FILES, compare_cost
from collect import atomic, digest


def recording(folder):
    paths=list(folder.glob('country_ai_record_*.csv'))
    if len(paths)!=1:
        raise ValueError(f'expected one recording: {folder}')
    with paths[0].open(encoding='utf-8-sig',newline='') as file:
        rows=list(csv.DictReader(file))
    keys=[(int(row['day']),int(row['slot'])) for row in rows]
    if not keys or len(set(keys))!=len(keys) or any('trace' not in row or None in row.values() for row in rows):
        raise ValueError(f'incomplete or duplicate decisions: {folder}')
    return digest(paths[0]),len(rows)


def compare(before,after):
    if before.resolve()==after.resolve():
        raise ValueError('expected separate benchmark runs')
    reports=[json.loads((root/'paired.json').read_text(encoding='utf8')) for root in (before,after)]
    a,b=reports
    perf_bound = any('perf_driver' in r for r in reports)
    if perf_bound:
        for r in reports:
            files = r.get('perf_driver')
            if (not isinstance(files, dict) or set(files) != set(PERF_FILES) or
                    any(not isinstance(h, str) or not re.fullmatch('[a-f0-9]{64}', h) for h in files.values()) or
                    files != a['perf_driver']):
                raise ValueError('unequal or incomplete performance driver inputs')
    # Binary code is the experimental variable. Refuse content changes,
    # asymmetric metadata or timing instrumentation in only one run.
    bound=any('native_build' in r or 'source_sha256' in r for r in reports)
    if a.get('waterfall')!=b.get('waterfall') or (bound and (
            any(not isinstance(r.get('waterfall'),bool) or
                not re.fullmatch('[A-F0-9]{64}:catalog-[A-F0-9]{64}',str(r.get('native_build',''))) or
                not isinstance(r.get('source_sha256'),str) or
                not re.fullmatch('[a-f0-9]{64}',r['source_sha256']) for r in reports) or
            a['source_sha256']!=b['source_sha256'] or a['native_build'][64:]!=b['native_build'][64:])):
        raise ValueError('unequal or incomplete benchmark inputs')
    if a['days']!=b['days'] or a['days']<10:
        raise ValueError('different or insufficient trial duration')
    trials=[{t['seed']:t for t in r['trials']} for r in reports]
    if (not trials[0] or trials[0].keys()!=trials[1].keys() or
            any(len(t)!=len(r['trials']) for t,r in zip(trials,reports))):
        raise ValueError('unpaired or duplicate seeds')
    results=[]
    for seed,left in trials[0].items():
        right=trials[1][seed]
        if left['preferences']!=right['preferences']:
            raise ValueError('different personality settings')
        for name in ('rules','shadow','linear','tiny','small'):
            old,new=left[name],right[name]
            if name!='rules' and (not old['model'] or old['model']!=new['model']):
                raise ValueError(f'model mismatch: {name}')
            first,second=[recording(root/str(seed)/name) for root in (before,after)]
            if first!=second or first[1]!=old['records'] or first[1]!=new['records']:
                raise ValueError(f'decision recording mismatch: {seed} {name}')
            delta=compare_cost(old,new)
            results.append(dict(seed=seed,mode=name,records=first[1],sha256=first[0],
                                mean_change_pct=delta['mean_change_pct'],p95_change_pct=delta['p95_change_pct']))
    return dict(days=a['days'],results=results,release_authorized=False,content_bound=bound,perf_bound=perf_bound,
                native_builds=[r.get('native_build') for r in reports],source_sha256=a.get('source_sha256'))


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('before',type=Path)
    p.add_argument('after',type=Path)
    args=p.parse_args()
    atomic(args.after/'equivalence.json',compare(args.before,args.after))
