"""Pre-register and verify fresh test worlds without refitting or changing PKML lineage."""
import argparse
import json
from pathlib import Path
import numpy as np

from audit import check_lineage, decode, rows, verify
from benchmark import check_origins, check_run, compare_cost, read_trial
from collect import atomic, digest, split, target_slot
from feature_spec import Q
from content_identity import source_bound
from scoring import preferences, weights
from train import HoldRelative, dataset, infer, lineage, metrics, paired_groups, utility


MODELS = ('linear', 'tiny', 'small')


def check_design(seeds, day, days, seen):
    if (not seeds or seeds != sorted(set(seeds)) or set(seeds) & seen
            or any(type(s) is not int or s < 1 or split(s) != 'test' for s in seeds)
            or type(day) is not int or type(days) is not int or days < 365 or day + 90 > days):
        raise ValueError('expected fresh ordered test worlds and complete observation windows')
    target_slot(day)


def check_pairs(seeds, day, probes):
    if sorted((g.seed, g.day) for g in probes) != [(s, day) for s in seeds]:
        raise ValueError('missing, duplicate or unplanned test snapshot')


def compare_history(rules, records, first):
    if not rules or len(records) != len(rules):
        raise ValueError('missing country observations')
    for old, new in zip(rules, records):
        if (old['day'] != new['day'] or old['slot'] != new['slot']
                or ((first is None or int(old['day']) < first) and old != new)):
            raise ValueError('unpaired decision or divergence before first intervention')


def evaluation_sources():
    # Bind the estimator and the verification path, not just an editable
    # version label. Reproduce old experiments from their original checkout.
    names = ('annual.py', 'blind.py', 'audit.py', 'benchmark.py', 'scoring.py', 'train.py',
             'content_identity.py', 'trajectory_guard.py', 'collect.py', 'feature_spec.py', 'channels.py')
    return {name:digest(Path(__file__).with_name(name)) for name in names}


def design(groups, models, seeds, day, days):
    check_lineage(groups, models)
    parts = dataset(groups)
    check_design(seeds, day, days, {g.seed for part in parts.values() for g in part})
    builds = {json.loads(p.read_text())['build'] for p in groups.glob('*/group.json')}
    build, = builds
    return dict(build=build, seeds=seeds, day=day, days=days, report_sha256=digest(models/'report.json'),
                model_sha256={k:digest(models/(k+'.pkml')) for k in MODELS}, release_authorized=False)


def check_protocol(groups, models, root, expected):
    path = root/'protocol.json'
    if digest(path) != expected:
        raise ValueError('pre-registration hash changed')
    spec = json.loads(path.read_text())
    current = design(groups, models, spec['seeds'], spec['day'], spec['days'])
    if 'evaluation_sha256' in spec:
        current['evaluation_sha256'] = evaluation_sources()
    if spec != current:
        raise ValueError('pre-registered model or build changed')
    return spec


def probes_for(branches, spec):
    folders = {p.name for p in branches.iterdir() if p.is_dir()}
    if folders != {f"{s}-{spec['day']}" for s in spec['seeds']}:
        raise ValueError('unexpected capture set')
    for folder in folders:
        path = branches/folder
        if not (path/'.ai-experiment').is_file() or not (path/'group.json').is_file():
            raise ValueError('incomplete live capture or no choice')
        g = json.loads((path/'group.json').read_text())
        if folder != f"{g['seed']}-{g['day']}" or g['build'] != spec['build']:
            raise ValueError('capture build or path mismatch')
    parts = paired_groups(branches)
    check_pairs(spec['seeds'], spec['day'], parts['test'])
    return parts['test']


def paired_interval(differences):
    # Paired bootstrap by whole world, never by arm or by day. This interval
    # concerns a single decision window, not annual development or safety.
    values = np.asarray(differences, dtype=float)
    if values.ndim != 1 or not len(values) or not np.isfinite(values).all():
        raise ValueError('expected finite paired world differences')
    interval = None
    if len(values) >= 30:
        rng = np.random.default_rng(721)
        means = np.concatenate([rng.choice(values, size=(100,len(values))).mean(1) for _ in range(100)])
        interval = np.quantile(means, [.025, .975]).tolist()
    return dict(worlds=len(values), mean=float(values.mean()), ci95=interval,
                improved=int((values > 0).sum()), worse=int((values < 0).sum()),
                unchanged=int((values == 0).sum()))


def forced(probes, models):
    result = dict(rules_regret=float(np.mean([utility(g.y).max()-utility(g.y)[g.baseline] for g in probes])),
                  zero=metrics(probes, lambda x: np.zeros((len(x),32))))
    for name in MODELS:
        q, (lo, hi), margin = decode((models/(name+'.pkml')).read_bytes())
        stats = metrics(probes, lambda x: infer(q, x)/Q)
        stats['outside'] = {str(g.seed): np.flatnonzero(((g.x < lo) | (g.x > hi)).any(0)).tolist()
                            for g in probes}
        stats['margin'] = margin
        stats['paired_gain_vs_rules'] = paired_interval([
            r['observed'][r['selected']] - r['observed'][r['baseline']] for r in stats['groups']])
        result[name] = stats
    return result


