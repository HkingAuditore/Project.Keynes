"""Extend an existing training set using only new RULES feature observations."""
import argparse
import json
from pathlib import Path

import numpy as np

from audit import check_lineage, decode
from collect import atomic, digest, planned_jobs, split
from completion_data import extend, verify_rows
from completion_plan import schedule
from sample_plan import coverage, limits
from packet_support import refine
from survey import packets
from train import dataset, lineage
from audit_survey import check_training_bounds
from compare_completion import check_extension


def choose(items, days, bounds, budget, *, exchange=False):
    items = sorted(items, key=lambda item: (item['seed'], item['day']))
    bounds=np.asarray(bounds)
    if (not items or type(budget) is not int or budget < 3 or bounds.shape!=(2,160)
            or not np.issubdtype(bounds.dtype,np.integer) or np.any(bounds[0]>bounds[1])
            or bounds.min() < -32768 or bounds.max() > 32767):
        raise ValueError('empty survey or insufficient budget')
    bounds=bounds.astype(np.int64)
    lo, hi = limits(items)
    cost = np.array([len(item['actions']) + 1 for item in items])
    possible = np.array([item['day'] + 90 <= days for item in items]) & (cost > 2)
    candidates = np.flatnonzero(possible)
    if not len(candidates):
        raise ValueError('no paired windows with complete observations')
    # Count each newly covered lower/upper constraint on eligible packets once.
    # Begin with the actual training support, not an empty feature box.
    sides = np.hstack([-lo, hi])
    start = np.concatenate([-bounds[0].astype(np.int64), bounds[1]])
    ranks = np.empty_like(sides)
    current = np.empty_like(start)
    for j, column in enumerate(sides.T):
        ordered = np.sort(column[candidates])
        ranks[:, j] = np.searchsorted(ordered, column, side='right')
        current[j] = np.searchsorted(ordered, start[j], side='right')
    selected = []
    left = budget
    while len(eligible := np.flatnonzero(possible & (cost <= left))):
        gain = np.maximum(ranks - current, 0).sum(axis=1)
        i = min(eligible, key=lambda j: (-gain[j] / cost[j], cost[j], j))
        if gain[i] == 0:
            break
        current = np.maximum(current, ranks[i])
        possible[i] = False
        selected.append(int(i))
        left -= int(cost[i])
    if not selected:
        raise ValueError('no affordable coverage gain')
    method={}
    if exchange:
        world=np.array([p['seed'] for p in items])[candidates]
        local=np.searchsorted(candidates,selected).tolist()
        improved,count=refine(sides[candidates],start,world,cost[candidates],local,budget)
        # Recheck using the original feature ranges, not the search objective.
        actual=0
        for seed in sorted(set(world)):
            others=[j for j in improved if world[j]!=seed]
            box=bounds
            if others:
                ids=candidates[others]
                box=(np.minimum(bounds[0],lo[ids].min(0)),np.maximum(bounds[1],hi[ids].max(0)))
            target=candidates[world==seed]
            actual+=coverage(lo[target],hi[target],box)['supported']
        if count!=actual or not improved:
            raise ValueError('invalid cross-world projection')
        method=dict(strategy='exchange1',cross_supported=count,cross_total=len(candidates))
        selected=candidates[improved].tolist()
        possible[candidates]=True
        possible[selected]=False
        left=budget-int(cost[selected].sum())
    projected = (np.minimum(bounds[0], lo[selected].min(0)),
                 np.maximum(bounds[1], hi[selected].max(0)))
    return dict(**method,process_budget=budget, planned_processes=budget-left,
                before=coverage(lo[possible], hi[possible], bounds),
                projected=coverage(lo[possible], hi[possible], projected),
                selected=[dict(seed=items[i]['seed'], day=items[i]['day'], arms=int(cost[i]-1))
                          for i in selected])


