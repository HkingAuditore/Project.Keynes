"""Measure non-additivity from four real branches, never from imputed labels."""
import json
import sys
from pathlib import Path
import numpy as np
from audit import check_lineage,decode
from collect import atomic,digest,planned_jobs
from completion_data import verify_rows
from factorial import design,records
from packet_vectors import trajectory_inputs
from train import Q,infer,lineage,paired_groups,utility


def check_rules(old,new):
    before,after = [json.loads(p.read_bytes()) for p in (old,new)]
    trajectory_inputs(old)
    trajectory_inputs(new)
    if any(before[k]!=after[k] for k in ('days','seeds')):
        raise ValueError('different survey populations')
    for seed in after['seeds']:
        a,b = [[dict(row,trace='') for row in records(scan,seed)] for scan in (old,new)]
        if a!=b:
            raise ValueError('changed RULES observations')
    added = 0
    for a,b in zip(before['packets'],after['packets'],strict=True):
        if a==b:
            continue
        if b['actions'][-1][0]!=6 or dict(b,actions=b['actions'][:-1])!=a:
            raise ValueError('altered initial options or baseline')
        added += 1
    return dict(packets=len(after['packets']),appended=added,previous=digest(old))


def effects(values,mask):
    values = np.asarray(values,dtype=float)
    if values.shape!=(4,32) or mask.shape!=(32,) or not np.isfinite(values[:,mask]).all():
        raise ValueError('incomplete factorial data')
    y = np.where(mask,values,np.nan)
    scores = utility(y)
    scores -= scores[0]
    interaction = y[3]-y[1]-y[2]+y[0]
    return dict(scores=scores.tolist(),best=int(scores.argmax()),
                interaction=float(scores[3]-scores[1]-scores[2]),
                interaction_q12=[float(v) if ok else None for v,ok in zip(interaction,mask)])


def audit(root,models,sha,original):
    check_lineage(original,models)
    parent = digest(models/'report.json')
    scan,plan,extra = root/'newscan/survey.json',root/'factor.json',root/'factorbranches'
    spec = json.loads(plan.read_bytes())
    if digest(plan)!=sha or design(scan,models)!=spec:
        raise ValueError('changed registered inputs')
    jobs = planned_jobs(plan,scan,spec['build'])
    if set(s for s,d in jobs) & {int(k.split('-')[0]) for k in lineage(original)}:
        raise ValueError('factorial world already in parent data')
    frozen = lineage(extra)
    if (set(frozen)!={f'{s}-{d}' for s,d in jobs} or any(extra.glob('*/no_choice.json'))
            or not all((extra/name/'.ai-experiment').is_file() for name in frozen)):
        raise ValueError('expected complete live branches')
    groups = paired_groups(extra)['train']
    if {(g.seed,g.day) for g in groups}!=set(jobs):
        raise ValueError('incorrect training sample')
    order = ['hold','business','food','joint']
    report = dict(training_only=True,release_authorized=False,order=order,groups=frozen,
                  protocol=sha,parent=parent,rules=check_rules(root/'scan/survey.json',scan),windows=[])
    for g in groups:
        d,s = g.day,g.seed
        raw = json.loads((extra/f'{s}-{d}/group.json').read_bytes())
        if raw['build']!=spec['revision']:
            raise ValueError('mixed simulator revisions')
        verify_rows(raw,jobs[s,d],[r for r in records(scan,s) if r['day'] in (d,d+30,d+90)])
        w = next(p for p in spec['selected'] if p['seed']==s and p['day']==d)
        ids = [w['indices'][k] for k in order]
        mask = np.isfinite(g.y[ids]).all(axis=0)
        actual = effects(g.y[ids]*Q,mask)
        window = dict(seed=s,day=d,actual=actual,models={})
        for name in spec['models']:
            q,bounds,_ = decode((models/(name+'.pkml')).read_bytes())
            prediction = effects(infer(q,g.x)[ids],mask)
            prediction['unsupported_columns'] = np.flatnonzero(((g.x<bounds[0])|(g.x>bounds[1])).any(0)).tolist()
            prediction['forced_regret'] = max(actual['scores'])-actual['scores'][prediction['best']]
            window['models'][name] = prediction
        report['windows'].append(window)
    check_lineage(original,models)
    if (digest(models/'report.json')!=parent or digest(plan)!=sha or design(scan,models)!=spec
            or lineage(extra)!=frozen):
        raise ValueError('experiment changed during audit')
    return report


if __name__=='__main__':
    root,models,sha,original = sys.argv[1:]
    atomic(Path(root)/'factor_audit.json',audit(Path(root),Path(models),sha,Path(original)))