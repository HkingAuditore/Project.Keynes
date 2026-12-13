"""Input collisions and irreducible errors within training decisions, not held-out outcomes."""
import argparse
from collections import Counter, defaultdict
from itertools import combinations
import json
from pathlib import Path
import numpy as np
from collect import atomic, split
from sample_plan import limits
from train import dataset, utility


def buckets(rows):
    indices = defaultdict(list)
    for i, row in enumerate(rows):
        indices[tuple(row)].append(i)
    return [ids for ids in indices.values() if len(ids) > 1]


def analyze(packets, groups):
    limits(packets)
    surveyed = {}
    extras = Counter()
    affected = 0
    for p in packets:
        rows = p['actions']
        collisions = buckets(a[4:] for a in rows)
        affected += bool(collisions)
        extras.update(rows[i][0] for ids in collisions for i in ids[1:])
        surveyed[p['seed'], p['day']] = p
    if not groups:
        raise ValueError('no observed training decisions')
    errors = np.zeros(32)
    counts = np.zeros(32, dtype=int)
    pairs = differing = ranked = 0
    completion = [0, 0]
    examples = []
    regret, stable_regret = [], []
    for g in groups:
        p = surveyed.pop((g.seed, g.day), None)
        rows = [[*t, 0, *x.tolist()] for t, x in zip(g.targets, g.x)]
        if (split(g.seed) != 'train' or not p or p['baseline'] != g.baseline or
                p['actions'] != rows or g.y.shape != (len(rows), 32)):
            raise ValueError('duplicate or unmatched training observation')
        counts += np.isfinite(g.y).sum(0)
        scores = utility(g.y)
        eligible = np.ones(len(rows), dtype=bool)
        stable = eligible.copy()
        for ids in buckets(g.x):
            # Offline argmax can choose any bucket, but only its first member.
            eligible[ids[1:]] = False
            stable[ids] = False
            stable[min(ids, key=g.targets.__getitem__)] = True
            for j, col in enumerate(g.y[ids].T):
                valid = col[np.isfinite(col)]
                if len(valid) > 1:
                    errors[j] += np.abs(valid - np.median(valid)).sum()
            for a, b in combinations(ids, 2):
                pairs += 1
                overlap = np.isfinite(g.y[a]) & np.isfinite(g.y[b])
                delta = overlap & (g.y[a] != g.y[b])
                differing += int(delta.any())
                u, v = utility(np.where(overlap, g.y[[a,b]], np.nan))
                ranked += int(u != v)
                for k in range(2):
                    completion[k] += int(delta[12 + 16*k])
                if len(examples) < 8:
                    examples.append(dict(seed=g.seed, day=g.day, targets=[g.targets[a], g.targets[b]],
                                         different_outputs=np.flatnonzero(delta).tolist()))
        if (np.isfinite(g.y) == np.isfinite(g.y[0])).all():
            regret.append(float(scores.max() - scores[eligible].max()))
            stable_regret.append(float(scores.max() - scores[stable].max()))
    return dict(training_only=True, release_authorized=False, surveyed=len(packets), affected=affected,
                extra_by_kind=dict(extras), observed=len(groups), pairs=pairs, differing_pairs=differing,
                unequal_utility_pairs=ranked, unequal_completion_pairs=completion, examples=examples,
                observed_labels=int(counts.sum()), pooled_mae_floor=float(errors.sum()/counts.sum()) if counts.sum() else None,
                output_mae_floor=[float(e/n) if n else None for e,n in zip(errors,counts)],
                target_tie_regret_floor=float(np.mean(stable_regret)) if stable_regret else None,
                equal_mask_groups=len(regret), first_index_regret_floor=float(np.mean(regret)) if regret else None)


def report(survey, directory):
    data = json.loads(survey.read_text(encoding='utf8'))
    for path in directory.glob('*/group.json'):
        if not json.loads(path.read_text(encoding='utf8'))['build'].startswith(data['build'] + ':'):
            raise ValueError('survey build mismatch')
    return analyze(data['packets'], dataset(directory)['train'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for key in ('survey', 'groups', 'out'):
        parser.add_argument(key, type=Path)
    args = parser.parse_args()
    atomic(args.out, report(args.survey, args.groups))