def paired(folder, spec, probes, branches, models):
    report = json.loads((folder/'paired.json').read_text())
    source_bound(spec['build'], report)
    seeds, days = spec['seeds'], spec['days']
    if (report['days'] != days or [r['seed'] for r in report['trials']] != seeds
            or {p.name for p in folder.iterdir() if p.is_dir()} != set(map(str, seeds))):
        raise ValueError('incomplete or different annual test panel')
    results = []
    for trial in report['trials']:
        seed = trial['seed']
        g, = [g for g in probes if g.seed == seed]
        root = folder/str(seed)
        table = trial['preferences']
        evidence = dict(seed=seed)
        for name in ('rules', 'shadow', *MODELS):
            path = root/name
            log = (path/'stdout.log').read_text(encoding='utf8', errors='replace')
            check_run(log, name, days, seed)
            if preferences(log) != table:
                raise ValueError('personality mismatch')
            if name == 'rules':
                baseline, rules = read_trial(path, days, 'RULES', table)
                if baseline != trial[name] or check_origins(branches, seed, rules) != [g.day]:
                    raise ValueError('changed RULES evidence')
                expected = [(1,i) for i in (1,2,3)] + [(d,target_slot(d)) for d in range(2,days+6)
                                                        if d%5 in (2,3,4)]
                if [(int(r['day']),int(r['slot'])) for r in rules] != expected:
                    raise ValueError('incomplete RULES timeline')
                evidence[name] = baseline
                continue
            key = 'tiny' if name == 'shadow' else name
            if trial[name]['model'] != spec['model_sha256'][key]:
                raise ValueError('different model in annual run')
            model = decode((models/(key+'.pkml')).read_bytes())
            mode = 'SHADOW' if name == 'shadow' else 'HYBRID'
            summary, records = read_trial(path, days, mode, table, model[2], relative=isinstance(model[0],HoldRelative))
            summary.update(compare_cost(baseline, summary))
            history = rows(path)
            changes = [int(r['day']) for r in history if r['trace'].split(';')[0].endswith(' hybrid')]
            first = min(changes, default=None)
            compare_history(rules, records, first)
            counts = summary['traces']
            evaluated = sum(counts.get(k, 0) for k in ('unsupported','margin','shadow','hybrid'))
            summary.update(evaluated=evaluated, supported=evaluated-counts.get('unsupported', 0),
                           switched=len(changes), same_as_rules=records==rules)
            if not evaluated or any(trial[name].get(k) != v for k,v in summary.items()):
                raise ValueError('changed annual metrics')
            if first is not None and first < g.day:
                summary['decision'] = dict(reason='prior_change')
            else:
                row, = [r for r in history if int(r['day']) == g.day]
                profile = weights(table, row['personality'], row['agenda'])
                summary['decision'] = verify(g, row, profile, mode, model)
            evidence[name] = summary
        results.append(evidence)
    return results


def annual_summary(trials):
    result = {}
    for name in ('shadow', *MODELS):
        runs = [t[name] for t in trials]
        exact = [r['decision'] for r in runs if r['decision']['reason'] != 'prior_change']
        complete = len(exact) == len(runs)
        result[name] = dict(worlds=len(runs), matched_windows=len(exact),
                            verified_outputs=sum(d['verified_outputs'] for d in exact),
                            evaluated=sum(r['evaluated'] for r in runs),
                            supported=sum(r['supported'] for r in runs),
                            switched=sum(r['switched'] for r in runs),
                            timing_failures=[t['seed'] for t in trials if not t[name]['within_timing_budget']],
                            paired_window_gain=(paired_interval([d['gain_vs_rules'] for d in exact])
                                                if complete else None))
    return result


def evaluate(groups, models, root, expected, annual=False):
    spec = check_protocol(groups, models, root, expected)
    branches = root/'branches'
    hashes = lineage(branches)
    probes = probes_for(branches, spec)
    result = dict(protocol_sha256=expected, release_authorized=False, input_sha256=hashes,
                  source_bound=':src1:' in spec['build'],
                  groups=len(probes), arms=sum(len(g.x) for g in probes), forced=forced(probes, models))
    if annual:
        result['annual'] = paired(root/'paired', spec, probes, branches, models)
        result['summary'] = annual_summary(result['annual'])
    if hashes != lineage(branches) or spec != check_protocol(groups, models, root, expected):
        raise ValueError('evidence changed during evaluation')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('groups', 'models', 'root'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--day', type=int, default=184)
    parser.add_argument('--days', type=int, default=365)
    parser.add_argument('--annual', action='store_true')
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--register', nargs='+', type=int)
    mode.add_argument('--verify')
    args = parser.parse_args()
    if args.register:
        if args.annual:
            parser.error('annual is for verification only')
        spec = design(args.groups, args.models, args.register, args.day, args.days)
        if ':src1:' not in spec['build']:
            parser.error('new registrations require live source fingerprints')
        spec['evaluation_sha256'] = evaluation_sources()
        args.root.mkdir(parents=True, exist_ok=False)
        atomic(args.root/'protocol.json', spec)
        print(digest(args.root/'protocol.json'))
    else:
        data = evaluate(args.groups, args.models, args.root, args.verify.lower(), args.annual)
        atomic(args.root/('annual.json' if args.annual else 'blind.json'), data)