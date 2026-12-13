"""Audit a research-weights-only candidate against an older, unlabeled RULES survey."""
import json
import sys
from pathlib import Path
from collect import atomic,digest,split
from factorial import records
from packet_vectors import trajectory_inputs


def added(old,new):
    if new==old:
        return None
    a,b = old['actions'],new['actions']
    if (new['baseline']!=0 or len(b)!=len(a)+1 or len(b)>16 or sum(r[0]==4 for r in b)>4
            or dict(new,actions=a)!=old):
        raise ValueError('unexpected packet change')
    ids = [i for i,r in enumerate(b) if r not in a]
    if len(ids)!=1 or b[:ids[0]]+b[ids[0]+1:]!=a:
        raise ValueError('lost or reordered alternatives')
    index = ids[0]
    x = b[index]
    if (len(x)!=164 or x[0]!=4 or x[1:129]!=a[0][1:129] or x[133:]!=a[0][133:]
            or any(a[0][129:133]) or min(x[129:133])<0 or not 4093<=sum(x[129:133])<=4096
            or not x[120] or not x[121] or not (x[41] or (x[122] and (x[42] or x[43])))
            or x[129:133]==x[79:83]):
        raise ValueError('expected a funded weight-only comparison')
    return index


def plan(old,new):
    _,before = trajectory_inputs(old)
    _,after = trajectory_inputs(new)
    source,scan = [json.loads(p.read_bytes()) for p in (old,new)]
    if (scan['days']!=source['days'] or not set(scan['seeds'])<=set(source['seeds'])
            or any(split(s)!='train' for s in scan['seeds'])):
        raise ValueError('unmatched training worlds')
    selected,coverage = [],[]
    for seed in scan['seeds']:
        if [dict(r,trace='') for r in records(old,seed)]!=[dict(r,trace='') for r in records(new,seed)]:
            raise ValueError('different RULES observation')
        a,b = [[p for p in d['packets'] if p['seed']==seed] for d in (source,scan)]
        if len(a)!=len(b):
            raise ValueError('changed decision schedule')
        changes = []
        for left,right in zip(a,b):
            i = added(left,right)
            if i is not None:
                changes.append(dict(seed=seed,day=right['day'],arms=len(right['actions']),weight_arm=i))
        possible = [v for v in changes if v['day']+90<=scan['days'] and v['arms']==6]
        if not possible or possible[-1]['day']-possible[0]['day']<90:
            raise ValueError('need non-overlapping early and late samples')
        selected.extend((possible[0],possible[-1]))
        coverage.append(dict(seed=seed,packets=len(b),added=len(changes)))
    return dict(build=scan['build'],revision=scan['revision'],survey_sha256=after['survey_sha256'],
                before=before,after=after,coverage=coverage,selected=sorted(selected,key=lambda v:(v['day'],v['seed'])),
                process_budget=42,planned_processes=sum(w['arms']+1 for w in selected),
                tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                       ('lane_plan','collect','continuity','packet_vectors','research_views','survey','factorial')},
                training_only=True,release_authorized=False)


if __name__=='__main__':
    old,new,out = map(Path,sys.argv[1:])
    if out.exists():
        raise ValueError('fresh registration required')
    atomic(out,plan(old,new))
    print(digest(out))