"""A separate downside challenger. No risk-tilted weights enter shared exports."""
import argparse
from pathlib import Path
import numpy as np
from collect import atomic,split
from food_fusion import contrasts,fit_readout,fuse
from stress_model import score
from train import DIMS,Q,HoldRelative,batch,dataset,fit,lineage,quantize,rule_indices
from world_cv import folds,training_paths


def tail_head(groups,weight):
    if type(weight)!=int or not 1<=weight<=16:
        raise ValueError('invalid downside weight')
    # Learn the *welfare* effect of withdrawal on matched on/off arms.
    # Applying a negative sign to an activation would invert the meaning of
    # the warning. The risk check below is restricted to withdrawals.
    x,y,w=contrasts(groups)
    if not (np.isnan(y)==np.isin(np.arange(32),[10,26])).all():
        raise ValueError('missing welfare labels')
    adverse=np.array([score(np.nan_to_num(row)*Q)['welfare']<=-Q/100 for row in y])
    importance=np.repeat(w[:,None],32,axis=1)
    importance[adverse]*=np.where(np.arange(32)%16<4,weight,1)
    return fit_readout(x,y,importance)


def assess(groups,normal,tilted):
    from train import infer
    if not groups or any(split(g.seed)!='train' for g in groups):
        raise ValueError('training diagnostic only')
    outcomes=[]
    for g in groups:
        if (g.baseline!=0 or g.kinds!=(0,3) or g.x[:,120].tolist()!=[-1228,0]
                or not np.array_equal(g.x[0,121:],g.x[1,121:])):
            continue
        if np.isinf(g.y).any() or not (np.isnan(g.y)==np.isin(np.arange(32),[10,26])).all():
            raise ValueError('missing withdrawal outcome')
        truth=score(np.nan_to_num(g.y[1]-g.y[0])*Q)
        base=score(infer(normal,g.x)[1])
        forecast=score(infer(tilted,g.x)[1])
        outcomes.append(dict(seed=g.seed,day=g.day,truth=truth,base=base,risk=forecast))
    return outcomes


def summarize_risk(rows):
    if not rows or len({(r['seed'],r['day']) for r in rows})!=len(rows) or any(split(r['seed'])!='train' for r in rows):
        raise ValueError('need distinct training observations')
    y,w,p,r=np.array([[t['truth']['gain'],t['truth']['welfare'],t['base']['gain'],t['risk']['welfare']]
                       for t in rows]).T
    if not np.isfinite([y,w,p,r]).all():
        raise ValueError('non-finite welfare comparison')
    flags=r<=-Q/100
    severe=w<=-Q/100
    seeds=np.array([t['seed'] for t in rows])
    def policy(selected):
        gains=np.where(selected,y,0.)
        world=[float(gains[seeds==s].mean()) for s in np.unique(seeds)]
        return dict(changed=int(selected.sum()),losses=int((selected&severe).sum()),
                    positive_actions=int((selected&(y>0)).sum()),world_mean=float(np.mean(world)),
                    regret=float(np.mean(np.maximum(0,y)-gains)))
    return dict(n=len(y),worlds=len(set(seeds)),adverse=int(severe.sum()),caught=int((flags&severe).sum()),
                false_alarms=int((flags&~severe).sum()),welfare_mae=float(abs(w-r).mean()),
                ungated=policy(p>0),with_warning=policy((p>0)&~flags),hold=policy(np.zeros_like(flags)))


def run(root):
    before=lineage(root)
    groups=dataset(root)['train']
    results={str(k):[] for k in (1,4,16)}
    # Tiny is the priority deployment target. Every fit excludes the entire
    # probe and stop worlds; compare on identical training-only folds.
    for train,stop,probe in folds(groups):
        layers=fit(DIMS['tiny'],batch(train),batch(stop),train_ref=rule_indices(train),val_ref=rule_indices(stop),
                   robust=True,contrast=True,factored=True)
        q=HoldRelative(quantize(layers))
        normal=fuse(q,tail_head(train,1))
        for k,rows in results.items():
            rows.extend(assess(probe,normal,fuse(q,tail_head(train,int(k)))))
    paths=training_paths(root)
    if before!=lineage(root):
        raise ValueError('changed training corpus')
    return dict(training_only=True,release_authorized=False,post_hoc=True,
                training={k:v for k,v in before.items() if k in paths},summary={k:summarize_risk(v)
                for k,v in results.items()},rows=results)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('root',type=Path)
    cli.add_argument('out',type=Path)
    args=cli.parse_args()
    atomic(args.out,run(args.root))