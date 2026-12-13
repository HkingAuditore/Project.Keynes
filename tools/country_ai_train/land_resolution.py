"""Training-only attribution of target ties. Never selects or changes a command."""
from collections import Counter
from itertools import combinations

import numpy as np
from scoring import policy_score, trunc


def numerators(values, weights):
    # Six is the LCM of the within-group divisors. Keep the common denominator
    # implicit so neither diagnostic uses a floating-point ranking.
    exact = grouped = 0
    for offset, horizon in ((0, 4), (16, 6)):
        v = list(map(int, values[offset:offset+16]))
        totals = (v[0]-v[1], v[2]+v[3], v[4]+v[5], sum(v[8:11]), sum(v[11:14]), v[14]+v[15])
        for n, d, weight in zip(totals, (2, 2, 2, 3, 3, 2), weights, strict=True):
            exact += horizon * int(weight) * n * (6//d)
            grouped += horizon * int(weight) * trunc(n, d)
    return exact, grouped


def diagnose(x, y, weights, order):
    if (x.shape != (len(y), 160) or y.shape != (len(x), 32) or y.dtype.kind != 'i'
            or len(weights) != 6 or any(w <= 0 for w in weights)):
        raise ValueError('invalid scoring inputs')
    rows = order['targets']
    nums = {}
    for row in rows:
        arm = row['arm']
        if arm in nums or not 0 <= arm < len(y) or not np.isfinite(row['utility_q12']):
            raise ValueError('invalid land arm')
        nums[arm] = numerators(y[arm], weights)
        if (trunc(nums[arm][1], 10*sum(weights)) != row['score'] or
                policy_score(y[arm], weights) != row['score']):
            raise ValueError('land ranking disagrees with native scoring contract')
    ties = Counter()
    correct = incorrect = exact_correct = exact_incorrect = 0
    for left, right in combinations(rows, 2):
        if left['utility_q12'] == right['utility_q12']:
            continue
        a, b = sorted((left, right), key=lambda r: -r['utility_q12'])
        i, j = a['arm'], b['arm']
        exact_correct += int(nums[i][0] > nums[j][0])
        exact_incorrect += int(nums[i][0] < nums[j][0])
        if a['score'] > b['score']:
            correct += 1
        elif a['score'] < b['score']:
            incorrect += 1
        elif np.array_equal(x[i], x[j]):
            ties['features'] += 1
        elif np.array_equal(y[i], y[j]):
            ties['prediction'] += 1
        elif nums[i][1] != nums[j][1]:
            ties['final_division'] += 1
        elif nums[i][0] != nums[j][0]:
            ties['group_division'] += 1
        else:
            ties['cancellation'] += 1
    pairs = correct + incorrect + sum(ties.values())
    if len(rows) < 2 or pairs != order['pairs']:
        raise ValueError('land pair count changed')
    return dict(pairs=pairs, correct=correct, incorrect=incorrect, ties=dict(ties),
                exact_correct=exact_correct, exact_incorrect=exact_incorrect,
                exact_tied=pairs-exact_correct-exact_incorrect)
