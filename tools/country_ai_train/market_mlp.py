"""Experimental input ablation only. Never encode a PKML with diagnostic columns."""
import argparse
import json
from pathlib import Path
import numpy as np
from collect import atomic,digest,split
from feature_spec import RESERVED,Q
from food_market import run
from market_ablation import MARKET,PRODUCTION,measure
from market_trial import register,evaluate
from train import DIMS,HoldRelative,batch,dataset,fit,infer,quantize,rule_indices,utility


COLUMNS=MARKET+PRODUCTION
SLOTS=tuple(range(6,6+len(COLUMNS)))


def inject(x,observed,fields):
    if (not set(SLOTS)<=set(RESERVED) or x.shape!=(2,160) or x[:,SLOTS].any()
            or set(fields)-set(COLUMNS) or not np.array_equal(x[0,:120],x[1,:120])):
        raise ValueError('invalid diagnostic feature layout')
    result=x.copy()
    for key in fields:
        value=observed[key]
        if type(value)!=int or not 0<=value<=32767:
            raise ValueError('unknown or invalid diagnostic observation')
        result[:,SLOTS[COLUMNS.index(key)]]=value
    return result


def forecast(groups,probes):
    seeds=sorted({g.seed for g in groups})
    new={p[0] for p in probes}
    if (len(seeds)<3 or not new or set(seeds)&new or any(split(s)!='train' for s in seeds+list(new))
            or any(g.kinds!=(0,3) or g.baseline!=0 for g in groups)):
        raise ValueError('expected independent subsidy-only training seeds')
    masks=np.isfinite(np.concatenate([g.y for g in groups]))
    if not (masks==masks[0]).all():
        raise ValueError('different training masks')
    results=[]
    for stop in seeds:
        train=[g for g in groups if g.seed!=stop]
        val=[g for g in groups if g.seed==stop]
        for name,dims in DIMS.items():
            layers=fit(dims,batch(train),batch(val),train_ref=rule_indices(train),val_ref=rule_indices(val),
                       robust=True,contrast=True,factored=True)
            q=HoldRelative(quantize(layers))
            gains=[]
            for _,x in probes:
                values=infer(q,x)
                score=utility(np.where(masks[0],values,np.nan))
                gains.append(float(score[1]-score[0]))
            results.append(dict(stop=stop,name=name,gains=gains))
    return results,np.flatnonzero(~masks[0]).tolist()


def design(args):
    if digest(args.plan)!=args.sha or json.loads(args.plan.read_text())!=register(args):
        raise ValueError('different market trial')
    trial=json.loads(args.plan.read_text())
    base=measure(args)
    market={(s['seed'],s['day']):s['market'] for s in base['samples']}
    new=run(argparse.Namespace(scan=args.fresh,out=args.probes,godot=None))
    observations={(r['seed'],p['day']):p['features'] for r in new['results'] for p in r['choices']}
    index={(p['seed'],p['day']):np.array([a[4:] for a in p['actions']],dtype=np.int64)
           for p in json.loads(args.fresh.read_text())['packets']}
    keys=[(p['seed'],p['day']) for p in trial['selected']]
    groups=[g for g in dataset(args.groups)['train'] if (g.seed,g.day) in market]
    if len(groups)!=len(market):
        raise ValueError('missing training group')
    results={}
    for label,fields in [('state',()),('market',MARKET),('production',PRODUCTION),('both',COLUMNS)]:
        observed=[g._replace(x=inject(g.x,market[g.seed,g.day],fields)) for g in groups]
        probes=[(k[0],inject(index[k],observations[k],fields)) for k in keys]
        results[label],missing=forecast(observed,probes)
    return dict(training_only=True,release_authorized=False,diagnostic_only=True,market_sha256=args.sha,
                script=digest(Path(__file__)),channels=digest(Path(__file__).with_name('channels.py')),
                windows=len(groups),missing=missing,forecasts=results)


def compare(args):
    root,expected=args.verify
    if digest(args.output)!=expected or json.loads(args.output.read_text())!=design(args):
        raise ValueError('different frozen forecasts')
    spec=json.loads(args.output.read_text())
    trial=evaluate(argparse.Namespace(**{**vars(args),'verify':[root,args.sha]}))
    from train import paired_groups
    for g in paired_groups(Path(root))['train']:
        if any(np.flatnonzero(~np.isfinite(row)).tolist()!=spec['missing'] for row in g.y):
            raise ValueError('different outcome mask')
    actual=np.array(trial['actual'])
    scores={}
    for label,folds in spec['forecasts'].items():
        scores[label]={}
        for name in DIMS:
            predictions=np.array([r['gains'] for r in folds if r['name']==name])
            scores[label][name]=dict(mae=float(abs(predictions-actual).mean()),
                rank=float((.5+.5*np.sign(predictions)*np.sign(actual)).mean()),
                regret=float((np.maximum(actual,0)-np.where(predictions>0,actual,0)).mean()),
                median_std=float(np.median(predictions.std(1))))
    return dict(training_only=True,release_authorized=False,forecasts=expected,groups=trial['groups'],scores=scores)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for field in ('scan','out','groups','models','fresh','probes','plan','output'):
        cli.add_argument(field,type=Path)
    cli.add_argument('--sha',required=True)
    cli.add_argument('--verify',nargs=2,metavar=('BRANCHES','FORECAST_SHA256'))
    args=cli.parse_args()
    args.godot=None
    if args.verify:
        atomic(Path(args.verify[0])/'market_mlp.json',compare(args))
    elif args.output.exists():
        cli.error('choose a new forecast path')
    else:
        atomic(args.output,design(args))
        print(digest(args.output))