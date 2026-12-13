"""Paired training experiment: masked Huber vs regret gradient and/or first-pick stopping."""
import argparse
from collections import Counter
import json
from pathlib import Path

import numpy as np
from collect import atomic, digest
from land_network import DISABLED, OBJECTIVES, run
from late_train import summary


def check_case(case, reference):
    row = case['full']
    targets = case['targets']
    scores, actual = row['scores'], row['actual']
    if (targets != reference['targets'] or len(scores)!=len(targets) or len(actual)!=len(scores)
            or any(row[k]!=reference['full'][k] for k in ('seed','day','baseline','actual','outside','arms'))
            or row['margin']!=DISABLED or row['chosen']!=row['baseline']
            or row['reason']!=('unsupported' if row['outside'] else 'margin')
            or len(case['forced_safety_vs_rules'])!=4 or not np.isfinite(case['forced_safety_vs_rules']).all()):
        raise ValueError('different inputs, outcome labels or intervention')
    pick = min(range(len(scores)),key=lambda i:(-scores[i],*targets[i]))
    if (pick!=row['forced'] or row['forced_gain']!=actual[pick]-actual[row['baseline']]
            or row['forced_regret']!=max(actual)-actual[pick]):
        raise ValueError('incorrect first-pick result')


def compare(reports):
    if set(reports)!=set(OBJECTIVES):
        raise ValueError('all four objective arms required')
    base = reports['huber']
    models = base['models']
    seeds = [r['held'] for r in base['folds']]
    if len(seeds)<4 or sorted(set(seeds))!=seeds or set(models)!={'zero','linear','tiny','small'}:
        raise ValueError('missing controls or invalid folds')
    results = {}
    for objective, report in reports.items():
        if (report['objective']!=objective or report['training_only'] is not True
                or report['release_authorized'] is not False or report['calibration'] is not None
                or report['held_out_scope']!='whole_network' or set(report['models'])!=set(models)
                or any(report[k]!=base[k] for k in ('domain','source_sha','catalog_sha','tools','coverage','evidence'))
                or any(report['models'][name]!=models[name] for name in ('zero','linear'))):
            raise ValueError('unmatched experiment or changed controls')
        for i,(a,b) in enumerate(zip(base['folds'],report['folds'],strict=True)):
            held, stop = seeds[i],seeds[(i+1)%len(seeds)]
            if report['domain']=='coverage':
                expected = sorted([list(map(int,k.split('-'))) for source in report['evidence'].values()
                                   for k in source if int(k.split('-')[0]) not in (held,stop)])
                if b.get('fit_dates')!=expected:
                    raise ValueError('different fitting dates or leakage')
            if (b['held']!=held or b['stop']!=stop or b['training']!=sorted(set(seeds)-{held,stop})
                    or any(a['models'][name]!=b['models'][name] for name in ('zero','linear'))):
                raise ValueError('changed fitting split or baseline weights')
        results[objective] = {}
        for name, entry in report['models'].items():
            cases = entry['cases']
            rows = [c['full'] for c in cases]
            if sorted({r['seed'] for r in rows})!=seeds or summary(rows)!=entry['full']:
                raise ValueError('missing world or stale summary')
            for case, reference in zip(cases,models['zero']['cases'],strict=True):
                check_case(case,reference)
            changed = sum(a['forced']!=b['full']['forced'] for a,b in zip(rows,models[name]['cases'],strict=True))
            safe = np.asarray([c['forced_safety_vs_rules'] for c in cases])
            results[objective][name] = dict(**entry['full'], changes_vs_huber=changed,
                forced_wins=sum(r['forced_gain']>0 for r in rows),
                worst_gain=min(r['forced_gain'] for r in rows),
                forced_kinds=dict(Counter(str(c['targets'][c['full']['forced']][0]) for c in cases)),
                lower_population=(safe[:,::2]<0).sum(0).tolist(), higher_hunger=(safe[:,1::2]>0).sum(0).tolist())
    return dict(training_only=True,release_authorized=False,domain=base['domain'],
                source=base['source_sha'],seeds=seeds,objectives=results)


def experiment(out, **kwargs):
    out.mkdir(exist_ok=False)
    hashes, reports = {}, {}
    for objective in OBJECTIVES:
        folder = out/objective
        hashes[objective] = run(folder,objective=objective,**kwargs)
        reports[objective] = json.loads((folder/'report.json').read_bytes())
        print(objective,hashes[objective],flush=True)
    result = compare(reports)
    if any(digest(out/k/'report.json')!=v for k,v in hashes.items()):
        raise ValueError('objective reports changed during experiment')
    atomic(out/'comparison.json',dict(**result, reports=hashes, tool=digest(Path(__file__))))
    return digest(out/'comparison.json')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('domain',choices=('land','economy','coverage'))
    parser.add_argument('manifest',type=Path)
    parser.add_argument('sha',type=str.lower)
    parser.add_argument('catalog',type=Path)
    parser.add_argument('catalog_sha',type=str.lower)
    parser.add_argument('out',type=Path)
    parser.add_argument('roots',nargs='+',type=Path)
    print(experiment(**vars(parser.parse_args())))
