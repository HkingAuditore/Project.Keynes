"""Bind paired outcomes to training-only surveys and committed date +30/+90 endpoints."""
import json
from pathlib import Path
import sys
import numpy as np
from collect import atomic,digest,planned_jobs,split
from completion_data import verify_rows
from factorial import records
from population_plan import design
from train import Q,lineage,paired_groups,utility


def summarize(group,g,window):
    ids = window['indices']
    if (split(g.seed)!='train' or (window['seed'],window['day'])!=(g.seed,g.day)
            or g.baseline!=0 or ids['hold']!=0 or len(g.x)!=window['arms']
            or not np.isfinite(g.y[:,[0,16]]).all()):
        raise ValueError('unmatched population window')
    pops = np.array([[r['population'] for r in arm] for arm in group['arms']])
    if (pops.dtype.kind!='i' or pops.shape!=(len(g.x),3) or pops.min()<0
            or not (pops[:,0]==pops[0,0]).all() or pops[0,0]<=0
            or pops[0].tolist()!=[window['rules_population'][k] for k in (0,6,18)]):
        raise ValueError('bad population timeline')
    diffs = pops[:,1:]-pops[0,1:]
    if not np.allclose(g.y[:,[0,16]],diffs/pops[0,0],rtol=0,atol=1e-12):
        raise ValueError('labels disagree with paired counts')
    food = ids['food']
    if (g.kinds[food]!=3 or g.x[0,120]!=-1228 or g.x[food,120]!=0
            or not np.array_equal(g.x[food,121:],g.x[0,121:])):
        raise ValueError('withdrawal not isolated')
    for i,arm in enumerate(group['arms']):
        if arm[0]['food_subsidy_bp']!=(-3000 if g.x[i,120]==-1228 else 0):
            raise ValueError('submitted subsidy differs from action')
    gains = utility(g.y)*Q
    return dict(seed=g.seed,day=g.day,role=window['role'],population=pops.tolist(),
                delta=diffs.tolist(),food=food,food_delta=diffs[food].tolist(),
                subsidy_bp={label:[r['food_subsidy_bp'] for r in group['arms'][i]]
                            for label,i in (('hold',0),('withdraw',food))},
                hunger_delta_pp=(g.y[food,[1,17]]*100).tolist(),
                satisfaction_delta_pp=(g.y[food,[2,18]]*100).tolist(),
                gain_q12=gains.tolist(),kinds=list(g.kinds),best=int(gains.argmax()))


def load(root,folder,expected):
    scan,plan,extra = root/'scan/survey.json',root/'plan.json',root/'branches'
    spec = json.loads(plan.read_bytes())
    if digest(plan)!=expected or design(scan,folder,spec['parent'])!=spec:
        raise ValueError('population registration drift')
    jobs = planned_jobs(plan,scan,spec['build'])
    before = lineage(extra)
    wanted = {f'{s}-{d}' for s,d in jobs}
    if (not wanted or set(before)!=wanted or {p.name for p in extra.iterdir() if p.is_dir()}!=wanted
            or any(not (extra/k/'.ai-experiment').is_file() for k in wanted)):
        raise ValueError('missing live experiments')
    parts = paired_groups(extra)
    if parts['test'] or parts['validation'] or {(g.seed,g.day) for g in parts['train']}!=set(jobs):
        raise ValueError('nontraining or unmatched groups')
    cases = []
    for g in parts['train']:
        raw = json.loads((extra/f'{g.seed}-{g.day}/group.json').read_bytes())
        if raw['build']!=spec['revision']:
            raise ValueError('changed simulation')
        rows = [r for r in records(scan,g.seed) if r['day'] in (g.day,g.day+30,g.day+90)]
        verify_rows(raw,jobs[g.seed,g.day],rows)
        window, = [w for w in spec['selected'] if w['seed']==g.seed]
        cases.append(summarize(raw,g,window))
    if lineage(extra)!=before or digest(plan)!=expected or design(scan,folder,spec['parent'])!=spec:
        raise ValueError('sources changed while reading labels')
    return parts['train'],dict(training_only=True,release_authorized=False,plan=expected,parent=spec['parent'],
                               groups=before,cases=cases,revision=spec['revision'])


if __name__=='__main__':
    root,folder,sha = sys.argv[1:]
    atomic(Path(root)/'population.json',load(Path(root),Path(folder),sha)[1])