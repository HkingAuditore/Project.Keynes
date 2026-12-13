"""Fit a state-conditioned subsidy channel inside a shared PKML 2 network."""
from collections import Counter
import numpy as np
from channels import channel_masks
from collect import split
from stress_model import basis
from train import DIMS,Q,HoldRelative,forward,infer


def contrasts(groups):
    # Match even coordinated alternatives against the arm with identical
    # non-food actions. Never attribute an unrelated queue change to food.
    if (not groups or len({(g.seed,g.day) for g in groups})!=len(groups)
            or any(split(g.seed)!='train' for g in groups)):
        raise ValueError('need distinct training windows')
    rows=[]
    for g in groups:
        if (g.x.shape!=(len(g.kinds),160) or g.y.shape!=(len(g.kinds),32)
                or g.x.dtype.kind!='i' or not np.isin(g.x[:,120],[0,-1228]).all()
                or np.isinf(g.y).any() or not (g.x[:,:120]==g.x[0,:120]).all()
                or not g.x[0,112]==Q or not np.logical_and(g.x[0,[4,100]]>=0,g.x[0,[4,100]]<=Q).all()):
            raise ValueError('unsupported subsidy state')
        for i in np.flatnonzero(g.x[:,120]==-1228):
            for j in np.flatnonzero(g.x[:,120]==0):
                if not np.array_equal(g.x[i,121:],g.x[j,121:]):
                    continue
                if g.targets and g.targets[i][1:]!=g.targets[j][1:]:
                    continue
                # Orient every observation as off minus on, including starts.
                rows.append((g.seed,g.x[[i,j]],g.y[j]-g.y[i]))
    counts=Counter(s for s,_,_ in rows)
    if len(counts)<2:
        raise ValueError('insufficient paired subsidy worlds')
    x=np.stack([x for _,x,_ in rows])
    y=np.stack([y for _,_,y in rows])
    return x,y,np.array([1/counts[s] for s,_,_ in rows])


def coefficients(groups):
    return fit_readout(*contrasts(groups))


def fit_readout(x,y,weights):
    weights=np.asarray(weights)
    if (weights.shape not in ((len(y),),(len(y),32)) or not np.isfinite(weights).all()
            or (weights<=0).any() or y.shape!=(len(x),32) or not len(x) or np.isinf(y).any()):
        raise ValueError('invalid paired observations or fit weights')
    hidden=forward(basis('trend'),x.reshape(-1,160)/Q)[-2][:,:3]
    z=hidden[1::2]-hidden[::2]
    out=np.zeros((32,3))
    for k in range(32):
        valid=np.isfinite(y[:,k])
        if not valid.any():
            continue
        a,b=z[valid],y[valid,k]
        importance=weights[valid] if weights.ndim==1 else weights[valid,k]
        # Same normalized Huber transition as the shared trainer. Do not
        # trim outliers or replace unobserved production with a target zero.
        for _ in range(5):
            err=abs(a@out[k]-b)
            h=a.T*(importance*.1/np.maximum(.1,err))
            out[k]=np.linalg.solve(h@a+np.eye(3),h@b)
    return out


def scaled(values,shift,limit):
    ints=np.rint(values*(1<<shift))
    if not np.isfinite(ints).all() or (abs(ints)>limit).any():
        raise ValueError('cannot represent channel at existing scale')
    return ints


def fuse(model,head):
    # Quantize to the existing shifts. Requantizing an entire layer would
    # also change unrelated instruments, even with untouched float weights.
    dims=(160,*(len(w) for w,_,_ in model))
    if not isinstance(model,HoldRelative) or dims not in DIMS.values() or head.shape!=(32,3):
        raise ValueError('expected shared Tiny/Small PKML 2')
    masks=channel_masks(dims,np.ones((4,32),dtype=bool))
    for (w,b,s),allowed in zip(model,masks,strict=True):
        if (w.shape!=allowed.T.shape or b.shape!=(len(w),) or not 1<=s<=24
                or w.dtype!=np.int8 or b.dtype!=np.int32 or w[~allowed.T].any()):
            raise ValueError('invalid or cross-channel source')
    layers=HoldRelative((w.copy(),b.copy(),s) for w,b,s in model)
    first,bias=basis('trend')[0]
    src=120
    for j,(w,b,s) in enumerate(layers[:-1]):
        units=np.flatnonzero(masks[j][src])
        w[units]=0
        b[units]=0
        if j==0:
            w[units[:3]]=scaled(first[:,:3].T,s,127)
            b[units[:3]]=scaled(bias[:3]*Q,s,2**31-1)
        else:
            w[units[:3],previous[:3]]=scaled(np.array([2. if j==1 else 1.]),s,127)
        previous=units
        src=units[0]
    w,_,s=layers[-1]
    w[:,previous]=0
    # If a readout exceeds one INT8 coefficient, copy its final hidden
    # activation into unused food units. Split the *rounded integer* exactly,
    # so no clipping, extra layer, precision change or extra rounding occurs.
    remaining=scaled(head,s,127*len(previous)).astype(np.int64)
    cursor=3
    hidden,bias,_=layers[-2]
    for column,unit in enumerate(previous[:3]):
        dest=unit
        while True:
            piece=np.clip(remaining[:,column],-127,127)
            w[:,dest]=piece
            remaining[:,column]-=piece
            if not remaining[:,column].any():
                break
            if cursor>=len(previous):
                raise ValueError('insufficient spare subsidy units')
            dest=previous[cursor]
            cursor+=1
            hidden[dest]=hidden[unit]
            bias[dest]=bias[unit]
    return layers


def drift(groups,original,fused):
    # The final dot product rounds before hold subtraction. Measure actual
    # drift on every unchanged-rate comparison, not just hold vs arm 1.
    count=changed=peak=0
    for g in groups:
        a,b=np.triu_indices(len(g.x),1)
        same=g.x[a,120]==g.x[b,120]
        if not same.any():
            continue
        diff=infer(fused,g.x)-infer(original,g.x)
        error=abs(diff[a[same]]-diff[b[same]])
        count+=len(error)
        changed+=int(error.any(1).sum())
        peak=max(peak,int(error.max()))
    return dict(pairs=count,changed=changed,max_abs_q12=peak)