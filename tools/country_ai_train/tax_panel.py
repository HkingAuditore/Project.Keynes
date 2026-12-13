"""Pre-register matched tax triples from previously unsampled training worlds."""
import argparse
import json
from pathlib import Path

from collect import atomic, digest, planned_jobs, split
from completion_data import extend
from coverage_extension import verified_survey
from feature_spec import NAMES
from train import dataset, lineage


INDEX = next(i for i, name in NAMES.items() if name == 'delta_income')


def triple(packet):
    actions = packet['actions']
    base = packet['baseline']
    col = 4 + INDEX
    ref = actions[base]
    if ref[col] != 0:
        return None
    # Type differs by construction. Require identical targets, other policy
    # fields and state, not just a tax action anywhere in the packet.
    sides = {}
    for i, row in enumerate(actions):
        if (row[0] == 2 and row[col] and row[1:col] == ref[1:col]
                and row[col+1:] == ref[col+1:]):
            if row[col] in sides:
                raise ValueError('ambiguous matched tax arm')
            sides[row[col]] = i
    for step in sorted(sides):
        if step > 0 and -step in sides:
            return [sides[-step], base, sides[step]]
    return None


def choose(items, days, worlds):
    if type(worlds) is not int or worlds < 1:
        raise ValueError('invalid world count')
    selected = {}
    for packet in sorted(items, key=lambda p: (len(p['actions']), p['day'], p['seed'])):
        seed, day = packet['seed'], packet['day']
        if split(seed) != 'train':
            raise ValueError('training only')
        if seed in selected or day + 90 > days:
            continue
        contrast = triple(packet)
        if contrast:
            selected[seed] = dict(seed=seed, day=day, arms=len(packet['actions']), triple=contrast)
    if len(selected) < worlds:
        raise ValueError('insufficient complete matched training worlds')
    return list(selected.values())[:worlds]


def design(survey, original, models, worlds):
    data, _ = verified_survey(survey, original, models)
    selected = choose(data['packets'], data['days'], worlds)
    cost = sum(1 + row['arms'] for row in selected)
    return dict(build=data['build'], survey_sha256=digest(survey), worlds=worlds,
                original=lineage(original), report=digest(models/'report.json'),
                selected=selected, planned_processes=cost, process_budget=cost,
                release_authorized=False, strategy='matched_income_v1')


def freeze(survey, original, models, path, extra, out, expected):
    spec = json.loads(path.read_bytes())
    if digest(path) != expected or spec != design(survey, original, models, spec['worlds']):
        raise ValueError('tax registration changed')
    jobs = planned_jobs(path, survey, spec['build'])
    initial = {(g.seed, g.day) for g in dataset(original)['train']}
    extend(survey, path, original, models, extra, out, spec, jobs, initial)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for key in ('survey', 'original', 'models', 'plan'):
        parser.add_argument(key, type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--worlds', type=int)
    mode.add_argument('--freeze', nargs=3, metavar=('BRANCHES', 'OUT', 'SHA256'))
    args = parser.parse_args()
    inputs = args.survey, args.original, args.models
    if args.freeze:
        extra, out, expected = args.freeze
        freeze(*inputs, args.plan, Path(extra), Path(out), expected)
    else:
        if args.plan.exists():
            parser.error('choose a new registration path')
        atomic(args.plan, design(*inputs, args.worlds))
        print(digest(args.plan))