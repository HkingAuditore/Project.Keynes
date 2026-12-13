"""Verify restored world evidence before allowing any empirical support changes."""
import json
from pathlib import Path
import sys
import numpy as np
from collect import atomic,digest,planned_jobs,split
from completion_data import verify_rows
from factorial import records
from food_context import decode
from late_plan import alternative,design
from sample_plan import coverage,limits
from train import lineage,paired_groups


def envelope(parent,groups,excluded=None):
    if (not groups or len({(g.seed,g.day) for g in groups})!=len(groups)
            or any(split(g.seed)!='train' for g in groups)):
        raise ValueError('unique labeled training groups required')
    rows = [g.x for g in groups if g.seed!=excluded]
    if not rows:
        raise ValueError('no independent support observations')
    x = np.vstack([parent,*rows])
    if x.dtype.kind!='i' or x.max()>32767 or x.min() < -32768 or x[:,119].any():
        raise ValueError('invalid observed support')
    return np.stack([x.min(0),x.max(0)])


def cross_coverage(data,parent,groups):
    packets = [p for p in data['packets'] if 165<=p['day']<=data['days']-90]
    low,high = limits(packets)
    seeds = np.array([p['seed'] for p in packets])
    before = coverage(low,high,parent)
    folds = []
    for seed in sorted(set(seeds.tolist())):
        box = envelope(parent,groups,seed)
        idx = seeds==seed
        folds.append(dict(seed=seed,before=coverage(low[idx],high[idx],parent),
                          after=coverage(low[idx],high[idx],box)))
    supported = sum(f['after']['supported'] for f in folds)
    return dict(before=before,folds=folds,cross_supported=supported,
                pooled=coverage(low,high,envelope(parent,groups)))


def check_food(group,w,raw):
    f = w['food']
    if ((group.seed,group.day)!=(w['seed'],w['day']) or f!=alternative(raw)
            or len(group.x)!=w['arms'] or raw['baseline']!=group.baseline):
        raise ValueError('incorrect late intervention')
    arm,base = raw['arms'][f],raw['arms'][0]
    if [base[0]['food_subsidy_bp'],arm[0]['food_subsidy_bp']]!={'activate':[0,-3000],
            'withdraw':[-3000,0]}[w['direction']]:
        raise ValueError('unchanged or reversed intervention')
    return dict(**w,pop_delta=[a['population']-b['population'] for a,b in zip(arm[1:],base[1:])],
                food_bp=[[r['food_subsidy_bp'] for r in rows] for rows in (base,arm)])


def load(root,source,expected):
    scan,plan,extra = root/'scan/survey.json',root/'plan.json',root/'branches'
    spec = json.loads(plan.read_bytes())
    if digest(plan)!=expected or design(scan,source)!=spec:
        raise ValueError('late sampling registration changed')
    jobs = planned_jobs(plan,scan,spec['build'])
    before = lineage(extra)
    wanted = {f'{s}-{d}' for s,d in jobs}
    if (set(before)!=wanted or {p.name for p in extra.iterdir() if p.is_dir()}!=wanted
            or any(not (extra/k/'.ai-experiment').is_file() for k in wanted)):
        raise ValueError('incomplete live groups')
    parts = paired_groups(extra)
    groups = parts['train']
    if parts['test'] or parts['validation'] or {(g.seed,g.day) for g in groups}!=set(jobs):
        raise ValueError('different late group set')
    cases = []
    for g in groups:
        raw = json.loads((extra/f'{g.seed}-{g.day}/group.json').read_bytes())
        if raw['build']!=spec['revision']:
            raise ValueError('wrong simulation revision')
        rows = [r for r in records(scan,g.seed) if r['day'] in (g.day,g.day+30,g.day+90)]
        verify_rows(raw,jobs[g.seed,g.day],rows)
        w, = [w for w in spec['selected'] if (w['seed'],w['day'])==(g.seed,g.day)]
        cases.append(check_food(g,w,raw))
    bounds = decode((source/'cautious/tiny.pkml').read_bytes())[1]
    support = cross_coverage(json.loads(scan.read_bytes()),bounds,groups)
    if (support['before']!=spec['late_before'] or digest(plan)!=expected or lineage(extra)!=before
            or design(scan,source)!=spec):
        raise ValueError('late evidence changed')
    return groups,dict(training_only=True,release_authorized=False,revision=spec['revision'],
                       groups=before,plan=expected,cases=cases,support=support)


if __name__=='__main__':
    root,source,sha = sys.argv[1:]
    atomic(Path(root)/'evidence.json',load(Path(root),Path(source),sha)[1])