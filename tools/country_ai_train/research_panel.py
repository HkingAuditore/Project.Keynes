"""Verify an entire frozen validation cohort against published technology state."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
from time import monotonic
from types import SimpleNamespace
import numpy as np
from balanced_validation import check_protocol
from collect import atomic, digest, revision, sample_log
from coverage_audit import pinned
from lane_audit import weight_delta
from rank_panel import verified
from replay_research import replay
from research import measure
from research_views import check_series, compare_views
from train import lineage
from verify_land_network import inventory


def required(group):
    ids=[i for i,k in enumerate(group.kinds) if k==4]
    if not ids or group.baseline not in (0,1) or group.kinds[group.baseline]!=group.baseline:
        raise ValueError('expected research alternatives and a rule reference')
    return [group.baseline,*ids]


def read_arm(folder,g,i,expected):
    log=folder/f'arm{i}.log'
    if sample_log(log)!=expected:
        raise ValueError('observations differ from original policy')
    rows=[json.loads(s[12:]) for s in log.read_text(encoding='utf8',errors='replace').splitlines()
          if s.startswith('AI_RESEARCH=')]
    series=check_series(rows,g.day,expected[0]['handle'],g.targets[i][1],g.x[i,159])
    if series!=json.loads((folder/f'arm{i}.json').read_bytes()):
        raise ValueError('research vectors differ from published log')
    return series


def compare(base,alt,target):
    result=[]
    for a,b in zip(base,alt,strict=True):
        row=compare_views(a,b,target)
        # A completed or removed node can reset progress. Only subtract while queued.
        row['target_delta']=(row['target_progress'][1]-row['target_progress'][0]
                             if row['target_states']==[3,3] else None)
        for field in ('completed_total','consumed_total','purchased_total','technology_points_stock'):
            row[field+'_delta']=b[field]-a[field]
        row['changed_weights']=a['domain_weights_bp']!=b['domain_weights_bp']
        result.append(row)
    return result


def inspect(g,raw,dest):
    ids=required(g)
    if {f.name for f in dest.iterdir()}!={f'arm{i}.{ext}' for i in ids for ext in ('json','log')}:
        raise ValueError('unexpected or incomplete replay files')
    series={i:read_arm(dest,g,i,raw['arms'][i]) for i in ids}
    base=series[g.baseline]
    case=measure(g,raw['arms'])
    case['rules']=[{k:v[k] for k in ('day','heads','technology_points_stock','purchased_total',
                                     'consumed_total','progress_total','completed_total')} for v in base]
    for item in case['alternatives']:
        i=item['arm']
        item['same_labels']=np.array_equal(g.y[i],g.y[g.baseline],equal_nan=True)
        target=g.targets[i][1]
        alt=series[i]
        if item['operation']=='weights': item['allocation']=weight_delta(base[0],alt[0],g.x[i])
        if item['operation']=='move':
            lane=int(g.x[i,144])//1024-1
            if alt[0]['technology_states'][target]==3 and alt[0]['heads'][lane]!=target:
                raise ValueError('MOVE target not at the intended queue head')
        item['published']=compare(base,alt,target)
    return case


def summarize(cases):
    summary={}
    for op in sorted({a['operation'] for c in cases for a in c['alternatives']}):
        items=[a for c in cases for a in c['alternatives'] if a['operation']==op]
        counts=[]
        for j in range(3):
            observations=[a['published'][j] for a in items]
            counts.append({k:sum(bool(row[k]) for row in observations) for k in
                ('changed_heads','changed_weights','changed_progress','changed_states','progress_total_delta',
                 'completed_total_delta','purchased_total_delta','consumed_total_delta','technology_points_stock_delta')})
        summary[op]=dict(arms=len(items),same_labels=sum(a['same_labels'] for a in items),by_endpoint=counts)
    return dict(worlds=len(cases),operations=summary,
                rules_no_consumption=sum(c['rules'][0]['consumed_total']==c['rules'][2]['consumed_total'] for c in cases),
                rules_no_purchase=sum(c['rules'][0]['purchased_total']==c['rules'][2]['purchased_total'] for c in cases))


def identity(project,build,proof):
    return dict(build=build,revision=revision(project,build),
                probe=digest(project/'tests/game/country_ai_research_probe.gd'),groups=proof,
                validation_only=True,release_authorized=False,replay=digest(Path(__file__).with_name('replay_research.py')))


def run(root,project,protocol_sha,report_sha,folder,build,*,godot=None,plan_sha=None):
    start=monotonic()
    spec=json.loads(pinned(root/'frozen/protocol.json',protocol_sha))
    check_protocol(spec)
    report=json.loads(pinned(root/'results/report.json',report_sha))
    capture=root/'validation'
    groups,proof=verified(capture,spec)
    plan=identity(project,build,proof)
    if (plan['revision']!=spec['build'] or report['protocol']!=protocol_sha or report['groups']!=proof
            or report['validation_only'] is not True or report['release_authorized'] is not False):
        raise ValueError('different validation cohort or version')
    file=folder/'plan.json'
    if godot:
        folder.mkdir(exist_ok=False)
        atomic(file,plan)
        plan_sha=digest(file)
        print(plan_sha,flush=True)
        def job(g):
            key=f'{g.seed}-{g.day}'
            raw=json.loads((capture/key/'group.json').read_bytes())
            dest=folder/key
            dest.mkdir()
            args=SimpleNamespace(godot=godot,project=project,out=dest,folder=capture/key,save_hash=raw['hash'])
            for i in required(g):
                if monotonic()-start>960: raise TimeoutError('replay budget exhausted')
                if identity(project,build,proof)!=plan: raise ValueError('changed driver')
                series=replay(args,g,i,raw['arms'][i])
                atomic(dest/f'arm{i}.json',series)
                print(key,i,flush=True)
        with ThreadPoolExecutor(4) as pool: list(pool.map(job,groups))
    if (json.loads(pinned(file,plan_sha))!=plan or {p.name for p in folder.iterdir()}!=set(proof)|{'plan.json'}):
        raise ValueError('unmatched plan or incomplete replay')
    files=inventory(folder)
    cases=[]
    for g in groups:
        key=f'{g.seed}-{g.day}'
        cases.append(inspect(g,json.loads((capture/key/'group.json').read_bytes()),folder/key))
    if inventory(folder)!=files or lineage(capture)!=proof or identity(project,build,proof)!=plan:
        raise ValueError('changed inputs during replay audit')
    return dict(protocol=protocol_sha,report=report_sha,plan=plan_sha,files=files,summary=summarize(cases),
                cases=cases,validation_only=True,release_authorized=False,tool=digest(Path(__file__)))


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ('root','project','protocol_sha','report_sha','folder','build','out'):
        parser.add_argument(name,type=str if name=='build' else str.lower if name.endswith('sha') else Path)
    mode=parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--godot')
    mode.add_argument('--plan-sha',type=str.lower)
    args=vars(parser.parse_args())
    out=args.pop('out')
    if out.exists() or out.resolve().is_relative_to(args['folder'].resolve()):
        parser.error('new report outside replay folder required')
    atomic(out,run(**args))
    print(digest(out))
