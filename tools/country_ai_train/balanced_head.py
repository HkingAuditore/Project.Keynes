"""Training-only fixed-encoder ablation on the combined economic folds."""
from collections import Counter
import numpy as np
from collect import split
from train import DIMS, HoldRelative, Q, raw_infer, quantize

VARIANTS = {'uniform':(False,.1), 'balanced':(True,.1),
            'tight':(False,1/128), 'balanced_tight':(True,1/128)}


def mass(groups):
    dates = Counter(g.seed for g in groups)
    if (len(dates)<2 or any(split(s)!='train' for s in dates)
            or len({(g.seed,g.day) for g in groups})!=len(groups)
            or any(not 2<=len(g.x)<=16 or g.kinds[0]!=0 for g in groups)):
        raise ValueError('expected unique multi-world training packets')
    # Hold has zero contrast. Preserve total non-hold mass for the ridge penalty.
    total = sum(len(g.x)-1 for g in groups)
    return np.concatenate([np.r_[0.,np.full(len(g.x)-1,
        total/(len(dates)*dates[g.seed]*(len(g.x)-1)))] for g in groups])


def solve(x,y,weights,knee):
    if (x.ndim!=2 or y.shape!=(len(x),32) or weights.shape!=(len(x),)
            or not np.isfinite(weights).all() or (weights<0).any() or not weights.any()
            or not np.isfinite(x).all() or np.isinf(y).any() or not 0<knee<=1):
        raise ValueError('invalid robust regression')
    head = np.zeros((x.shape[1],32))
    penalty = np.eye(x.shape[1])
    for j in range(32):
        valid = np.isfinite(y[:,j]) & (weights>0)
        z, target = x[valid], y[valid,j]
        if not target.any(): continue
        for _ in range(12):
            err = np.abs(z@head[:,j]-target)
            weighted = z.T*(weights[valid]*knee/np.maximum(knee,err))
            head[:,j] = np.linalg.solve(weighted@z+penalty,weighted@target)
    return head


def readout(parent,groups,variant):
    if (type(parent) is not HoldRelative or variant not in VARIANTS
            or (160,*(len(b) for _,b,_ in parent)) not in DIMS.values()):
        raise ValueError('expected PKML2 MLP and registered objective')
    balanced,knee = VARIANTS[variant]
    weights = mass(groups)
    if not balanced: weights = (weights>0).astype(float)
    # raw_infer treats the final supplied layer as signed. Restore its ReLU.
    h = np.maximum(0,raw_infer(parent[:-1],np.vstack([g.x for g in groups])))
    starts = np.cumsum([0]+[len(g.x) for g in groups[:-1]])
    hold = np.repeat(starts,[len(g.x) for g in groups])
    y = np.vstack([g.y for g in groups])
    head = solve((h-h[hold])/Q,np.where(np.isfinite(y[hold]),y,np.nan),weights,knee)
    return HoldRelative(list(parent[:-1])+quantize([(head,np.zeros(32))]))
