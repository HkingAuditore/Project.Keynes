"""Offline exploratory PKML4 extension. No calibration changes or release authority."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np

from collect import atomic, digest, split
from feature_spec import NAMES
from food_context import decode, infer, pack, vectors
from land_head import OUTPUTS, check, fit_folds, install, observations
from land_rank import load, rank
from land_resolution import diagnose
from late_train import profiles, measure
from stable_train import verify
from train import Q, vector_rows


def combine(sources, table):
    groups, weights, proofs = [], {}, []
    for root, sha in sources:
        rows, proof = load(root, sha)
        if proofs and proof['revision'] != proofs[0]['revision']:
            raise ValueError('cannot pool different capture revisions')
        if any((g.seed, g.day) in weights for g in rows):
            raise ValueError('duplicate capture across plans')
        groups.extend(rows)
        weights.update(profiles(rows, root/'branches', table))
        proofs.append(proof)
    observations(groups)
    return sorted(groups, key=lambda g: (g.seed, g.day)), weights, proofs


def land_case(g, model, profile, policy):
    order = rank(g, policy['scores'])
    ids = [r['arm'] for r in order['targets']]
    actual = g.y[np.ix_(ids, OUTPUTS)] * Q
    predictions = infer(model[0], g.x)
    resolution = diagnose(g.x, predictions, profile, order)
    pred = predictions[np.ix_(ids, OUTPUTS)]
    return dict(seed=g.seed, day=g.day, order=order,
        distinct_scores=len({t['score'] for t in order['targets']}),
        full_accuracy=policy['pair_accuracy'], full_regret=policy['forced_regret'],
        full_forced=policy['forced'], actual_gain=policy['realized_if_selected'],
        predictions=pred.tolist(), observed=actual.tolist(), resolution=resolution,
        mae_q12=abs(actual-pred).mean(0).tolist(), chosen=policy['chosen'],
        baseline=g.baseline, fallback=policy['reason'], outside=policy['outside'])


def assess(groups, parent, model, weights):
    cases = []
    for g in groups:
        changed = check(parent, model[0], g.x)
        profile = weights[g.seed, g.day]
        policy = measure(g, model, profile)
        cases.append(dict(**land_case(g, model, profile, policy), changed=changed))
    return cases


def summarize_land(rows, expected):
    """One vote per training world. A target ranking is not a gated policy change."""
    keys = {(r['seed'], r['day']) for r in rows}
    if not rows or len(keys) != len(rows) or keys != expected:
        raise ValueError('missing or duplicate land evaluation window')
    worlds = {}
    blockers = Counter()
    tie_counts = Counter()
    for r in rows:
        order = r['order']
        audit = r['resolution']
        counts = [audit[k] for k in ('correct', 'incorrect', 'exact_correct', 'exact_incorrect', 'exact_tied')]
        ties = sum(audit['ties'].values())
        if (any(type(v) is not int or v < 0 for v in [*counts, *audit['ties'].values()])
                or audit['pairs'] != order['pairs'] or sum(counts[:2])+ties != audit['pairs']
                or sum(counts[2:]) != audit['pairs']
                or (audit['pairs'] and (counts[0]+ties/2)/audit['pairs'] != order['accuracy'])):
            raise ValueError('inconsistent scoring resolution')
        tie_counts.update(audit['ties'])
        changed = r['chosen'] != r['baseline']
        outside = r['outside']
        if (outside != sorted(set(outside)) or any(i not in NAMES for i in outside)
                or bool(outside) != (r['fallback'] == 'unsupported')):
            raise ValueError('invalid support diagnostics')
        blockers.update(NAMES[i] for i in outside)
        if (split(r['seed']) != 'train' or r['fallback'] not in ('unsupported', 'margin', 'hybrid')
                or changed != (r['fallback'] == 'hybrid') or (not changed and r['actual_gain'] != 0)
                or not np.isfinite([r['actual_gain'], order['regret_q12']]).all()
                or order['regret_q12'] < 0 or order['pairs'] < 0
                or (order['accuracy'] is None) != (order['pairs'] == 0)
                or (order['pairs'] and not 0 <= order['accuracy'] <= 1)):
            raise ValueError('inconsistent land evaluation')
        worlds.setdefault(r['seed'], []).append(r)

    def balanced(metric):
        means = []
        for cases in worlds.values():
            values = [v for row in cases if (v := metric(row)) is not None]
            if values:
                means.append(float(np.mean(values)))
        return float(np.mean(means)) if means else None

    return dict(worlds=len(worlds), windows=len(rows),
                ranked_worlds=sum(any(r['order']['pairs'] for r in group) for group in worlds.values()),
                target_pairs=sum(r['order']['pairs'] for r in rows),
                all_scores_tied=sum(r['distinct_scores'] == 1 for r in rows),
                target_accuracy=balanced(lambda r: r['order']['accuracy']),
                tied_pairs_by_stage=dict(sorted(tie_counts.items())),
                exact_diagnostic_accuracy=balanced(lambda r:
                    (r['resolution']['exact_correct'] + r['resolution']['exact_tied']/2) / r['order']['pairs']
                    if r['order']['pairs'] else None),
                target_regret_q12=balanced(lambda r: r['order']['regret_q12']),
                outside_windows_by_feature=dict(sorted(blockers.items())),
                unsupported=sum(r['fallback'] == 'unsupported' for r in rows),
                gated_changes=sum(r['chosen'] != r['baseline'] for r in rows),
                gated_gain_q12=balanced(lambda r: r['actual_gain']))


def publish(stage, out, report):
    # Windows can deny directory rename while any child is open to an indexer.
    # Reserve a fresh directory exclusively. Publish the manifest last, only
    # after verifying the durable destination; partial exports have no identity.
    out.mkdir(exist_ok=False)
    for name, entry in report['models'].items():
        for ext, key in (('pkml', 'sha'), ('vectors', 'vectors')):
            dst = out / (name+'.'+ext)
            with dst.open('xb') as target:
                target.write((stage/dst.name).read_bytes())
            if digest(dst) != entry[key]:
                raise ValueError('exported land evidence changed')
    atomic(out/'report.json', report)


def experiment(models, report_sha, prior, sources, out, *, pairwise=False, require_spread=False, joint=False):
    manifest = models/'report.json'
    raw = manifest.read_bytes()
    if out.exists() or hashlib.sha256(raw).hexdigest() != report_sha:
        raise ValueError('new output path and pinned model family required')
    family = json.loads(raw)
    spec = verify(prior, family['parent'])
    groups, weights, proofs = combine(sources, spec['table'])
    worlds = sorted({g.seed for g in groups})
    if family.get('release_authorized') is not False or family.get('training_only') is not True:
        raise ValueError('expected frozen experimental parent')
    options = dict(pairwise=pairwise, require_spread=require_spread, joint=joint)
    (basis, readout), folds = fit_folds(groups, **options)
    report = dict(**options, training_only=True, release_authorized=False, calibration_changed=False,
        linear='unchanged_parent', held_out_scope='land_readout_only',
        parent=report_sha, sources=proofs, worlds=worlds, outputs=OUTPUTS, basis=basis,
        fold_readouts={str(s): dict(basis=b, readout=w.tolist()) for s, (b, w) in folds.items()},
        readout=readout.tolist(), models={}, tools={name: digest(Path(__file__).with_name(name+'.py'))
            for name in ('land_train', 'land_head', 'land_rank', 'land_effects', 'food_context', 'late_train',
                         'land_resolution', 'scoring', 'train')})
    packets = [g.x for g in groups]
    # Preserve whole packets, including no-target or reinforcement rows when present.
    for root, _ in sources:
        survey = json.loads((root/'survey.json').read_bytes())['packets']
        packets.extend(np.asarray([r[4:] for r in p['actions']], dtype=np.int64)
                       for i, p in enumerate(survey) if i % 10 == 0 or any(r[2]>=0 for r in p['actions']))
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp)/'models'
        stage.mkdir()
        for name in ('linear', 'tiny', 'small'):
            source = models/(name+'.pkml')
            blob = source.read_bytes()
            if hashlib.sha256(blob).hexdigest() != family['models'][name]['sha']:
                raise ValueError('parent weights changed')
            base = decode(blob)
            q, bounds, margin = base
            learned = name != 'linear'
            def export(params):
                return pack(install(q, *params), bounds, margin) if learned else blob
            data = export((basis, readout))
            net = decode(data)
            if len(data) != len(blob) or net[2] != margin or not np.array_equal(bounds, net[1]):
                raise ValueError('changed support, error tolerance or model size')
            file = stage/source.name
            file.write_bytes(data)
            changed = sum(check(q, net[0], x) for x in packets)
            vec = stage/(name+'.vectors')
            np.savetxt(vec, (vectors if learned else vector_rows)(net[0], packets), fmt='%d')
            cross = []
            for seed, params in folds.items():
                selected = [g for g in groups if g.seed == seed]
                cross.extend(assess(selected, q, decode(export(params)), weights))
            expected = {(g.seed, g.day) for g in groups}
            cases = dict(controls=assess(groups, q, base, weights), in_sample=assess(groups, q, net, weights),
                         held_out_land_worlds=cross)
            summary = {k: summarize_land(v, expected) if k != 'held_out_land_worlds' or folds else None
                       for k, v in cases.items()}
            report['models'][name] = dict(sha=digest(file), vectors=digest(vec), bytes=len(data),
                margin=margin, changed=changed, arms=sum(map(len, packets)),
                world_balanced=summary, **cases)
        if (combine(sources, spec['table'])[2] != proofs or digest(manifest) != report_sha
                or verify(prior, family['parent']) != spec
                or any(digest(models/(k+'.pkml')) != v['sha'] for k, v in family['models'].items())):
            raise ValueError('capture or parent changed during training')
        publish(stage, out, report)
    return digest(out/'report.json')


if __name__ == '__main__':
    cli = argparse.ArgumentParser()
    cli.add_argument('models', type=Path)
    cli.add_argument('report_sha', type=str.lower)
    cli.add_argument('prior', type=Path)
    cli.add_argument('out', type=Path)
    cli.add_argument('--source', nargs=2, action='append', required=True)
    cli.add_argument('--pairwise', action='store_true')
    cli.add_argument('--joint', action='store_true')
    cli.add_argument('--require-spread', action='store_true')
    args = cli.parse_args()
    print(experiment(args.models, args.report_sha, args.prior,
                     [(Path(path), sha.lower()) for path, sha in args.source], args.out, pairwise=args.pairwise,
                     require_spread=args.require_spread, joint=args.joint))