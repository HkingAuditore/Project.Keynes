"""Training-only withdrawal heads. Only committed schema-3 inputs; no runtime export."""
import argparse
import json
from pathlib import Path
import numpy as np
from collect import atomic,digest,split
from feature_spec import Q
from stress_plan import verify
from train import DIMS,HoldRelative,forward,infer,paired_groups,quantize,utility


# Only a withdrawal from the observed -30% rate. This narrow diagnostic
# must never be called on an activation or a coordinated policy bundle.
def check(x):
    x=np.asarray(x)
    if (x.shape!=(2,160) or x.dtype.kind!='i' or x[:,120].tolist()!=[-1228,0]
            or not np.array_equal(x[0,:120],x[1,:120]) or not np.array_equal(x[0,121:],x[1,121:])
            or x[0,112]!=Q or any(not 0<=x[0,i]<=Q for i in (4,100))):
        raise ValueError('unsupported withdrawal contrast')
    return x


def basis(name):
    # A common signed response and two saturation ramps. In a paired
    # difference ReLU(z + rate) - ReLU(z) clips the response at both ends.
    # A 1/8 intercept separates background hunger from additional stress.
    dims=DIMS['tiny']
    layers=[(np.zeros((n,m)),np.zeros(m)) for n,m in zip(dims,dims[1:])]
    w,b=layers[0]
    w[120,0]=-4
    if name not in ('constant','hunger','trend'):
        raise ValueError('unknown stress model')
    if name!='constant':
        w[120,1]=4
        w[4,1]=12
        b[1]=-1.5
    if name=='trend':
        w[120,2]=4
        w[100,2]=-12
        b[2]=8.25
    layers[1][0][:3,:3]=np.eye(3)*2
    return layers


def fit_heads(groups,name):
    if (not groups or len({g.seed for g in groups})<2 or len({(g.seed,g.day) for g in groups})!=len(groups)
            or any(split(g.seed)!='train' or g.kinds!=(0,3) or g.baseline!=0 for g in groups)):
        raise ValueError('need unique training contrasts')
    layers=basis(name)
    x=np.concatenate([check(g.x) for g in groups])/Q
    z=forward(layers,x)[-2][:,:3]
    z=z[1::2]-z[::2]
    y=np.stack([g.y for g in groups])
    missing=np.isin(np.arange(32),[10,26])
    if y.shape!=(len(groups),2,32) or np.isinf(y).any() or not (np.isnan(y)==missing).all():
        raise ValueError('unexpected outcome mask')
    delta=y[:,1]-y[:,0]
    # Keep every large loss. Each world contributes one unit of weight.
    weights=np.array([1/sum(h.seed==g.seed for h in groups) for g in groups])
    h=z.T*weights
    layers[-1][0][:3]=np.linalg.solve(h@z+np.eye(3),h@np.where(missing,0,delta))
    return HoldRelative(quantize(layers))


def score(delta):
    delta=np.asarray(delta,dtype=float)
    if delta.shape!=(32,) or not np.isfinite(delta).all():
        raise ValueError('invalid forecast')
    y=delta.copy()
    y[[10,26]]=np.nan
    keep=np.isin(np.arange(32)%16,[0,1,2,3,10])
    return dict(gain=float(utility(y)[0]),welfare=float(utility(np.where(keep,y,0))[0]))


def predict(args):
    jobs=verify(args)
    groups=[g for root in args.roots for g in paired_groups(root)['train']
            if g.kinds==(0,3) and g.baseline==0 and g.x[0,120]!=0]
    models={name:fit_heads(groups,name) for name in ('constant','hunger','trend')}
    rows=[]
    for (s,d),p in jobs.items():
        x=check([a[4:] for a in p['actions']])
        pred={name:infer(model,x)[1].tolist() for name,model in models.items()}
        rows.append(dict(seed=s,day=d,forecasts=pred))
    if jobs!=verify(args):
        raise ValueError('changed inputs')
    return dict(training_only=True,release_authorized=False,protocol=args.sha,script=digest(Path(__file__)),
                fit=[[g.seed,g.day] for g in groups],rows=rows,welfare_loss_q12=Q/100)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('scan',type=Path)
    cli.add_argument('roots',nargs=2,type=Path)
    cli.add_argument('plan',type=Path)
    cli.add_argument('sha')
    cli.add_argument('output',type=Path)
    args=cli.parse_args()
    if args.output.exists():
        cli.error('need fresh forecast path')
    atomic(args.output,predict(args))
    print(digest(args.output))