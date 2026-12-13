"""Training-only diagnostic. Future RULES observations are never model inputs or treatment effects."""
import argparse
import hashlib
from collections import Counter
import json
from pathlib import Path
from collect import atomic
from feature_spec import NAMES, SCHEMA
from survey import packets


def windows(seed, days, records, expected, horizon):
    if horizon not in (30,90) or packets(seed,days,records)!=expected:
        raise ValueError('unsupported horizon or changed survey')
    states={p['day']:p['actions'][0][4:] for p in expected}
    result=[]
    by_day={r['day']:r for r in records if r['day']>1}
    for day,x in states.items():
        if day+horizon>days:
            continue
        # Same country publishes at five-day intervals. Missing intermediate
        # observations make the first delivery unknowable, not zero days.
        dates=range(day,day+horizon+1,5)
        timeline=[by_day[t] for t in dates]
        if any(r['handle']!=timeline[0]['handle'] for r in timeline):
            raise ValueError('country changed')
        totals=[r['completed'] for r in timeline]
        if any(t not in states for t in dates) or any(type(v)!=int or v<0 for v in totals):
            continue
        if totals!=sorted(totals):
            raise ValueError('completion count regressed')
        supply=('missing' if not x[118] else 'delivery' if x[41] else
                'offered_or_stocked' if x[38] or x[39] else 'no_signal')
        known=all(states[t][118] for t in dates)
        delivered=next((t-day for t in dates if t>day and states[t][41]),None) if known else None
        result.append(dict(seed=seed,day=day,slot=timeline[0]['slot'],supply=supply,
                           market_q12={NAMES[i]:x[i] for i in range(38,45)} if x[118] else None,
                           completed=totals[-1]-totals[0],delivery_window_observed=known,
                           first_delivery_days=delivered,
                           first_completion_days=next((t-day for t,n in zip(dates,totals) if n>totals[0]),None)))
    return result


def report(path):
    raw=path.read_bytes()
    data=json.loads(raw)
    seeds=data['seeds']
    if (not seeds or any(type(s)!=int or s<=0 for s in seeds) or type(data['days'])!=int
            or seeds!=sorted(set(seeds)) or seeds!=sorted({p['seed'] for p in data['packets']})):
        raise ValueError('invalid survey seeds')
    observations={30:[],90:[]}
    logs={}
    for seed in seeds:
        file=path.parent/str(seed)/'survey.log'
        content=file.read_bytes()
        logs[seed]=hashlib.sha256(content).hexdigest()
        text=content.decode('utf8',errors='replace')
        if 'SCRIPT ERROR:' in text or ', 0 failures' not in text:
            raise ValueError('survey failed')
        rows=[json.loads(line[10:]) for line in text.splitlines() if line.startswith('AI_SURVEY=')]
        expected=[p for p in data['packets'] if p['seed']==seed]
        for horizon,items in observations.items():
            items.extend(windows(seed,data['days'],rows,expected,horizon))
    summary={}
    for h,items in observations.items():
        summary[h]={key:dict(windows=count,with_completion=sum(r['completed']>0 for r in items if r['supply']==key))
                    for key,count in Counter(r['supply'] for r in items).items()}
    return dict(feature_schema=SCHEMA,training_only=True,release_authorized=False,
                survey_sha256=hashlib.sha256(raw).hexdigest(),logs=logs,summary=summary,windows=observations)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('survey',type=Path)
    parser.add_argument('out',type=Path)
    args=parser.parse_args()
    atomic(args.out,report(args.survey))