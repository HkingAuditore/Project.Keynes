"""Stratify training worlds by RULES completion events, never by treatment effects."""
import argparse
import json
from pathlib import Path
from collect import atomic, digest, planned_jobs, split
from survey import packets


def windows(seed,days,records,expected,exclude):
    if split(seed)!='train' or packets(seed,days,records)!=expected:
        raise ValueError('training survey differs from logs')
    by_day={r['day']:r for r in records if r['day']>1}
    options=[]
    for item in expected:
        day=item['day']
        actions=item['actions']
        if (seed,day) in exclude or not {2,4}.issubset(a[0] for a in actions):
            continue
        if day+90>days:
            continue
        rows=[by_day[d] for d in (day,day+30,day+90)]
        if any(r['handle']!=rows[0]['handle'] or not r['population'] for r in rows):
            continue
        counts=[r['completed'] for r in rows]
        if any(type(v)!=int or v<0 for v in counts):
            continue
        if counts!=sorted(counts):
            raise ValueError('completed technology total decreased')
        if counts[-1]>counts[0]:
            options.append(dict(seed=seed,day=day,arms=len(actions),
                                horizon=30 if counts[1]>counts[0] else 90,
                                stock=bool(actions[0][4+37]),rules_completed=counts))
    return options


def choose(options,budget):
    # One window per world. Balance early/late events and supply states.
    chosen=[]
    left=budget
    while True:
        candidates=[r for r in options if r['arms']+1<=left and
                    all(x['seed']!=r['seed'] for x in chosen)]
        if not candidates:
            break
        def priority(r):
            return (sum(x['horizon']==r['horizon'] for x in chosen),
                    sum(x['stock']==r['stock'] for x in chosen),
                    r['seed'],r['day'])
        pick=min(candidates,key=priority)
        chosen.append(pick)
        left-=pick['arms']+1
    if not chosen:
        raise ValueError('no complete research window fits budget')
    return dict(process_budget=budget,planned_processes=budget-left,selected=chosen)


def schedule(survey,base,budget):
    data=json.loads(survey.read_text(encoding='utf8'))
    exclude=planned_jobs(base,survey,data['build'])
    if sorted({p['seed'] for p in data['packets']})!=data['seeds']:
        raise ValueError('survey seed mismatch')
    options=[]
    hashes={}
    for seed in data['seeds']:
        if split(seed)!='train':
            raise ValueError('training worlds only')
        path=survey.parent/str(seed)/'survey.log'
        text=path.read_text(encoding='utf8',errors='replace')
        if 'SCRIPT ERROR:' in text or ', 0 failures' not in text:
            raise ValueError('invalid survey log')
        records=[json.loads(l[10:]) for l in text.splitlines() if l.startswith('AI_SURVEY=')]
        expected=[p for p in data['packets'] if p['seed']==seed]
        options.extend(windows(seed,data['days'],records,expected,exclude))
        hashes[str(seed)]=digest(path)
    return dict(build=data['build'],survey_sha256=digest(survey),base_sha256=digest(base),
                logs=hashes,eligible=len(options),**choose(options,budget))


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('survey',type=Path)
    p.add_argument('base',type=Path)
    p.add_argument('out',type=Path)
    p.add_argument('--budget',type=int,required=True)
    args=p.parse_args()
    atomic(args.out,schedule(args.survey,args.base,args.budget))
