"""Two horizon-specific population residuals in disconnected PKML3 units."""
import numpy as np
from collect import split
from fiscal_rank import prune
from train import AccumulatorRelative,DIMS,Q,infer


# All scales are Q12 constants, independent of world IDs and held-out data.
# phi = relu(2048 - relu(bias + slope*x) - retained - no_receipt)
# First-layer terms below use the unshifted (x8) numerator.
RAMPS = ((4,0,0), (4,16384,-32), (5,65536,-16), (32,0,16), (21,16384,-16))
OUTPUTS = [0,16]


def attach(parent,head):
    if (not isinstance(parent,AccumulatorRelative) or (160,*(len(w) for w,b,s in parent)) not in DIMS.values()
            or [s for w,b,s in parent]!=[3]+[5]*(len(parent)-2)+[11]
            or head.shape!=(2,len(RAMPS)) or head.dtype.kind!='i' or head.min() < -127 or head.max()>127):
        raise ValueError('invalid population head')
    model = prune(parent)
    for j,(w,b,s) in enumerate(model[:-1]):
        n = len(RAMPS)+(2 if j==0 else 0)
        free = np.flatnonzero((w==0).all(1) & (b==0) & (model[j+1][0]==0).all(0))[:n]
        if len(free)!=n:
            raise ValueError('insufficient isolated population paths')
        if j==0:
            for i,(col,bias,slope) in zip(free,RAMPS):
                w[i,col],b[i] = slope,bias
            w[free[-2],120] = -16
            w[free[-1],21] = -64
            b[free[-1]] = 16384
        elif j==1:
            w[free,prev[:-2]] = -32
            w[np.ix_(free,prev[-2:])] = -32
            b[free] = 65536
        else:
            w[free,prev] = 32
        prev = free
    model[-1][0][np.ix_(OUTPUTS,prev)] = head
    return model,prev


def features(parent,groups):
    if (len(groups)<2 or len({g.seed for g in groups})!=len(groups)
            or any(split(g.seed)!='train' for g in groups)):
        raise ValueError('distinct population training worlds required')
    q,idx = attach(parent,np.zeros((2,len(RAMPS)),dtype=np.int64))
    items = []
    for g in groups:
        if (g.baseline!=0 or g.x[0,120]!=-1228 or not np.isfinite(g.y[:,OUTPUTS]).all()
                or not np.isin(g.x[:,120],[-1228,0]).all()):
            raise ValueError('unmatched food intervention or missing population')
        arms = np.flatnonzero(g.x[:,120]==0)
        if not len(arms) or any(g.kinds[i] not in (3,6) for i in arms):
            raise ValueError('expected isolated or joint withdrawal')
        x = g.x.astype(np.int64)
        for w,b,s in q[:-1]:
            x = np.clip((x@w.T+b+(1<<(s-1)))>>s,0,32767)
        delta = x[arms]-x[0]
        acc = delta@q[-1][0][OUTPUTS].T
        phi = delta[:,idx]
        if (phi<0).any() or (phi>2048).any():
            raise ValueError('invalid population activation')
        items.extend((z,a,y,1/len(arms)) for z,a,y in zip(phi,acc,g.y[arms][:,OUTPUTS]*Q))
    return tuple(np.asarray(v) for v in zip(*items))


def fit(parent,groups,variant):
    if variant not in ('constant','conditioned','cautious'):
        raise ValueError('unknown population fit')
    phi,acc,truth,weight = features(parent,groups)
    head = np.zeros((2,len(RAMPS)),dtype=np.int64)
    # Penalize overoptimistic population forecasts separately from average error.
    # Fixed-order coordinate descent over every legal signed byte. Evaluate the
    # actual integer accumulator, not a rounded float response.
    grid = np.arange(-127,128,dtype=np.int64)
    for output in range(2):
        y = truth[:,output]
        for _ in range(12):
            previous = head[output].copy()
            for k in range(1 if variant=='constant' else len(RAMPS)):
                bias = acc[:,output]+phi@head[output]-phi[:,k]*head[output,k]
                value = bias+grid[:,None]*phi[:,k]
                pred = np.clip(np.sign(value)*((abs(value)+1024)>>11),-32768,32767)
                err = abs(pred-y)
                huber = np.where(err<=48,err**2/2,48*(err-24))
                if variant=='cautious':
                    huber *= np.where(pred>y,2,1)
                cost = (huber*weight).sum(1)+grid**2/2
                head[output,k] = grid[cost.argmin()]
            if np.array_equal(previous,head[output]):
                break
    model,_ = attach(parent,head)
    # Recheck the optimized shortcuts through the canonical inference path.
    raw = acc+phi@head.T
    expected = np.clip(np.sign(raw)*((abs(raw)+1024)>>11),-32768,32767)
    actual = np.vstack([infer(model,g.x)[g.x[:,120]==0][:,OUTPUTS] for g in groups])
    if not np.array_equal(actual,expected):
        raise ValueError('readout differs from integer inference')
    return model,head