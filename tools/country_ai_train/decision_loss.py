"""Optional supervised regret objective; no live scoring or eligibility changes."""
import numpy as np
from feature_spec import Q
from scoring import policy_score


def regret_gradient(values, y, mask, hold):
    # Common measured utility is linear inside a packet. Differentiating only
    # the most costly competing arm avoids overweighting large candidate sets.
    from train import utility
    if (not len(y) or y.shape != (len(y),32) or values.shape != y.shape or mask.shape != y.shape
            or hold.shape != (len(y),) or hold.dtype.kind not in 'iu' or mask.dtype.kind != 'b'
            or not np.isfinite(values).all() or not np.isfinite(y[mask]).all()):
        raise ValueError('invalid supervised decision batch')
    starts = np.r_[0, np.flatnonzero(hold[1:] != hold[:-1])+1]
    sizes = np.diff(np.r_[starts,len(y)])
    if (sizes<2).any() or (sizes>16).any() or not np.array_equal(hold[starts],starts):
        raise ValueError('incomplete decision packets')
    delta = values-values[hold]
    clipped = np.clip(delta,-8,32767/Q)
    result = np.zeros_like(values,dtype=float)
    for start, n in zip(starts,sizes):
        ids = slice(start,start+n)
        common = mask[ids].all(0)
        # Reuse the exact external evaluation axes, including hunger's sign,
        # renormalization after masking and both time horizons.
        direction = utility(np.where(common,np.eye(32),np.nan))
        actual = utility(np.where(common,y[ids],np.nan))
        best = actual == actual.max()
        if best.all():
            continue
        scores = clipped[ids] @ direction
        errors = scores - actual
        peak = errors[~best].max()
        violation = peak - errors[best].mean()
        if violation <= 0:
            continue
        worst = (~best) & (errors == peak)
        # Huber on the positive margin violation. Average exact ties on both
        # sides, without using arbitrary IDs, order or hidden outcome values.
        factor = (worst/worst.sum() - best/best.sum())*min(.1,violation)/len(starts)
        result[ids] = factor[:,None]*direction*(delta[ids]==clipped[ids])
    np.add.at(result,hold,-result.copy())
    return result


def stopping_regret(groups, profiles, predictions):
    from train import utility
    if (not groups or predictions.shape != (sum(len(g.x) for g in groups),32)
            or predictions.dtype.kind != 'i' or predictions.min() < -32768 or predictions.max() > 32767
            or len({g.seed for g in groups}) != 1 or len({g.day for g in groups}) != len(groups)):
        raise ValueError('expected one complete integer early stopping world')
    losses = []
    start = 0
    for g in groups:
        profile = profiles[g.seed,g.day]
        scores = [policy_score(row,profile) for row in predictions[start:start+len(g.x)]]
        start += len(g.x)
        pick = min(range(len(scores)),key=lambda i:(-scores[i],*g.targets[i]))
        observed = utility(g.y)
        losses.append(observed.max()-observed[pick])
    return float(np.mean(losses))
