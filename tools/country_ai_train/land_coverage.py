"""Diagnose frozen policy blind spots on audited training-only land windows."""
import argparse
import hashlib
import json
from itertools import combinations
from pathlib import Path

import numpy as np

from collect import atomic, digest
from feature_spec import NAMES
from food_context import decode
from land_rank import evaluate, load, rank


def inspect_targets(group, scores, bounds):
    # rank() enforces the complete-package and common-observation contracts.
    result = rank(group, scores)
    ids = [row['arm'] for row in result['targets']]
    if (bounds.shape != (2, 160) or bounds.dtype.kind != 'i'
            or np.any(bounds[0] > bounds[1])):
        raise ValueError('invalid model feature ranges')
    columns = {}
    for j in range(138, 143):
        observed = group.x[ids, j]
        lo, hi = map(int, bounds[:, j])
        columns[NAMES[j]] = dict(calibration=[lo, hi],
            observed=[int(observed.min()), int(observed.max())],
            outside=int(((observed < lo) | (observed > hi)).sum()))
    ties = correct = incorrect = 0
    for a, b in combinations(result['targets'], 2):
        if a['utility_q12'] == b['utility_q12']:
            continue
        if a['score'] == b['score']:
            ties += 1
        elif (a['score'] > b['score']) == (a['utility_q12'] > b['utility_q12']):
            correct += 1
        else:
            incorrect += 1
    # Equal observed outcomes are not ranking evidence. Distinguish ties from
    # genuine half-correct ordering, even when both yield a headline 50%.
    return dict(cells=[r['cell'] for r in result['targets']], features=columns,
                pairs=result['pairs'], ties=ties, correct=correct, incorrect=incorrect,
                distinct_scores=len({scores[i] for i in ids}),
                distinct_features=len({tuple(group.x[i, 138:143]) for i in ids}),
                changed_outcomes=[j for j in (14, 15, 30, 31) if np.ptp(group.y[ids, j]) > 0])


def diagnose(root, plan_sha, models, report_sha, parent):
    report = evaluate(root, plan_sha, models, report_sha, parent)
    groups, proof = load(root, plan_sha)
    if any(report[k] != v for k, v in proof.items()):
        raise ValueError('land captures changed during analysis')
    index = {(g.seed, g.day): g for g in groups}
    manifest = (models / 'report.json').read_bytes()
    if hashlib.sha256(manifest).hexdigest() != report_sha:
        raise ValueError('changed training report')
    hashes = json.loads(manifest)['models']
    cases = []
    for case in report['cases']:
        g = index[case['seed'], case['day']]
        comparisons = {}
        for name, model in case['models'].items():
            blob = (models / (name + '.pkml')).read_bytes()
            if hashlib.sha256(blob).hexdigest() != hashes[name]['sha']:
                raise ValueError('changed land model')
            _, bounds, _ = decode(blob)
            comparisons[name] = inspect_targets(g, model['full']['scores'], bounds)
            comparisons[name]['fallback'] = model['full']['reason']
        cases.append(dict(seed=g.seed, day=g.day, comparisons=comparisons))
    if load(root, plan_sha)[1] != proof or digest(models / 'report.json') != report_sha:
        raise ValueError('changed land model or observations')
    return dict(**proof, training_report=report_sha, training_only=True, release_authorized=False,
                worlds=len({g.seed for g in groups}), cases=cases)


if __name__ == '__main__':
    cli = argparse.ArgumentParser()
    cli.add_argument('root', type=Path)
    cli.add_argument('plan_sha', type=str.lower)
    cli.add_argument('models', type=Path)
    cli.add_argument('report_sha', type=str.lower)
    cli.add_argument('parent', type=Path)
    args = cli.parse_args()
    atomic(args.root / 'coverage.json', diagnose(**vars(args)))