"""Prospective training interventions near RULES technology and demographic transitions."""
import json
from pathlib import Path
import sys
from collect import atomic,digest,split
from factorial import records
from late_plan import alternative
from packet_vectors import trajectory_inputs


def candidates(packets,history,days):
    by_day = {r['day']:r for r in history if r['day']>1}
    options = []
    for p in packets:
        d = p['day']
        if d<7 or d+90>days or len(p['actions'])!=2 or alternative(p)!=1:
            continue
        # Only select on the uninterrupted training timeline. Future values
        # are sampling strata, never observations passed into a model.
        path = [by_day[t] for t in range(d,min(days,d+120)+1,5)]
        if any(v['handle']!=path[0]['handle'] or v['population']<=0 or v['completed']<0 for v in path):
            raise ValueError('invalid same-country trajectory')
        if any(a['completed']>b['completed'] for a,b in zip(path,path[1:])):
            raise ValueError('completion count decreased')
        events = [v['day']-d for u,v in zip(path,path[1:]) if v['completed']>u['completed']]
        options.append(dict(seed=p['seed'],day=d,arms=2,food=1,events=events,
                            direction='activate' if not p['actions'][0][124] else 'withdraw',
                            population30=path[6]['population']-path[0]['population'],
                            hunger=path[0]['hungry_share_q16'],progress=path[0]['progress']))
    return options


def select(options,n):
    seeds = sorted({w['seed'] for w in options})
    if (len(seeds)!=12 or any(split(s)!='train' for s in seeds) or n not in (12,15,18,21)
            or len({(w['seed'],w['day']) for w in options})!=len(options)):
        raise ValueError('expected twelve independent training trajectories')
    selected = []
    for j in range(n):
        allowed = [w for w in options if sum(t['seed']==w['seed'] for t in selected)<1+j//12 and
                   all(t['seed']!=w['seed'] or abs(t['day']-w['day'])>=35 for t in selected)]
        if not allowed:
            raise ValueError('insufficient independent windows')
        def order(w):
            # Nearest 90-day completion first; prefer an event just after
            # the endpoint, where accelerating research could be observable.
            distance = min((abs(v-95) for v in w['events']),default=999)
            demo = abs(w['population30'])
            return (w['direction']!='activate',distance if j<12 else -demo,
                    -demo if j<12 else distance,-w['hunger'],-w['progress'],w['seed'],w['day'])
        selected.append(min(allowed,key=order))
    if len({w['seed'] for w in selected})!=12:
        raise ValueError('incomplete world coverage')
    return selected


def design(scan,n):
    _,proof = trajectory_inputs(scan)
    data = json.loads(scan.read_bytes())
    options = []
    for s in data['seeds']:
        options.extend(candidates([p for p in data['packets'] if p['seed']==s],records(scan,s),data['days']))
    return dict(build=data['build'],revision=data['revision'],training_only=True,release_authorized=False,
                strategy='food_transitions_v1',selected=select(options,n),process_budget=63,
                planned_processes=3*n,survey_sha256=proof['survey_sha256'],logs=proof['logs'],
                tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                       ('collect','survey','event_food','late_plan','packet_vectors','factorial','continuity')})


if __name__=='__main__':
    scan,n,out = sys.argv[1:]
    if Path(out).exists():
        raise ValueError('new registration required')
    atomic(Path(out),design(Path(scan),int(n)))
    print(digest(Path(out)))