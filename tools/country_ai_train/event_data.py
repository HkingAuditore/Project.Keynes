"""Recheck live event branches, including every RULES endpoint and the original selection."""
import json
import sys
from pathlib import Path
from collect import atomic,digest,planned_jobs
from completion_data import verify_rows
from event_food import design
from factorial import records
from late_data import check_food
from train import Q,lineage,paired_groups,utility


def transition_report(cases):
    if not cases or len({(w['seed'],w['day']) for w in cases})!=len(cases):
        raise ValueError('empty or repeated intervention')
    result = {}
    for label,part in (('all',cases),('near90',[w for w in cases if any(90<t<=105 for t in w['events'])]),
                       ('population30',[w for w in cases if w['population30']!=0])):
        if not part:
            continue
        totals = dict(windows=len(part),worlds=len({w['seed'] for w in part}),
                      better=sum(w['gain']>0 for w in part),worse=sum(w['gain']<0 for w in part))
        for i,t in enumerate((30,90)):
            totals[str(t)] = dict(same_rate=sum(w['food_bp'][0][i+1]==w['food_bp'][1][i+1] for w in part),
                                  population_changed=sum(w['pop_delta'][i]!=0 for w in part),
                                  progress_changed=sum(w['progress_delta'][i]!=0 for w in part),
                                  completed_changed=sum(w['completed_delta'][i]!=0 for w in part))
        result[label] = totals
    return result


def load(root,sha):
    scan,plan,extra = root/'scan/survey.json',root/'plan.json',root/'branches'
    spec = json.loads(plan.read_bytes())
    n = len(spec['selected'])
    if digest(plan)!=sha or design(scan,n)!=spec:
        raise ValueError('event registration changed')
    jobs = planned_jobs(plan,scan,spec['build'])
    wanted = {f'{s}-{d}' for s,d in jobs}
    before = lineage(extra)
    if (set(before)!=wanted or {p.name for p in extra.iterdir() if p.is_dir()}!=wanted
            or any(not (extra/k/'.ai-experiment').is_file() for k in wanted)):
        raise ValueError('expected all registered event groups')
    parts = paired_groups(extra)
    groups = parts['train']
    if parts['validation'] or parts['test'] or {(g.seed,g.day) for g in groups}!=set(jobs):
        raise ValueError('different training set')
    cases = []
    for g in groups:
        raw = json.loads((extra/f'{g.seed}-{g.day}/group.json').read_bytes())
        if raw['build']!=spec['revision']:
            raise ValueError('simulation build changed')
        timeline = [r for r in records(scan,g.seed) if r['day'] in (g.day,g.day+30,g.day+90)]
        effects = verify_rows(raw,jobs[g.seed,g.day],timeline)
        w, = [w for w in spec['selected'] if (w['seed'],w['day'])==(g.seed,g.day)]
        case = check_food(g,w,raw)
        if case['direction']!='activate' or case['arms']!=2:
            raise ValueError('not an isolated activation')
        case['completed_delta'] = effects[1]
        case['progress_delta'] = [a['progress']-b['progress'] for a,b in zip(raw['arms'][1][1:],raw['arms'][0][1:])]
        case['gain'] = float(utility(g.y*Q)[1])
        cases.append(case)
    if digest(plan)!=sha or design(scan,n)!=spec or before!=lineage(extra):
        raise ValueError('changed training evidence')
    return groups,dict(revision=spec['revision'],plan=sha,groups=before,cases=cases,strata=transition_report(cases),
                       training_only=True,release_authorized=False)


if __name__=='__main__':
    root = Path(sys.argv[1])
    atomic(root/'evidence.json',load(root,sys.argv[2])[1])