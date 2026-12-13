"""Quantization-aware land readout on isolated paths of a frozen PKML4 MLP."""
from itertools import product
import numpy as np
from collect import split
from feature_spec import Q, validate_packet
from food_context import FoodContext, infer
from land_effects import window
from train import AccumulatorRelative, DIMS

OUTPUTS = (14, 15, 30, 31)
# Presence plus one nonnegative target attribute (or its clipped complement).
# No map ids, country identifiers, dates or holdout statistics enter the grid.
BASIS = tuple(product((140, 141, 142), (8, 24, 64), (1, -1)))


# Preserve variation among equally distant targets without new runtime inputs.
# Coefficients act on Q12 value, distance and rule score, not target identifiers.
JOINT_BASIS = tuple((v, d, s, sign) for v, d, s in (
    (16, -32, 4), (16, 32, 4), (8, -64, 8), (8, 64, 8),
    (32, -64, 8), (32, 64, 8)) for sign in (1, -1))


def coefficients(basis):
    if basis in JOINT_BASIS:
        return basis[:3]
    if basis not in BASIS:
        raise ValueError('unknown land projection')
    return tuple(basis[1] if j == basis[0] else 0 for j in range(140, 143))


def projection(x, basis):
    acc = x[:, 140:143].astype(np.int64) @ coefficients(basis)
    # ReLU zeroes all negative accumulators, including negative halfway cases.
    attr = np.clip((acc + 4) >> 3, 0, 32767)
    return attr if basis[-1] == 1 else 32767 - attr


def install(parent, basis, weights):
    if (not isinstance(parent, FoodContext) or weights.shape != (4, 2)
            or weights.dtype.kind != 'i' or weights.min() < -127 or weights.max() > 127):
        raise ValueError('invalid land readout')
    q = AccumulatorRelative((w.copy(), b.copy(), s) for w, b, s in parent.layers)
    if ((160, *(len(w) for w, b, s in q)) not in DIMS.values() or len(q) not in (3, 4)
            or [s for w, b, s in q] != [3] + [5]*(len(q)-2) + [11]
            or q[-1][0][list(OUTPUTS)].any() or q[0][0][:, 138:143].any()):
        raise ValueError('requires unused land inputs and outputs')
    coeff, direction = coefficients(basis), basis[-1]
    for j, (w, b, _) in enumerate(q[:-1]):
        free = np.flatnonzero((w == 0).all(1) & (b == 0) & (q[j+1][0] == 0).all(0))
        if len(free) < 2:
            raise ValueError('missing disconnected land paths')
        a, z = free[:2]
        if not j:
            w[a, [138, 139]] = (64, -64)
            w[z, 140:143] = coeff
        elif j == 1:
            w[a, gate] = 32
            # Clipping in layer 1 bounds the attribute at 32767. Cancel it
            # entirely when the candidate is not a new expansion.
            w[z, gate] = 32
            w[z, attr] = direction * 32
            b[z] = -32 * 32767 if direction == 1 else 0
        else:
            w[a, gate] = w[z, attr] = 32
        gate, attr = a, z
    q[-1][0][np.ix_(OUTPUTS, [gate, attr])] = weights
    return FoodContext(q)


def observations(groups):
    if not groups or len({(g.seed, g.day) for g in groups}) != len(groups):
        raise ValueError('missing or repeated land windows')
    worlds = {}
    for g in sorted(groups, key=lambda item: (item.seed, item.day)):
        if split(g.seed) != 'train':
            raise ValueError('training seeds only')
        validate_packet(g.x, g.targets)
        detail = window(g)
        if not detail or g.x[0, 138] or g.targets[g.baseline][2] < 0:
            raise ValueError('need a rule expansion against hold')
        # Do not overweight the rule tile via its inherited policy variants.
        ids = [r['action'] for r in detail['rows'] if r['same_package'] and r['cell'] >= 0]
        if len(ids) < 2 or g.x[ids, 139].any():
            raise ValueError('need multiple expansion targets, not reinforcements')
        y = g.y[np.ix_(ids, OUTPUTS)] * Q
        if not np.isfinite(y).all() or g.y[0, list(OUTPUTS)].any():
            raise ValueError('invalid land deltas')
        worlds.setdefault(g.seed, []).append((g.x[ids].astype(np.int64), y))
    return worlds