def verified_survey(survey, original, models):
    check_lineage(original, models)
    data = json.loads(survey.read_text(encoding='utf8'))
    seeds = data['seeds']
    if not seeds or seeds != sorted(set(seeds)) or any(split(s) != 'train' for s in seeds):
        raise ValueError('expected unique training seeds')
    verified = []
    for seed in seeds:
        log = survey.parent / str(seed) / 'survey.log'
        text = log.read_text(encoding='utf8', errors='replace')
        if 'SCRIPT ERROR:' in text or ', 0 failures' not in text:
            raise ValueError('invalid survey log')
        rows = [json.loads(line[10:]) for line in text.splitlines() if line.startswith('AI_SURVEY=')]
        verified.extend(packets(seed, data['days'], rows))
    if verified != data['packets']:
        raise ValueError('survey packet differs from raw log')
    train = dataset(original)['train']
    for group in original.glob('*/group.json'):
        build = json.loads(group.read_text(encoding='utf8'))['build']
        if (not build.startswith(data['build'] + ':') or
                ((':src1:' in build or 'revision' in data) and build != data.get('revision'))):
            raise ValueError('training survey build differs from original')
    if set(seeds) & {g.seed for g in train}:
        raise ValueError('expected previously unsampled worlds')
    x = np.concatenate([g.x for g in train])
    model = models / 'tiny.pkml'
    _, bounds, _ = decode(model.read_bytes())
    if not np.array_equal(bounds, np.stack([x.min(0), x.max(0)])):
        raise ValueError('support differs from training observations')
    return data, bounds


def plan(survey, original, models, budget, *, exchange=False):
    data, bounds = verified_survey(survey, original, models)
    return dict(build=data['build'], survey_sha256=digest(survey), reference_sha256=digest(models/'tiny.pkml'),
                release_authorized=False, **choose(data['packets'], data['days'], bounds, budget,exchange=exchange))


def rebuild(survey,original,models,spec):
    if 'strategy' not in spec:
        return plan(survey,original,models,spec['process_budget'])
    if spec['strategy']!='exchange1':
        raise ValueError('unknown coverage strategy')
    return plan(survey,original,models,spec['process_budget'],exchange=True)


def freeze(survey, original, models, path, extra, out):
    spec = json.loads(path.read_text(encoding='utf8'))
    if out.exists() or spec != rebuild(survey,original,models,spec):
        raise ValueError('destination exists or coverage plan changed')
    jobs = planned_jobs(path, survey, spec['build'])
    initial = {(g.seed, g.day) for g in dataset(original)['train']}
    extend(survey, path, original, models, extra, out, spec, jobs, initial)


def recheck_windows(survey, combined, jobs):
    logs = {}
    seen = set()
    for source in combined.glob('*/group.json'):
        group = json.loads(source.read_text(encoding='utf8'))
        seed, day = key = group['seed'], group['day']
        if key not in jobs:
            continue
        if seed not in logs:
            log = survey.parent / str(seed) / 'survey.log'
            lines = log.read_text(encoding='utf8', errors='replace').splitlines()
            logs[seed] = [json.loads(line[10:]) for line in lines if line.startswith('AI_SURVEY=')]
        verify_rows(group, jobs[key], [r for r in logs[seed] if r['day'] in (day, day+30, day+90)])
        seen.add(key)
    if seen != jobs.keys():
        raise ValueError('missing frozen intervention')


