"""Fit bounded policy interactions from observed decision-day features only."""
import numpy as np
from collect import split
from food_context import FoodContext,contextual,infer
from train import AccumulatorRelative,DIMS,Q

# For activation only: clipped positive ramps near research purchases,
# hunger, income, market requests, and a weak treasury trend. Coefficients
# are model weights, not extra runtime branches. The last ramp is inverted.
RAMPS = ((35,96,120),(4,64,120),(32,800,32),(40,1024,32),(19,-256,-32))


def install(parent,coeff):
    if (not isinstance(parent,FoodContext) or coeff.shape!=(32,len(RAMPS)) or coeff.dtype.kind!='i'
            or coeff.max()>127 or coeff.min() < -127):
        raise ValueError('invalid event readout')
    q = AccumulatorRelative((w.copy(),b.copy(),s) for w,b,s in parent.layers)
    if (160,*(len(w) for w,b,s in q)) not in DIMS.values() or [s for w,b,s in q]!=[3]+[5]*(len(q)-2)+[11]:
        raise ValueError('unexpected quantization')
    for j,(w,b,s) in enumerate(q[:-1]):
        count = len(RAMPS)+(j==0)
        free = np.flatnonzero((w==0).all(1)&(b==0)&(q[j+1][0]==0).all(0))[:count]
        if len(free)!=count:
            raise ValueError('no free interaction paths')
        if j==0:
            w[free[0],[119,120]] = [16,-16]
            for i,(col,pivot,slope) in zip(free[1:],RAMPS):
                w[i,col] = -slope
                b[i] = slope*pivot
        elif j==1:
            # relu(activation - 3 * relu((pivot - feature)*slope/8))
            w[free,prev[0]] = 32
            w[free,prev[1:]] = -96
        else:
            w[free,prev] = 32
        prev = free
    q[-1][0][:,prev] = coeff
    return FoodContext(q),prev


def rounded(z):
    return np.clip(np.sign(z)*((abs(z)+1024)>>11),-32768,32767)


def features(parent,groups):
    if (not groups or len({(g.seed,g.day) for g in groups})!=len(groups)
            or any(split(g.seed)!='train' for g in groups)):
        raise ValueError('expected independent training groups')
    net,units = install(parent,np.zeros((32,len(RAMPS)),dtype=int))
    rows = []
    for g in groups:
        if (g.baseline or len(g.x)!=2 or tuple(g.kinds)!=(0,3) or tuple(g.x[:,120])!=(0,-1228)
                or not np.array_equal(g.x[0,121:],g.x[1,121:]) or np.isinf(g.y).any() or g.y.shape!=(2,32)):
            raise ValueError('expected isolated food activation')
        x = contextual(g.x).astype(np.int64)
        for w,b,s in net.layers[:-1]:
            x = np.clip((x@w.T+b+(1<<(s-1)))>>s,0,32767)
        z = (x[1]-x[0])@net.layers[-1][0].T
        if (x[0,units].any() or x[1,units].max()>2456 or
                not np.array_equal(rounded(z),infer(parent,g.x)[1])):
            raise ValueError('unexpected baseline interaction')
        rows.append((g.seed,x[1,units],z,g.y[1]*Q))
    return tuple(np.stack(col) for col in zip(*rows))


def optimize(seeds,phi,base,y):
    # Greedily add each ramp once. Each step compares against the preceding
    # integer predictor and must survive removal of any one training world.
    coeff = np.zeros((32,len(RAMPS)),dtype=np.int64)
    grid = np.arange(-127,128,dtype=np.int64)
    for j in range(32):
        for k in range(len(RAMPS)):
            use = np.isfinite(y[:,j]) & (phi[:,k]>0)
            worlds = np.unique(seeds[use])
            if len(worlds)<3:
                continue
            mass = (worlds[:,None]==seeds[use]).astype(float)
            mass /= mass.sum(1,keepdims=True)
            start = base[use,j]+phi[use]@coeff[j]
            pred = rounded(start[:,None]+phi[use,k,None]*grid)
            err = abs(pred-y[use,j,None])
            loss = np.where(err<=4,err**2/2,4*(err-2))
            gain = mass@(loss[:,127,None]-loss)
            worst = (gain.sum(0)-gain.max(0))/(len(worlds)-1)-grid**2/128
            coeff[j,k] = grid[np.lexsort((grid,abs(grid),-worst))[0]]
    return coeff


def fit(parent,groups):
    seeds,phi,base,y = features(parent,groups)
    coeff = optimize(seeds,phi,base,y)
    net,_ = install(parent,coeff)
    expected = rounded(base+phi@coeff.T)
    for g,row in zip(groups,expected):
        pred = infer(net,g.x)
        if pred[0].any() or not np.array_equal(pred[1],row):
            raise ValueError('incorrect activation response')
    return net,coeff