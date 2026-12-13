"""Conservative integer readout: a correction must survive removal of any training world."""
import numpy as np
from collect import split
from late_head import observations,install,WIDTH
from food_context import infer


def robust_step(seeds,base,response,y):
    # All losses are measured after actual symmetric Q12 rounding. Missing
    # endpoints cannot vote. Each world gets unit mass, not each window.
    if (not len(seeds) or not all(v.shape==(len(seeds),) for v in (seeds,base,response,y))
            or base.dtype.kind!='i' or response.dtype.kind!='i' or not np.all(response==2456)
            or np.isinf(y).any() or any(split(int(s))!='train' for s in seeds)):
        raise ValueError('invalid training channel')
    valid = np.isfinite(y)
    ids = np.unique(seeds[valid])
    if len(ids)<3:
        return 0
    grid = np.arange(-127,128,dtype=np.int64)
    z = base[valid,None]+response[valid,None]*grid
    pred = np.clip(np.sign(z)*((abs(z)+1024)>>11),-32768,32767)
    error = abs(pred-y[valid,None])
    # Small Huber transition limits leverage of rare large outcomes.
    loss = np.where(error<=4,error**2/2,4*(error-2))
    by_world = np.stack([loss[seeds[valid]==s].mean(0) for s in ids])
    improvement = by_world[:,127,None]-by_world
    # Worst mean improvement over all leave-one-world-out subsets. Regularize
    # against the parent output. Ties prefer zero, then smaller corrections.
    lower = (improvement.sum(0)-improvement.max(0))/(len(ids)-1)-grid**2/128
    return int(grid[np.lexsort((grid,abs(grid),-lower))[0]])


def stable(parent,groups):
    rows = observations(parent,groups)
    head = np.zeros((32,WIDTH),dtype=np.int64)
    for k in (0,3):
        selected = [r for r in rows if r[1][k]]
        if not selected:
            raise ValueError('missing policy direction')
        seeds,phi,base,y = (np.stack(v) for v in zip(*selected))
        for j in range(32):
            head[j,k] = robust_step(seeds,base[:,j],phi[:,k],y[:,j])
    q,_ = install(parent,head)
    for g,(_,phi,base,_) in zip(groups,rows):
        same = g.x[:,120]==g.x[0,120]
        pred = infer(q,g.x)
        z = base+phi@head.T
        expected = np.clip(np.sign(z)*((abs(z)+1024)>>11),-32768,32767)
        if not np.array_equal(pred[same],infer(parent,g.x)[same]) or not np.array_equal(pred[~same],expected[None,:]):
            raise ValueError('integer response mismatch')
    return q,head