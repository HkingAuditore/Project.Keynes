"""Choose late training interventions by cross-world coverage of real decision packets."""
from pathlib import Path
import sys
import json
import numpy as np
from collect import atomic,digest,split
from food_context import decode,FoodContext
from packet_vectors import trajectory_inputs
from sample_plan import limits,coverage


def alternative(p):
    ref = p['actions'][0]
    if p['baseline']!=0 or ref[0]!=0 or ref[124] not in (0,-1228):
        return None
    ids = [i for i,a in enumerate(p['actions']) if a[0]==3 and a[124]==-1228-ref[124]
           and a[1:124]==ref[1:124] and a[125:]==ref[125:]]
    if len(ids)>1:
        raise ValueError('ambiguous isolated food policy')
    return ids[0] if ids else None


def select(packets,bounds):
    lo,hi = limits(packets)
    sides = np.hstack([-lo,hi])
    start = np.concatenate([-bounds[0].astype(np.int64),bounds[1]])
    world = np.array([p['seed'] for p in packets])
    options = [(i,alternative(p)) for i,p in enumerate(packets)]
    candidates = [i for i,j in options if j is not None and 2<=len(packets[i]['actions'])<=9]
    selected = []
    # Reserve three complete multi-policy packets. Remaining windows deliberately
    # alternate intervention directions; each seed may supply at most two windows.
    for size,rate in [(5,None)]*3+[(2,v) for _ in range(5) for v in (-1228,0)]:
        used = [world[j] for j in selected]
        possible = [i for i in candidates if used.count(world[i])<2 and i not in selected
                    and (len(packets[i]['actions'])>=size if rate is None else
                         len(packets[i]['actions'])==size and packets[i]['actions'][0][124]==rate)
                    and all(world[j]!=world[i] or abs(packets[i]['day']-packets[j]['day'])>=30 for j in selected)]
        if not possible:
            raise ValueError('not enough independent late interventions')
        # Same-world rows never contribute support to their own held-out fold.
        current = np.broadcast_to(start,sides.shape).copy()
        for j in selected:
            other = world!=world[j]
            current[other] = np.maximum(current[other],sides[j])
        rows,cols = np.nonzero(sides>current)
        def key(i):
            missing = (sides[i,cols]<sides[rows,cols]) | (world[i]==world[rows])
            return (int(world[i] in used),len(np.unique(rows[missing])),int(missing.sum()),
                    len(packets[i]['actions']),int(world[i]),packets[i]['day'])
        selected.append(min(possible,key=key))
    if len({world[j] for j in selected})<7:
        raise ValueError('insufficient independent coverage')
    chosen = [dict(seed=packets[i]['seed'],day=packets[i]['day'],arms=len(packets[i]['actions']),
                   food=alternative(packets[i]),direction='withdraw' if packets[i]['actions'][0][124] else 'activate')
              for i in selected]
    return chosen,coverage(lo,hi,bounds)


def design(scan,source):
    _,proof = trajectory_inputs(scan)
    data = json.loads(scan.read_bytes())
    manifest = json.loads((source/'report.json').read_bytes())
    if (manifest['native']!=data['build'] or manifest['release_authorized'] is not False
            or any(split(s)!='train' for s in data['seeds'])):
        raise ValueError('incorrect simulation or split')
    bounds = None
    for name in ('tiny','small'):
        file = source/f'cautious/{name}.pkml'
        q,b,m = decode(file.read_bytes())
        if (not isinstance(q,FoodContext) or digest(file)!=manifest['models']['cautious'][name]['sha']
                or (bounds is not None and not np.array_equal(bounds,b))):
            raise ValueError('different parent support')
        bounds = b
    eligible = [p for p in data['packets'] if 165<=p['day']<=data['days']-90]
    selected,before = select(eligible,bounds)
    cost = sum(w['arms']+1 for w in selected)
    return dict(strategy='late_packet_v1',parent=digest(source/'report.json'),build=data['build'],
                revision=data['revision'],survey_sha256=proof['survey_sha256'],logs=proof['logs'],
                selected=selected,planned_processes=cost,process_budget=60,late_before=before,
                tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                       ('collect','late_plan','food_context','sample_plan','packet_vectors','survey','continuity')},
                training_only=True,release_authorized=False)


if __name__=='__main__':
    scan,source,out = map(Path,sys.argv[1:])
    if out.exists():
        raise ValueError('new late registration required')
    atomic(out,design(scan,source))
    print(digest(out))