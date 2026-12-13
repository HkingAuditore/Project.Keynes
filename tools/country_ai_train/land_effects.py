"""Paired land policy outcomes, never mixing subsidy/tax/research arms into target ranks."""
import argparse
from pathlib import Path

import numpy as np

from collect import atomic, split
from train import lineage, paired_groups, utility


def window(group):
    if split(group.seed) != 'train':
        raise ValueError('land sampling diagnostics require a training world')
    base = group.baseline
    # Kind 5 changes only the land component of the rule package. Other kinds
    # may inherit that same target but are not independent land choices.
    choices = [base] + [i for i, kind in enumerate(group.kinds) if kind == 5]
    if not any(group.targets[i][2] >= 0 for i in choices):
        return None
    peers = set()
    rows = []
    for i in dict.fromkeys([0, *choices]):
        kind, tech, cell = group.targets[i]
        if i in choices:
            if (tech != group.targets[base][1] or cell in peers or
                    not np.array_equal(group.x[i, :138], group.x[base, :138]) or
                    not np.array_equal(group.x[i, 143:], group.x[base, 143:])):
                raise ValueError('duplicate land target or changed non-land policy')
            peers.add(cell)
        effects = {}
        for label, ref in [('hold', 0), ('rules', base)]:
            delta = group.y[i] - group.y[ref]
            if not np.isfinite(delta[[14, 15, 30, 31]]).all():
                raise ValueError('missing land observation')
            effects[label] = {}
            for days, j in [(30, 0), (90, 16)]:
                def observed(offset):
                    value = delta[j+offset]
                    return float(value) if np.isfinite(value) else None
                effects[label][str(days)] = dict(
                    population_share=observed(0), hunger_share=observed(1),
                    satisfaction=observed(2), cash_per_initial_person_millions=observed(4),
                    territory=observed(14), starts_minus_failures=observed(15))
        rows.append(dict(action=i, kind=kind, cell=cell, same_package=i in choices,
                         reinforce=bool(group.x[i, 139]), delta=effects))
    # Score only common, observed labels. The same outcome can arise from a
    # later RULES decision; endpoint counts do not prove a specific tile settled.
    y = group.y[choices]
    scores = utility(y)
    for i, score in zip(choices, scores):
        next(row for row in rows if row['action'] == i)['utility_vs_rules'] = float(score - scores[0])
    return dict(seed=group.seed, day=group.day, baseline=base, rows=rows,
                best_actions=[choices[i] for i in np.flatnonzero(scores == scores.max())],
                rules_regret=float(scores.max() - scores[0]))


def report(directory):
    files = lineage(directory)
    groups = paired_groups(directory)['train']
    if lineage(directory) != files:
        raise ValueError('group set changed while loading')
    windows = [result for g in groups if (result := window(g)) is not None]
    return dict(training_only=True, release_authorized=False, lineage=files,
                training_groups=len(groups), windows=windows)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('groups', type=Path)
    parser.add_argument('out', type=Path)
    args = parser.parse_args()
    atomic(args.out, report(args.groups))