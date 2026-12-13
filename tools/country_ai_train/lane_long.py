"""Select one late, pre-completion training packet per world from RULES only."""
from pathlib import Path
import json
import sys
from collect import atomic,digest
from factorial import records
from lane_plan import added
from packet_vectors import trajectory_inputs


def design(scan):
    _,proof = trajectory_inputs(scan)
    data = json.loads(scan.read_bytes())
    selected = []
    for seed in data['seeds']:
        by_day = {r['day']:r for r in records(scan,seed) if r['day']>1}
        options = []
        for p in data['packets']:
            d = p['day']
            if p['seed']!=seed or d<=365 or d+90>data['days'] or len(p['actions'])!=6 or p['baseline']:
                continue
            for i,x in enumerate(p['actions']):
                if x[0]!=4 or x[1]!=-1 or not any(x[129:133]):
                    continue
                old = dict(p,actions=p['actions'][:i]+p['actions'][i+1:])
                if added(old,p)!=i:
                    raise ValueError('not a single weight proposal')
                lane = max(range(4),key=lambda j:x[129+j]-x[79+j])
                lead = next((k for k in range(5,91,5) if by_day[d+k]['completed']>by_day[d]['completed']),None)
                if lead is not None and x[84+lane]>0:
                    options.append(dict(seed=seed,day=d,arms=6,weight_arm=i,lead=lead,progress=x[84+lane]))
        if not options:
            raise ValueError('no late opportunity')
        selected.append(min(options,key=lambda w:(abs(w['lead']-35),-w['progress'],w['day'])))
    return dict(build=data['build'],revision=data['revision'],survey_sha256=proof['survey_sha256'],
                logs=proof['logs'],planned_processes=len(selected)*7,process_budget=21,selected=selected,
                tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                       ('lane_long','lane_plan','collect','continuity','packet_vectors','research_views','survey','factorial')},
                training_only=True,release_authorized=False)


if __name__=='__main__':
    scan,out = map(Path,sys.argv[1:])
    if out.exists():
        raise ValueError('fresh registration required')
    spec = design(scan)
    atomic(out,spec)
    print(digest(out))