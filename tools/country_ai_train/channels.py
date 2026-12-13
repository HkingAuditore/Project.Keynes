"""Offline structural prior for PKML 2. No learned edges from held-out data."""
import numpy as np


# Each of the 40 action fields belongs to exactly one instrument. Domain and
# queue metadata must follow their own target; state inputs condition all paths.
CHANNELS = ('food','tax','research','land')
ACTION = np.array([0,2,1,1,1]+[2]*13+[3]*5+[2]*17)


def action_routes(x,y,mask,anchor):
    """Collect inclusion-minimal explanations of *observed* within-packet deltas.

    Seeing a land-only difference and a land+research difference for the same
    outcome does not by itself implicate research. If only joint evidence exists,
    keep all possible routes. This is a sparsity prior, not causal identification.
    """
    n=len(x)
    if (not n or x.shape!=(n,160) or y.shape!=(n,32) or mask.shape!=y.shape or mask.dtype.kind!='b'
            or anchor.shape!=(n,) or anchor.dtype.kind not in 'iu' or not np.isfinite(x).all()
            or not np.isfinite(y[mask]).all()):
        raise ValueError('invalid action evidence')
    starts=np.r_[0,np.flatnonzero(anchor[1:]!=anchor[:-1])+1]
    ends=np.r_[starts[1:],n]
    if (not np.array_equal(starts,anchor[starts]) or (ends-starts<2).any() or (ends-starts>16).any()
            or not np.array_equal(x[anchor,:120],x[:,:120])):
        raise ValueError('invalid action evidence windows')
    counts=np.zeros((16,32),dtype=np.int64)
    for start,end in zip(starts,ends):
        a,b=np.triu_indices(end-start,1)+start
        changed=x[a,120:]!=x[b,120:]
        signatures=sum(changed[:,ACTION==k].any(1).astype(np.int64)<<k for k in range(4))
        observed=mask[a]&mask[b]&(y[a]!=y[b])
        np.add.at(counts,signatures,observed)
    # Signature zero records collisions, never positive evidence for a route.
    routes=np.zeros((4,32),dtype=bool)
    for s in range(1,16):
        minimal=counts[s]>0
        for t in range(1,s):
            if t&s==t:
                minimal &= counts[t]==0
        for k in range(4):
            if s & (1<<k):
                routes[k] |= minimal
    return routes,counts


def summarize_routes(routes,counts):
    return dict(instruments=list(CHANNELS),
                allowed_outputs={name:np.flatnonzero(r).tolist() for name,r in zip(CHANNELS,routes)},
                indistinguishable_pairs=counts[0].tolist(),
                differing_pairs_by_action_mask=counts.tolist())


def channel_masks(dims,routes):
    if (dims not in ((160,64,32,32),(160,128,128,64,32)) or routes.shape!=(4,32)
            or routes.dtype.kind!='b'):
        raise ValueError('unsupported channel graph')
    labels=[]
    for width in dims[1:-1]:
        # Keep the signed fiscal paths of train.fit: food +/-, three taxes +/-.
        # Balance the remaining units so all four channels have equal capacity.
        labels.append(np.concatenate(([0,0,1,1,1,1,1,1],
            np.repeat(np.arange(4),width//4-np.array([2,6,0,0])))))
    first=np.ones((160,dims[1]),dtype=bool)
    first[120:] = ACTION[:,None]==labels[0]
    return [first,*(a[:,None]==b for a,b in zip(labels,labels[1:])),routes[labels[-1]]]


def initialize_food(layers,allowed):
    # Replace six random units in the food channel, never the signed paths
    # at 0..7. A food rate is non-positive. ReLU makes the marginal response
    # depend on the last committed state; no direction of utility is imposed.
    source=np.array([120])
    for j,(w,b) in enumerate(layers[:-1]):
        units=np.flatnonzero(allowed[j][source].all(0))
        units=units[units>=8][:6]
        if len(units)!=6:
            raise ValueError('missing food channel units')
        w[:,units]=0.
        b[units]=0.
        if j==0:
            # Hunger, essentials shortfall, household income, disposable
            # balance, carrying overload, and treasury flow per capita.
            w[120,units]=-4.
            w[[4,3,32,32,5,19],units]=[-4.,4.,-4.,-4.,-1.,-2.]
            w[33,units[3]]=4.
            b[units[1]]=-4.
            b[units[4]]=1.
        else:
            w[source,units]=2. if j==1 else 1.
        source=units
    return source


def initialize_moves(layers,allowed):
    # Four trainable paths, one per domain, with no technology IDs. At init
    # ReLU(2*domain + 4*operation - 4) is 2 for MOVE in that domain, 0 for
    # hold, append and insert. Later layers carry this signal at scale 4.
    source=np.arange(129,133)
    for j,(w,b) in enumerate(layers[:-1]):
        units=np.flatnonzero(allowed[j][source].all(0))[:4]
        if len(units)!=4 or (not j and not allowed[j][159,units].all()):
            raise ValueError('missing research paths')
        w[:,units]=0.
        w[source,units]=2. if j<2 else 1.
        if not j:
            w[159,units]=4.
            b[units]=-4.
        source=units
    return source


def restricted_head(hidden,y,mask,allowed,initializer):
    # Solve the constrained ridge problem rather than deleting fitted weights
    # from a dense solution that may already rely on those other columns.
    w=np.zeros(allowed.shape)
    for pattern in np.unique(allowed.T,axis=0):
        if pattern.any():
            outputs=(allowed.T==pattern).all(1)
            w[np.ix_(pattern,outputs)]=initializer(hidden[:,pattern],y[:,outputs],mask[:,outputs])
    return w