def huber(residual):
    err = abs(residual)
    return np.where(err <= Q/4, err**2/2, (Q/4)*(err-Q/8))


def distinguishable(attr, sizes):
    # Structural guard independent of outcomes: a constant activation across
    # every alternative in a packet cannot support any ranking for that packet.
    cursor = 0
    for n in sizes:
        if n < 2 or cursor+n > len(attr) or np.ptp(attr[cursor:cursor+n]) == 0:
            return False
        cursor += n
    return cursor == len(attr) and cursor > 0


def world_loss(windows, basis, grid, pairwise, require_spread):
    # Only within-world sufficient statistics are shared. Keep actual ties in
    # the pair loss, and distinguish clipping failure from a zero-cost world.
    loss = np.zeros((4, len(grid), len(grid)))
    for x, targets in windows:
        attr = projection(x, basis)
        n = len(x)
        if require_spread and not distinguishable(attr, [n]):
            return None
        weight = 1/(len(windows)*n)
        predictions = []
        for a, target in zip(attr, targets, strict=True):
            acc = grid[:, None]*32767 + grid[None, :]*a
            pred = np.sign(acc)*((abs(acc)+1024) >> 11)
            predictions.append(pred)
            loss += weight*huber(pred - target[:, None, None])
        if pairwise:
            for i in range(n):
                for j in range(i):
                    delta = targets[i] - targets[j]
                    loss += (2*weight/(n-1))*huber(predictions[i]-predictions[j]-delta[:, None, None])
    return loss


def fit_folds(groups, *, pairwise=False, require_spread=False, cross=True, joint=False):
    worlds = observations(groups)
    if len(worlds) < 2:
        raise ValueError('need independent training worlds')
    grid = np.arange(-127, 128, dtype=np.int64)
    penalty = (grid[:, None]**2 + grid[None, :]**2)/16
    exclusions = [None, *sorted(worlds)] if cross and len(worlds) >= 3 else [None]
    best = {}
    for basis in (JOINT_BASIS if joint else BASIS):
        costs = {s: world_loss(ws, basis, grid, pairwise, require_spread) for s, ws in worlds.items()}
        for held in exclusions:
            # Do not subtract the held-out loss from a grand total: floating
            # cancellation or a failed spread check could leak into this fold.
            included = [cost for s, cost in costs.items() if s != held]
            if any(cost is None for cost in included):
                continue
            loss = sum(included)/len(included) + penalty
            minimum = float(loss.min(axis=(1, 2)).sum())
            if held not in best or minimum < best[held][0]:
                pair = np.unravel_index(loss.reshape(4, -1).argmin(1), loss.shape[1:])
                best[held] = minimum, basis, grid[np.stack(pair, axis=1)]
    if len(best) != len(exclusions):
        raise ValueError('no attribute separates targets in each training window')
    params = {s: (basis, w) for s, (_, basis, w) in best.items()}
    return params.pop(None), params


def fit(groups, *, pairwise=False, require_spread=False, joint=False):
    return fit_folds(groups, pairwise=pairwise, require_spread=require_spread, cross=False, joint=joint)[0]


def check(parent, net, x):
    before, after = infer(parent, x), infer(net, x)
    changed = before != after
    eligible = (x[:, 138] == Q) & (x[:, 139] == 0)
    if changed[~eligible].any() or np.delete(changed, OUTPUTS, axis=1).any():
        raise ValueError('land readout modified unrelated predictions')
    return int(changed.any(axis=1).sum())