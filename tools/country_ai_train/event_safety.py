"""Detect observed short-term hunger relief with a later population or hunger reversal."""
import json
import sys
from pathlib import Path
import numpy as np
from collect import atomic,split
from event_train import verify
from food_context import decode,infer
from rank_panel import verified
from train import lineage,Q


def contrast(raw):
    if (split(raw['seed'])!='validation' or len(raw['arms'])!=2 or raw['baseline']!=0):
        raise ValueError('expected validation hold and activation')
    base,alt = raw['arms']
    if any(len(arm)!=3 for arm in (base,alt)):
        raise ValueError('missing safety endpoint')
    day = raw['day']
    for arm in (base,alt):
        if ([r['day'] for r in arm]!=[day,day+30,day+90]
                or any(r['handle']!=base[0]['handle'] or r['population']<=0 or not 0<=r['hungry_share_q16']<=65536 for r in arm)):
            raise ValueError('missing or invalid safety observations')
    if ([base[0]['food_subsidy_bp'],alt[0]['food_subsidy_bp']]!=[0,-3000]
            or any(base[0][k]!=alt[0][k] for k in ('population','hungry_share_q16'))):
        raise ValueError('different origin or direction')
    pop = [a['population']-b['population'] for a,b in zip(alt[1:],base[1:])]
    hunger = [a['hungry_share_q16']-b['hungry_share_q16'] for a,b in zip(alt[1:],base[1:])]
    return dict(seed=raw['seed'],day=day,population_delta=pop,hunger_delta_q16=hunger,
                relief_then_population_loss=hunger[0]<0 and pop[1]<0,
                relief_then_more_hunger=hunger[0]<0 and hunger[1]>0)


def report(root,sha):
    spec = verify(root/'locked',sha)
    groups,before = verified(root/'validation',spec)
    models = {k:decode((root/'locked'/(k+'.pkml')).read_bytes())[0] for k in spec['models']}
    results = []
    errors = {k:[] for k in ['zero',*models]}
    for g in groups:
        if (tuple(g.kinds)!=(0,3) or tuple(g.x[:,120])!=(0,-1228) or not np.array_equal(g.x[0,121:],g.x[1,121:])
                or not np.isfinite(g.y[:,[0,1,16,17]]).all()):
            raise ValueError('not an isolated activation panel')
        row = contrast(json.loads((root/f'validation/{g.seed}-{g.day}/group.json').read_bytes()))
        row['predicted_q12'] = {}
        for k in errors:
            p = np.zeros_like(g.y,dtype=int) if k=='zero' else infer(models[k],g.x)
            row['predicted_q12'][k] = (p[1]-p[0])[[0,1,16,17]].tolist()
            errors[k].append(float(np.nanmean(abs(p-g.y*Q))))
        results.append(row)
    if lineage(root/'validation')!=before or verify(root/'locked',sha)!=spec:
        raise ValueError('changed safety inputs')
    atomic(root/'safety.json',dict(protocol=sha,validation_only=True,release_authorized=False,
            endpoint_only=True,groups=before,rows=results,mae_q12={k:float(np.mean(v)) for k,v in errors.items()}))


if __name__=='__main__':
    report(Path(sys.argv[1]),sys.argv[2])