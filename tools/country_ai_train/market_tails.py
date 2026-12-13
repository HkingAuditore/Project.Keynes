"""Post-hoc subsidy diagnostics; never use probe outcomes for fitting."""
import argparse
from pathlib import Path
import numpy as np
from collect import atomic,split
from feature_spec import Q
from market_ablation import measure
from market_trial import evaluate,register
from train import paired_groups,utility


def decompose(group):
    x=group.x
    if (split(group.seed)!='train' or group.kinds!=(0,3) or group.baseline!=0 or x.shape!=(2,160)
            or group.y.shape!=(2,32) or np.flatnonzero(x[0]!=x[1]).tolist()!=[120]
            or max(x[:,120])!=0 or not np.array_equal(np.isnan(group.y[0]),np.isnan(group.y[1]))):
        raise ValueError('expected matched subsidy-only training arms')
    values=group.y*Q
    def contribution(indices):
        # Keep the original denominator and measurement mask. Only remove
        # contributions outside the requested slice, not their weights.
        keep=np.zeros(32,dtype=bool)
        keep[indices]=True
        return float(np.diff(utility(np.where(keep|np.isnan(values),values,0.)))[0])
    return dict(seed=group.seed,day=group.day,direction='off' if x[0,120] else 'on',
                gain=contribution(slice(None)),short=contribution(slice(16)),long=contribution(slice(16,32)),
                fiscal=contribution([4,5,20,21]),welfare=contribution([0,1,2,3,16,17,18,19]))


def profile(rows):
    seeds=sorted({r['seed'] for r in rows})
    if (len(seeds)<2 or any(split(s)!='train' for s in seeds) or len({r['direction'] for r in rows})!=1
            or len({(r['seed'],r['day']) for r in rows})!=len(rows)):
        raise ValueError('expected distinct same-direction training windows')
    z=np.array([[r[key] for key in ('gain','short','long','fiscal','welfare')] for r in rows])
    if not np.isfinite(z).all() or not np.allclose(z[:,0],z[:,1]+z[:,2],rtol=0,atol=1e-10):
        raise ValueError('incomplete or inconsistent utility')
    worlds=np.array([r['seed'] for r in rows])
    g=z[:,0]
    return dict(n=len(rows),positive=int((g>0).sum()),mean=float(g.mean()),median=float(np.median(g)),
                world_mean=float(np.mean([g[worlds==s].mean() for s in seeds])),
                omit_one_world={str(s):float(g[worlds!=s].mean()) for s in seeds},
                short_positive=int((z[:,1]>0).sum()),long_positive=int((z[:,2]>0).sum()),
                reversals=int((z[:,1]*g<0).sum()),fiscal_positive=int((z[:,3]>0).sum()),
                welfare_negative=int((z[:,4]<0).sum()),rows=rows)


def diagnose(args):
    spec=register(args)
    report=evaluate(args)
    training=measure(args)['samples']
    def select(root,expected):
        groups={(g.seed,g.day):g for g in paired_groups(root)['train']}
        rows=[decompose(groups[p['seed'],p['day']]) for p in expected]
        if any(abs(r['gain']-p['gain'])>1e-10 for r,p in zip(rows,expected,strict=True)):
            raise ValueError('utility changed')
        return {d:profile([r for r in rows if r['direction']==d]) for d in ('on','off')}
    probes=[dict(p,gain=y) for p,y in zip(spec['selected'],report['actual'],strict=True)]
    return dict(post_hoc=True,release_authorized=False,protocol=report['protocol'],groups=report['groups'],
                fit=select(args.groups,training),probe=select(Path(args.verify[0]),probes))


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for k in ('scan','out','groups','models','fresh','probes','plan'):
        cli.add_argument(k,type=Path)
    cli.add_argument('--verify',nargs=2,required=True,metavar=('BRANCHES','SHA256'))
    args=cli.parse_args()
    args.godot=None
    atomic(Path(args.verify[0])/'market_tails.json',diagnose(args))