def audit(survey, original, models, path, combined, weights):
    spec = json.loads(path.read_text(encoding='utf8'))
    if rebuild(survey,original,models,spec) != spec:
        raise ValueError('coverage plan or source changed')
    manifest = json.loads((combined / 'extension.json').read_text(encoding='utf8'))
    if manifest['plan_sha256'] != digest(path):
        raise ValueError('different extension plan')
    check_lineage(combined, weights)
    parts = dataset(combined)
    check_extension(lineage(original), lineage(combined), manifest, dataset(original), parts)
    jobs = planned_jobs(path, survey, spec['build'])
    recheck_windows(survey, combined, jobs)
    added = set(jobs)
    for source in original.glob('*/group.json'):
        g = json.loads(source.read_text(encoding='utf8'))
        if split(g['seed']) == 'train':
            jobs[g['seed'], g['day']] = g
    ranges = {name: decode((weights / (name+'.pkml')).read_bytes())[1]
              for name in ('linear', 'tiny', 'small')}
    trained = check_training_bounds(jobs, parts['train'], ranges)
    previous = decode((models / 'tiny.pkml').read_bytes())[1]
    data = json.loads(survey.read_text(encoding='utf8'))
    rows = [item for item in data['packets'] if len(item['actions']) > 1
            and item['day'] + 90 <= data['days'] and (item['seed'], item['day']) not in added]
    def measure(items):
        if not items:
            return dict(before=dict(total=0, supported=0, outside={}),
                        after=dict(total=0, supported=0, outside={}))
        lo, hi = limits(items)
        return dict(before=coverage(lo, hi, previous), after=coverage(lo, hi, trained))
    results = measure(rows)
    if results['before'] != spec['before'] or results['after'] != spec['projected']:
        raise ValueError('actual and planned support differ')
    extra={}
    if spec.get('strategy')=='exchange1':
        # Rebuild each envelope from actual branch inputs, excluding all
        # groups of that seed. No survey-only range may enter the model.
        complete=[p for p in data['packets'] if len(p['actions'])>1 and p['day']+90<=data['days']]
        lo,hi=limits(complete)
        world=np.array([p['seed'] for p in complete])
        by_seed={}
        for seed in data['seeds']:
            x=np.concatenate([g.x for g in parts['train'] if g.seed!=seed])
            by_seed[seed]=coverage(lo[world==seed],hi[world==seed],(x.min(0),x.max(0)))
        if (sum(v['supported'] for v in by_seed.values())!=spec['cross_supported']
                or len(complete)!=spec['cross_total']):
            raise ValueError('cross-world support differs from registration')
        extra=dict(cross_world=by_seed,selection_used_probe_inputs=True)
    return dict(**extra,training_only=True, release_authorized=False, matched_groups=len(added),
                unselected=results, by_seed={s: measure([p for p in rows if p['seed'] == s])
                                            for s in data['seeds']})


def freeze_events(survey, original, models, path, combined, weights, events, extra, out):
    # The base plan describes only new worlds. Prove that the additional
    # historical groups are exactly those in the pre-extension model.
    audit(survey, original, models, path, combined, weights)
    spec = json.loads(events.read_text(encoding='utf8'))
    if out.exists() or schedule(survey, path, spec['process_budget']) != spec:
        raise ValueError('destination exists or research plan changed')
    initial = {(g.seed, g.day) for g in dataset(original)['train']}
    initial.update(planned_jobs(path, survey, spec['build']))
    jobs = planned_jobs(events, survey, spec['build'])
    extend(survey, events, combined, weights, extra, out, spec, jobs, initial)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('survey', 'original', 'models', 'path'):
        parser.add_argument(name, type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--budget', type=int)
    mode.add_argument('--freeze', nargs=2, type=Path, metavar=('EXTRA', 'OUT'))
    mode.add_argument('--audit', nargs=3, type=Path, metavar=('COMBINED', 'WEIGHTS', 'REPORT'))
    mode.add_argument('--freeze-events', nargs=5, type=Path,
                      metavar=('COMBINED', 'WEIGHTS', 'EVENT_PLAN', 'EVENT_GROUPS', 'OUT'))
    parser.add_argument('--exchange',action='store_true',help='optimize cross-world support when registering')
    args = parser.parse_args()
    if args.exchange and args.budget is None:
        parser.error('strategy is fixed by registration; use --exchange with --budget')
    if args.freeze_events:
        freeze_events(args.survey, args.original, args.models, args.path, *args.freeze_events)
    elif args.audit:
        combined, weights, report = args.audit
        atomic(report, audit(args.survey, args.original, args.models, args.path, combined, weights))
    elif args.freeze:
        freeze(args.survey, args.original, args.models, args.path, *args.freeze)
    else:
        if args.path.exists():
            parser.error('choose a new registration path')
        atomic(args.path, plan(args.survey, args.original, args.models, args.budget,exchange=args.exchange))