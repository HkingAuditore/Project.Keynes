"""Local exchange on full packets. Only training inputs, never intervention outcomes."""
import numpy as np


def refine(sides,start,world,cost,chosen,budget):
    # A requirement is a single out-of-range side of one decision packet.
    # A target can only borrow evidence from *other* worlds. Do not treat
    # this as a blind test: all these training inputs guide selection.
    if len(set(world))<2:
        raise ValueError('cross-world search needs multiple complete worlds')
    target,feature=np.nonzero(sides>start)
    if not len(target):
        raise ValueError('already covered')
    threshold=sides[target,feature]
    # Store only the selected witnesses. Compute candidate rows in blocks
    # so memory does not grow quadratically in the number of surveyed days.
    def witness(ids,cols):
        return ((world[ids,None]!=world[target[cols]]) &
                (sides[np.ix_(ids,feature[cols])]>=threshold[cols]))

    def options(retained):
        used=sum(int(cost[i]) for i in retained)
        missing=np.ones(len(target),bool)
        for i in retained:
            missing &= ~witness([i],slice(None))[0]
        cols=np.flatnonzero(missing)
        _,starts=np.unique(target[cols],return_index=True)
        covered=len(world)-len(starts)
        yield (covered,-len(cols),-used),retained
        if not len(cols):
            return
        allowed=cost<=budget-used
        allowed[list(retained)]=False
        ids=np.flatnonzero(allowed)
        for offset in range(0,len(ids),64):
            block=ids[offset:offset+64]
            hits=witness(block,cols)
            # A packet counts only if ALL still missing bounds now fit.
            full=np.logical_and.reduceat(hits,starts,axis=1).sum(axis=1)
            partial=hits.sum(axis=1)
            for i,n,m in zip(block,full,partial):
                yield (covered+int(n),int(m)-len(cols),-used-int(cost[i])),sorted(retained+[int(i)])

    current=sorted(chosen)
    score=next(options(current))[0]
    # Fixed iteration limit and stable ordering; no wall-clock cut-off.
    for _ in range(2*len(current)+1):
        best,selection=score,current
        for drop in [None,*current]:
            for key,ids in options([i for i in current if i!=drop]):
                # No evidence can transfer when each world contributes
                # only a unique extreme. Never replace a real plan by none.
                if ids and key>best:
                    best,selection=key,ids
        if best==score:
            break
        score,current=best,selection
    return current,score[0]