"""Packet-conditioned activation and withdrawal residuals. No additional runtime weights."""
from collections import Counter
import numpy as np
from collect import split
from food_context import FoodContext,contextual,infer
from train import AccumulatorRelative,DIMS,Q


WIDTH = 6
VARIANTS = ('direction','economic')


def install(parent,head):
    if (not isinstance(parent,FoodContext) or head.shape!=(32,WIDTH) or head.dtype.kind!='i'
            or head.min() < -127 or head.max()>127):
        raise ValueError('invalid bidirectional model')
    q = AccumulatorRelative((w.copy(),b.copy(),s) for w,b,s in parent.layers)
    if ((160,*(len(w) for w,b,s in q)) not in DIMS.values() or
            [s for w,b,s in q]!=[3]+[5]*(len(q)-2)+[11]):
        raise ValueError('unexpected architecture or scales')
    for j,(w,b,s) in enumerate(q[:-1]):
        n = 5 if j==0 else WIDTH
        free = np.flatnonzero((w==0).all(1) & (b==0) & (q[j+1][0]==0).all(0))[:n]
        if len(free)!=n:
            raise ValueError('insufficient spare paths')
        if j==0:
            # Positive parts of (hold minus proposed rate) and its inverse.
            # Neither can fire for unchanged subsidies, including hold itself.
            w[free[0],[119,120]] = [16,-16]
            w[free[1],[119,120]] = [-16,16]
            # Hinge features: low income, low research purchases, low hunger.
            w[free[2:], [32,35,4]] = [8,64,32]
        elif j==1:
            w[free,prev[[0,0,0,1,1,1]]] = 32
            w[free[[1,2,4,5]],prev[[2,3,2,4]]] = -32
        else:
            w[free,prev] = 32
        prev = free
    q[-1][0][:,prev] = head
    return FoodContext(q),prev


def observations(parent,groups):
    if (not groups or len({(g.seed,g.day) for g in groups})!=len(groups)
            or any(split(g.seed)!='train' for g in groups)):
        raise ValueError('unique training windows required')
    q,units = install(parent,np.zeros((32,WIDTH),dtype=np.int64))
    rows = []
    for g in groups:
        if (g.baseline!=0 or not np.isin(g.x[:,120],[-1228,0]).all() or np.isinf(g.y).any()
                or g.y.shape!=(len(g.x),32)):
            raise ValueError('unexpected training packet')
        ids = np.flatnonzero(g.x[:,120]!=g.x[0,120])
        if len(ids)!=1 or g.kinds[ids[0]]!=3 or not np.array_equal(g.x[ids[0],121:],g.x[0,121:]):
            raise ValueError('expected one isolated subsidy contrast')
        arm = ids[0]
        x = contextual(g.x).astype(np.int64)
        for w,b,s in q.layers[:-1]:
            x = np.clip((x@w.T+b+(1<<(s-1)))>>s,0,32767)
        delta = x[arm]-x[0]
        response = delta[units]
        if np.any(response<0) or response[0]+response[3]!=2456 or np.any(response[:3]*response[3:]):
            raise ValueError('incorrect direction isolation')
        rows.append((g.seed,response,delta@q.layers[-1][0].T,g.y[arm]*Q))
    return rows


def estimate(rows,variant):
    if variant not in VARIANTS:
        raise ValueError('unknown late model')
    # Balance windows within each direction by world. Missing targets never
    # enter the loss. No data in a channel means a zero residual, not a label.
    head = np.zeros((32,WIDTH),dtype=np.int64)
    grid = np.arange(-127,128,dtype=np.int64)
    for start in (0,3):
        subset = [r for r in rows if r[1][start]]
        counts = Counter(r[0] for r in subset)
        if len(counts)<2 or any(split(s)!='train' for s in counts):
            raise ValueError('independent training worlds required per direction')
        phi,base,y = (np.stack(v) for v in list(zip(*subset))[1:])
        mass = np.array([1/counts[r[0]] for r in subset])
        if y.shape!=(len(subset),32) or np.isinf(y).any():
            raise ValueError('invalid targets')
        for j in range(32):
            valid = np.isfinite(y[:,j])
            if not valid.any():
                continue
            for _ in range(10):
                before = head[j].copy()
                for k in range(start,start+(1 if variant=='direction' else 3)):
                    bias = base[:,j]+phi@head[j]-phi[:,k]*head[j,k]
                    value = bias[valid]+grid[:,None]*phi[valid,k]
                    pred = np.clip(np.sign(value)*((abs(value)+1024)>>11),-32768,32767)
                    err = abs(pred-y[valid,j])
                    huber = np.where(err<=32,err**2/2,32*(err-16))
                    head[j,k] = grid[((huber*mass[valid]).sum(1)+grid**2/2).argmin()]
                if np.array_equal(before,head[j]):
                    break
    return head


def fit(parent,groups,variant):
    rows = observations(parent,groups)
    head = estimate(rows,variant)
    model,_ = install(parent,head)
    for g,(_,phi,base,_) in zip(groups,rows):
        pred = infer(model,g.x)
        same = g.x[:,120]==g.x[0,120]
        if not np.array_equal(pred[same],infer(parent,g.x)[same]):
            raise ValueError('unintended competing policy change')
        value = base+phi@head.T
        expected = np.clip(np.sign(value)*((abs(value)+1024)>>11),-32768,32767)
        if not np.array_equal(pred[~same],expected[None,:]):
            raise ValueError('readout does not match packet inference')
    return model,head