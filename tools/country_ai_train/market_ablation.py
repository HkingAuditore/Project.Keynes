"""Leave one training seed out. No validation/test tuning or runtime promotion."""
import argparse
import json
from pathlib import Path
import numpy as np
from audit import check_lineage
from collect import atomic,digest,split
from coverage_extension import recheck_windows
from food_market import run,Q
from food_plan import stratum
from train import dataset,lineage,utility

# Compare identical estimators using state features common to every action.
# All groups have exactly one change: switch the subsidy on or off.
STATE=(2,3,4,5,16,18,19,20,21,32,33,100)
MARKET=('stock_30','offered','withdrawal','shortage','price_income')
PRODUCTION=('staffing','suspended','utilization','capacity')
VARIANTS=dict(zero=(),state=(),market=MARKET,production=PRODUCTION,both=MARKET+PRODUCTION)


def inputs(samples,fields):
    return np.array([s['state']+[s['market'][key] for key in fields] for s in samples],dtype=float)


def predict(x,y,fit,probe):
    # One population standard deviation per feature, calculated on the
    # fitting seeds only. Constant columns cannot extrapolate to the probe.
    if (x.ndim!=2 or fit.shape!=(len(x),) or probe.shape!=fit.shape or y.shape!=fit.shape
            or fit.dtype.kind!='b' or probe.dtype.kind!='b' or not fit.any() or not probe.any()
            or (fit&probe).any() or not np.isfinite(x).all() or not np.isfinite(y[fit]).all()):
        raise ValueError('incomplete or overlapping split')
    mean=x[fit].mean(0)
    scale=x[fit].std(0)
    keep=scale>0
    z=(x[:,keep]-mean[keep])/scale[keep]
    center=y[fit].mean()
    w=np.linalg.solve(z[fit].T@z[fit]+fit.sum()*np.eye(z.shape[1]),z[fit].T@(y[fit]-center))
    return center+z[probe]@w


def compare(samples):
    seeds=np.array([s['seed'] for s in samples])
    worlds=sorted(set(seeds.tolist()))
    if (len(worlds)<3 or any(split(seed)!='train' for seed in worlds)
            or len({(s['seed'],s['day']) for s in samples})!=len(samples)):
        raise ValueError('need unique windows from independent training worlds')
    y=np.array([s['gain'] for s in samples])
    if not np.isfinite(y).all():
        raise ValueError('invalid gains')
    scores={}
    for name,fields in VARIANTS.items():
        x=inputs(samples,fields)
        folds=[]
        for seed in worlds:
            select=seeds==seed
            pred=predict(x,y,~select,select) if name!='zero' else np.zeros(select.sum())
            actual=y[select]
            chosen=np.where(pred>0,actual,0.)
            folds.append(dict(seed=seed,arms=len(pred),mae=float(abs(pred-actual).mean()),
                regret=float((np.maximum(0,actual)-chosen).mean()),
                rank=float((.5+.5*np.sign(actual)*np.sign(pred)).mean()),
                predicted=pred.tolist()))
        scores[name]=dict(folds=folds,**{k:float(np.mean([f[k] for f in folds])) for k in ('mae','regret','rank')})
    return scores


def measure(args):
    before=lineage(args.groups)
    check_lineage(args.groups,args.models)
    evidence=run(args)
    data=json.loads(args.scan.read_text())
    index={(p['seed'],p['day']):p for p in data['packets']}
    observed={(r['seed'],p['day']):p['features'] for r in evidence['results'] for p in r['choices']}
    if (digest(args.scan)!=evidence['survey_sha256'] or index.keys()!=observed.keys()
            or any(json.loads(p.read_text())['build']!=data['revision'] for p in args.groups.glob('*/group.json'))):
        raise ValueError('different build or observations')
    jobs={}
    samples=[]
    for g in dataset(args.groups)['train']:
        key=g.seed,g.day
        if key not in index or not stratum(index[key]):
            continue
        jobs[key]=index[key]
        if g.day+90>data['days'] or g.baseline!=0 or g.kinds!=(0,3):
            raise ValueError('incomplete or mixed window')
        score=utility(g.y)*Q
        samples.append(dict(seed=g.seed,day=g.day,state=g.x[0,list(STATE)].tolist()+[int(g.x[1,120]-g.x[0,120])],
                            market=observed[key],gain=float(score[1]-score[0])))
    recheck_windows(args.scan,args.groups,jobs)
    scores=compare(samples)
    check_lineage(args.groups,args.models)
    if before!=lineage(args.groups):
        raise ValueError('changed groups')
    return dict(training_only=True,release_authorized=False,samples=samples,scores=scores,
                survey=digest(args.scan),probe=evidence['probe'],observations=len(observed),
                logs=[r['probe_sha256'] for r in evidence['results']],groups=before)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for key in ('scan','out','groups','models','report'):
        cli.add_argument(key,type=Path)
    args=cli.parse_args()
    args.godot=None
    atomic(args.report,measure(args))