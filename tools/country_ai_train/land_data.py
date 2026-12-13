"""Append complete land windows to a previously frozen, model-bound training set."""
import argparse
import json
from pathlib import Path
from collect import planned_jobs
from completion_data import extend
from land_windows import report
from train import dataset, lineage


def original_windows(original):
    manifest = json.loads((original/'extension.json').read_text(encoding='utf8'))
    initial, added = manifest['original'], manifest['added']
    if (not initial or not added or initial.keys() & added.keys() or
            lineage(original) != {**initial, **added}):
        raise ValueError('inconsistent frozen extension')
    return {(g.seed, g.day) for g in dataset(original)['train']}


def freeze(survey, plan, original, models, extra, out):
    if out.exists():
        raise ValueError('choose a fresh dataset directory')
    spec = json.loads(plan.read_text(encoding='utf8'))
    if report(survey, spec['process_budget']) != spec:
        raise ValueError('land plan or source log changed')
    jobs = planned_jobs(plan, survey, spec['build'])
    initial = original_windows(original)
    if initial & jobs.keys():
        raise ValueError('repeated training window')
    extend(survey, plan, original, models, extra, out, spec, jobs, initial)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for field in ('survey', 'plan', 'original', 'models', 'extra', 'out'):
        parser.add_argument(field, type=Path)
    freeze(**vars(parser.parse_args()))