"""Measure Tiny support transitions on an unchanged, held-out RULES history."""
import argparse
from collections import Counter
import json
from pathlib import Path

from audit import audit, check_lineage, decode, rows, verify
from benchmark import check_run, check_trace, read_trial
from collect import atomic, digest, split
from compare_completion import check_extension
from compare_runs import recording
from scoring import preferences, weights
from train import HoldRelative, dataset, lineage


def transitions(before, after):
    counts, choices = Counter(), Counter()
    seen = set()
    if not before or len(before) != len(after):
        raise ValueError('unpaired decision records')
    for left, right in zip(before, after):
        a, b = left.copy(), right.copy()
        traces = a.pop('trace'), b.pop('trace')
        key = (int(a['day']), int(a['slot']))
        if a != b or key in seen:
            raise ValueError('changed or duplicate policy record')
        seen.add(key)
        old, new = (check_trace(trace, 'SHADOW') for trace in traces)
        if {old, new} & {'startup', 'missing'}:
            if old != new:
                raise ValueError('inference schedule changed')
            continue
        def packet(trace):
            head, *blocks = trace.split(';')
            return int(head.split()[0]), [tuple(map(int, row.split()[:3])) for row in blocks]
        baseline, actions = packet(traces[0])
        if (baseline, actions) != packet(traces[1]):
            raise ValueError('candidate targets or baseline changed')
        if new == 'unsupported' and old != new:
            raise ValueError('support shrank despite strict training extension')
        label = old + '->' + new
        counts[label] += 1
        if len(actions) > 1:
            choices[label] += 1
    if not counts:
        raise ValueError('no paired evaluations')
    return dict(evaluated=sum(counts.values()), transitions=dict(counts),
                choices=sum(choices.values()), choice_transitions=dict(choices))


def shadow_only(original, models, before, combined, weights_dir, folder, seed):
    # A standalone SHADOW trace is not a paired performance run.
    if split(seed) != 'test':
        raise ValueError('test seed required')
    manifest = json.loads((combined/'extension.json').read_text(encoding='utf8'))
    parts = dataset(combined)
    check_extension(lineage(original), lineage(combined), manifest, dataset(original), parts)
    audit(original, models, before)
    check_lineage(combined, weights_dir)
    prior = json.loads((before/'paired.json').read_text(encoding='utf8'))
    trial, = [t for t in prior['trials'] if t['seed'] == seed]
    days = prior['days']
    log = (folder/'stdout.log').read_text(encoding='utf8', errors='replace')
    check_run(log, 'shadow', days, seed)
    table = preferences(log)
    if table != trial['preferences']:
        raise ValueError('personality catalog changed')
    model = weights_dir/'tiny.pkml'
    decoded = decode(model.read_bytes())
    summary, _ = read_trial(folder, days, 'SHADOW', table, decoded[2], relative=isinstance(decoded[0],HoldRelative))
    history = rows(folder)
    result = transitions(rows(before/str(seed)/'shadow'), history)
    checks = []
    for group in parts['test']:
        if group.seed == seed:
            row, = [r for r in history if int(r['day']) == group.day]
            profile = weights(table, row['personality'], row['agenda'])
            checks.append(verify(group, row, profile, 'SHADOW', decoded))
    if not checks:
        raise ValueError('no matched test decisions')
    return dict(seed=seed, days=days, paired_performance=False, release_authorized=False,
                models=[trial['shadow']['model'], digest(model)], checks=checks,
                gaps=summary['gaps'], **result)


def compare(original, models, before, combined, weights, after):
    manifest = json.loads((combined/'extension.json').read_text(encoding='utf8'))
    check_extension(lineage(original), lineage(combined), manifest, dataset(original), dataset(combined))
    for args in ((original, models, before), (combined, weights, after)):
        audit(*args)
    reports = [json.loads((root/'paired.json').read_text(encoding='utf8')) for root in (before, after)]
    days = reports[0]['days']
    a, b = [{t['seed']: t for t in report['trials']} for report in reports]
    if days != reports[1]['days'] or not a or a.keys() != b.keys():
        raise ValueError('unpaired duration or seeds')
    trials = []
    for seed in sorted(a):
        if split(seed) != 'test' or a[seed]['preferences'] != b[seed]['preferences']:
            raise ValueError('expected same test world and preferences')
        left, right = before/str(seed), after/str(seed)
        proof = recording(left/'rules')
        if proof != recording(right/'rules'):
            raise ValueError('RULES history changed')
        trials.append(dict(seed=seed, rules_sha256=proof[0],
                           **transitions(rows(left/'shadow'), rows(right/'shadow'))))
    return dict(days=days, trials=trials, release_authorized=False,
                models=[report['trials'][0]['shadow']['model'] for report in reports])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('original', 'models', 'before', 'combined', 'weights', 'after'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--shadow-only', type=int, metavar='TEST_SEED')
    args = parser.parse_args()
    seed = vars(args).pop('shadow_only')
    if seed is None:
        atomic(args.after/'shadow_changes.json', compare(**vars(args)))
    else:
        result = shadow_only(args.original, args.models, args.before, args.combined,
                             args.weights, args.after, seed)
        atomic(args.after/'shadow_only.json', result)