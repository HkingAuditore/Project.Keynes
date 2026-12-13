"""Experimental MOVE interaction for 90-day completion deltas. No target IDs or dates."""
import numpy as np
from collect import split
from food_context import FoodContext,contextual,infer
from train import AccumulatorRelative,DIMS,Q


PIVOT = (4*Q+4)//5  # 80% of the current head, in the candidate domain
OUTPUT = 28


def install(parent,domain,coefficient):
    if (not isinstance(parent,FoodContext) or type(domain)!=int or not 0<=domain<4
            or type(coefficient)!=int or not -381<=coefficient<=381):
        raise ValueError('invalid MOVE head')
    q = AccumulatorRelative((w.copy(),b.copy(),s) for w,b,s in parent.layers)
    if (160,*(len(w) for w,b,s in q)) not in DIMS.values() or [s for w,b,s in q]!=[3]+[5]*(len(q)-2)+[11]:
        raise ValueError('invalid parent scales')
    for j,(w,b,s) in enumerate(q[:-1]):
        n = 1 if j==0 else 3
        free = np.flatnonzero((w==0).all(1)&(b==0)&(q[j+1][0]==0).all(0))[:n]
        if len(free)!=n:
            raise ValueError('missing isolated paths')
        if j==0:
            # Valid MOVE packets have a single domain bit. An insert has
            # operation Q/2 and cannot pass even when progress reaches Q.
            w[free[0],[80+domain,129+domain,159]] = 120
            b[free[0]] = -120*(PIVOT+2*Q)
        elif j==1:
            w[free,prev[0]] = 127
        else:
            w[free,prev] = 32
        prev = free
    # Three equal hidden responses let a signed INT8 readout represent one
    # complete technology in Q12 without clipping the final output.
    magnitude = abs(coefficient)
    for i in prev:
        part = min(127,magnitude)
        q[-1][0][OUTPUT,i] = part if coefficient>=0 else -part
        magnitude -= part
    return FoodContext(q),prev


def validate_inputs(x):
    contextual(x)
    progress = x[:,80:84]
    if (progress.min()<0 or progress.max()>Q or not np.isin(x[:,129:133],(0,Q)).all()
            or not np.isin(x[:,159],(0,Q//2,Q)).all() or x[0,159] or x[0,129:133].any()):
        raise ValueError('outside MOVE interaction assumptions')


def fit(parent,groups):
    if (not groups or len({(g.seed,g.day) for g in groups})!=len(groups)
            or any(split(g.seed)!='train' or g.baseline!=0 for g in groups)):
        raise ValueError('expected unique hold-based training packets')
    domains = set()
    for g in groups:
        validate_inputs(g.x)
        for i in np.flatnonzero(g.x[:,159]==Q):
            ids = np.flatnonzero(g.x[i,129:133])
            if len(ids)!=1 or g.kinds[i]!=4 or g.x[i,137]!=512 or g.x[i,129+ids[0]]!=Q:
                raise ValueError('ambiguous MOVE domain')
            domains.add(int(ids[0]))
    if len(domains)!=1:
        raise ValueError('single observed MOVE domain required')
    domain, = domains
    zero,units = install(parent,domain,0)
    grid = np.arange(-381,382,dtype=np.int64)
    losses = {}
    for g in groups:
        x = contextual(g.x).astype(np.int64)
        for w,b,s in zero.layers[:-1]:
            x = np.clip((x@w.T+b+(1<<(s-1)))>>s,0,32767)
        if x[0,units].any() or not np.all(x[:,units]==x[:,units[:1]]):
            raise ValueError('invalid hidden response')
        acc = (x-x[0])@zero.layers[-1][0][OUTPUT]
        active = np.flatnonzero(x[:,units[0]]>0)
        for i in active:
            if g.x[i,159]!=Q or not np.isfinite(g.y[i,OUTPUT]):
                raise ValueError('not a labeled queue move')
            z = acc[i]+grid*x[i,units[0]]
            y = np.clip(np.sign(z)*((abs(z)+1024)>>11),-32768,32767)
            err = abs(y-g.y[i,OUTPUT]*Q)
            losses.setdefault(g.seed,[]).append(np.where(err<=32,err**2/2,32*(err-16)))
    if len(losses)<2:
        raise ValueError('need at least two active training worlds')
    loss = np.mean([np.mean(losses[s],axis=0) for s in sorted(losses)],axis=0)+grid**2/128
    coef = int(grid[np.lexsort((grid,abs(grid),loss))[0]])
    return install(parent,domain,coef)[0],dict(domain=domain,coefficient=coef,worlds=sorted(losses))


def check(parent,net,x,domain):
    validate_inputs(x)
    before,after = infer(parent,x),infer(net,x)
    active = (x[:,159]==Q)&(x[:,129+domain]==Q)&(x[:,80+domain]>PIVOT)
    diff = before!=after
    if diff[~active].any() or np.delete(diff,OUTPUT,axis=1).any():
        raise ValueError('non-target output changed')
    return int(diff.sum())