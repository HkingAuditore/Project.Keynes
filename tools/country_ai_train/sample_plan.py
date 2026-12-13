"""Budgeted greedy coverage of surveyed, feasible training packets. Never calibrates a model."""
import argparse
import json
from pathlib import Path
import numpy as np
from audit import decode
from collect import atomic, digest, parse_survey, split, target_slot
from feature_spec import SCHEMA, NAMES, validate_packet


def limits(items):
    seen=set()
    lower,upper=[],[]
    for item in items:
        seed,day,base=item['seed'],item['day'],item['baseline']
        if item.get('feature_schema')!=SCHEMA:
            raise ValueError('obsolete survey features')
        target_slot(day)
        if split(seed)!='train' or (seed,day) in seen:
            raise ValueError('expected unique training snapshots')
        seen.add((seed,day))
        # Apply the same branch contract to a persisted packet as to a live one.
        _,actions=parse_survey(f'{base} {base} {base} 0 survey3;'+
                               ';'.join(' '.join(map(str,a)) for a in item['actions']))
        x=np.array([a[4:] for a in actions],dtype=np.int64)
        validate_packet(x,[a[:3] for a in actions])
        lower.append(x.min(0)); upper.append(x.max(0))
    return np.array(lower),np.array(upper)


def coverage(lo,hi,bounds):
    bad=(lo<bounds[0])|(hi>bounds[1])
    counts=bad.sum(0)
    return dict(total=len(lo),supported=int((~bad.any(1)).sum()),
                outside={NAMES.get(i,f'reserved_{i}'):int(counts[i]) for i in np.argsort(-counts,kind='stable') if counts[i]})


def schedule(items,budget,reference):
    if not items or budget<3:
        raise ValueError('empty survey or insufficient branch budget')
    items=sorted(items,key=lambda p:(p['seed'],p['day']))
    lo,hi=limits(items)
    cost=np.array([1+len(p['actions']) for p in items]) # snapshot + every branch
    possible=cost>2
    if not possible.any():
        raise ValueError('no paired interventions')
    # Rank the two ends separately. The gain is the number of newly covered
    # (group, feature, side) constraints; ties prefer cheaper, earlier packets.
    def ranks(x):
        return np.stack([np.searchsorted(np.sort(col),col,side='right') for col in x.T],axis=1)
    rank=np.hstack([ranks(-lo),ranks(hi)])
    covered=np.zeros(rank.shape[1],dtype=np.int64)
    chosen=[]
    left=budget
    while (eligible:=np.flatnonzero(possible & (cost<=left))).size:
        gain=np.maximum(rank-covered,0).sum(1)
        i=min(eligible,key=lambda j:(-gain[j]/cost[j],cost[j],j))
        if not gain[i]:
            break
        covered=np.maximum(covered,rank[i]); possible[i]=False
        left-=int(cost[i]); chosen.append(int(i))
    if not chosen:
        raise ValueError('no complete group fits budget')
    bounds=lo[chosen].min(0),hi[chosen].max(0)
    remaining=possible & (cost>2)
    return dict(process_budget=budget,planned_processes=budget-left,
                previous_model=coverage(lo,hi,reference),
                projected_unselected_choices=coverage(lo[remaining],hi[remaining],bounds),
                selected=[dict(seed=items[i]['seed'],day=items[i]['day'],arms=int(cost[i]-1)) for i in chosen])


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('survey',type=Path)
    p.add_argument('model',type=Path)
    p.add_argument('out',type=Path)
    p.add_argument('--budget',type=int,required=True)
    args=p.parse_args()
    data=json.loads(args.survey.read_text())
    _,bounds,_=decode(args.model.read_bytes())
    report=schedule(data['packets'],args.budget,bounds)
    atomic(args.out,dict(build=data['build'],survey_sha256=digest(args.survey),
                         reference_sha256=digest(args.model),**report))
