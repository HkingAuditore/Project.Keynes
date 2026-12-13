"""Compare two frozen PKML runs without using held-out scores to choose weights."""
import argparse
import json
from pathlib import Path

import numpy as np
from audit import check_lineage, decode
from collect import atomic, digest
from feature_spec import Q
from risk import explain
from train import dataset, infer, lineage, metrics, utility


def check_extension(before, after, manifest, original, combined):
    added = manifest['added']
    if (not added or manifest['original'] != before or added.keys() & before.keys()
            or after != {**before, **added}):
        raise ValueError('not a strict extension of the original groups')
    for part in ('validation', 'test'):
        keys = lambda data: [(g.seed, g.day) for g in data[part]]
        if keys(original) != keys(combined):
            raise ValueError('held-out windows changed')


def completion_errors(groups, predict, column, rules):
    # Exclude the reference itself: its paired residual is identically zero.
    actual, estimated = [], []
    for g in groups:
        ref = g.baseline if rules else 0
        y = g.y[:, column]
        pred = predict(g.x)[:, column]
        valid = np.isfinite(y) & np.isfinite(y[ref]) & (np.arange(len(y)) != ref)
        actual.extend(y[valid] - y[ref])
        estimated.extend(pred[valid] - pred[ref])
    truth, pred = np.asarray(actual), np.asarray(estimated)
    error = abs(truth - pred)
    event = truth != 0
    def summarize(mask):
        return dict(n=int(mask.sum()), mae=float(error[mask].mean()) if mask.any() else None)
    # Discrete count, nearest integer with half ties away from zero.
    return dict(event=summarize(event), unchanged=summarize(~event),
                false_positives=int((~event & (abs(pred) >= .5)).sum()),
                correct_direction_events=int((event & (abs(pred) >= .5) & (truth * pred > 0)).sum()),
                max_error_q12=float(error.max() * Q) if len(error) else None)


def evaluate(groups, predict):
    result = metrics(groups, predict)
    del result['groups']
    result['completed'] = {ref: {days: completion_errors(groups, predict, col, ref == 'rules')
                                for days, col in [('30', 12), ('90', 28)]}
                           for ref in ('hold', 'rules')}
    return result


def coverage(groups, bounds):
    # A single unsupported candidate disqualifies the entire packet in-game.
    lo, hi = bounds
    eligible = [g for g in groups if ((g.x >= lo) & (g.x <= hi)).all()]
    return dict(total_groups=len(groups), supported_groups=len(eligible),
                supported_windows=[[g.seed, g.day] for g in eligible])


def compare(original, models, combined, event_models, out):
    runs = [(original, models), (combined, event_models)]
    for root, weights in runs:
        check_lineage(root, weights)
    before, after = lineage(original), lineage(combined)
    base, extended = dataset(original), dataset(combined)
    manifest = json.loads((combined / 'extension.json').read_text())
    check_extension(before, after, manifest, base, extended)
    report = dict(release_authorized=False, original=before, added=manifest['added'])
    for part in ('validation', 'test'):
        groups = base[part]
        scores = {'zero': evaluate(groups, lambda x: np.zeros((len(x), 32))),
                  'rules_regret': float(np.mean([utility(g.y).max() - utility(g.y)[g.baseline] for g in groups]))}
        for label, (_, weights) in zip(('before', 'after'), runs):
            scores[label] = {}
            for name in ('linear', 'tiny', 'small'):
                path = weights / (name + '.pkml')
                q, bounds, margin = decode(path.read_bytes())
                if part == 'validation':
                    explain(groups, q, margin)
                result = evaluate(groups, lambda x: infer(q, x) / Q)
                scores[label][name] = dict(result, **coverage(groups, bounds), margin_q12=margin, sha256=digest(path))
        report[part] = scores
    for root, weights in runs:
        check_lineage(root, weights)
    if before != lineage(original) or after != lineage(combined):
        raise ValueError('inputs changed during comparison')
    atomic(out, report)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for field in ('original', 'models', 'combined', 'event_models', 'out'):
        parser.add_argument(field, type=Path)
    compare(**vars(parser.parse_args()))