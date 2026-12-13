"""Pre-register extra validation worlds, without changing fitting or test examples."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np

from audit import check_lineage, decode
from collect import atomic, digest, split, check_seeds
from feature_spec import Q
from risk import explain
from train import calibration_margin, dataset, infer, lineage, paired_groups


NAMES = ('linear', 'tiny', 'small')


def check_windows(groups, seeds, day):
    if sorted((g.seed,g.day) for g in groups) != [(s,day) for s in seeds]:
        raise ValueError('missing, duplicate or unexpected validation windows')


def design(original, models, seeds, day):
    check_lineage(original, models)
    parts = dataset(original)
    check_seeds(seeds, day, {g.seed for part in parts.values() for g in part})
    build, = {json.loads(p.read_text())['build'] for p in original.glob('*/group.json')}
    if ':src1:' not in build:
        raise ValueError('live source fingerprint required')
    tools = {name: digest(Path(__file__).with_name(name+'.py')) for name in (
        'collect','content_identity','train','validation_panel','risk','scoring','audit','feature_spec','research_views','channels')}
    return dict(build=build, seeds=seeds, day=day, original=lineage(original), tools=tools,
                report_sha256=digest(models/'report.json'), release_authorized=False)


def verify(original, models, root, expected):
    plan = root/'protocol.json'
    if digest(plan) != expected:
        raise ValueError('validation registration changed')
    spec = json.loads(plan.read_text())
    if spec != design(original, models, spec['seeds'], spec['day']):
        raise ValueError('original model or split changed')
    extra = root/'branches'
    folders = {f"{s}-{spec['day']}" for s in spec['seeds']}
    if (folders != {p.name for p in extra.iterdir() if p.is_dir()}
            or any(not (extra/f/'.ai-experiment').is_file() for f in folders)):
        raise ValueError('incomplete or non-live validation panel')
    added = lineage(extra)
    parts = paired_groups(extra)
    check_windows(parts['validation'], spec['seeds'], spec['day'])
    if parts['test'] or parts['train'] or added.keys() != folders or folders & spec['original'].keys():
        raise ValueError('unexpected or overlapping groups')
    for folder in folders:
        row = json.loads((extra/folder/'group.json').read_text())
        if row['build'] != spec['build'] or folder != f"{row['seed']}-{row['day']}":
            raise ValueError('validation revision or identity mismatch')
    return dict(original=spec['original'], added=added, protocol_sha256=expected, release_authorized=False)


def freeze(original, models, root, expected):
    out = root/'combined'
    if out.exists():
        raise ValueError('validation panel already frozen')
    manifest = verify(original, models, root, expected)
    with TemporaryDirectory(dir=root) as tmp:
        dest = Path(tmp)/'panel'
        for src in (original, root/'branches'):
            for p in sorted(src.glob('*/group.json')):
                target = dest/p.parent.name/'group.json'
                target.parent.mkdir(parents=True, exist_ok=False)
                target.write_bytes(p.read_bytes())
        dataset(dest)
        if (lineage(dest) != {**manifest['original'], **manifest['added']}
                or verify(original, models, root, expected) != manifest):
            raise ValueError('group set changed during validation freeze')
        atomic(dest/'validation_panel.json', manifest)
        dest.rename(out)


def sensitivity(groups, q):
    # Recompute diagnostics only. Never pick a lower margin by dropping a world.
    seeds = sorted({g.seed for g in groups})
    if (len(seeds) < 2 or any(split(s) != 'validation' for s in seeds)
            or len({(g.seed,g.day) for g in groups}) != len(groups)):
        raise ValueError('need multiple independent validation worlds')
    errors = []
    for g in groups:
        valid = np.isfinite(g.y)
        if not valid.any(axis=1).all():
            raise ValueError('missing all observations for a validation arm')
        errors.append(np.where(valid, abs(infer(q,g.x)/Q - g.y), 0))
    def margin(omit):
        return calibration_margin(np.concatenate([err for g,err in zip(groups,errors) if g.seed != omit]))
    omitted = {str(s):margin(s) for s in seeds}
    counts = {}
    for s in seeds:
        maxima = np.concatenate([err.max(1) for g,err in zip(groups,errors) if g.seed == s])
        counts[str(s)] = dict(arms=len(maxima),
                              above_half_margin=int((maxima*2*Q > omitted[str(s)]).sum()))
    return dict(worlds=len(seeds), all_q12=margin(None), omit_q12=omitted, omitted_arms=counts)


def report(original, models, root, expected, new_models):
    combined = root/'combined'
    manifest = verify(original, models, root, expected)
    if (manifest != json.loads((combined/'validation_panel.json').read_text())
            or lineage(combined) != {**manifest['original'], **manifest['added']}):
        raise ValueError('validation panel no longer matches original captures')
    check_lineage(combined, new_models)
    parts = dataset(combined)
    train = np.concatenate([g.x for g in parts['train']])
    bounds = np.stack([train.min(0), train.max(0)])
    old_val = dataset(original)['validation']
    panel = parts['validation']
    result = dict(validation_only=True, release_authorized=False, protocol_sha256=expected,
                  seeds=sorted({g.seed for g in panel}), arms=sum(len(g.x) for g in panel), models={})
    for name in NAMES:
        pair = {}
        for label, weights, calibration in [('before',models,old_val),('after',new_models,panel)]:
            path = weights/(name+'.pkml')
            q, limits, stored = decode(path.read_bytes())
            if not np.array_equal(limits,bounds):
                raise ValueError('validation changed training support')
            explain(calibration, q, stored)
            diagnostic = sensitivity(panel,q)
            cases = explain(panel,q,diagnostic['all_q12'])['cases']
            pair[label] = dict(sha256=digest(path), stored_q12=stored, cases=cases, **diagnostic)
        result['models'][name] = pair
    check_lineage(original, models)
    check_lineage(combined, new_models)
    if verify(original,models,root,expected) != manifest:
        raise ValueError('validation captures changed during audit')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('original','models','root'):
        parser.add_argument(name, type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--register', type=int, nargs='+')
    mode.add_argument('--freeze')
    mode.add_argument('--audit')
    parser.add_argument('--day', type=int, default=184)
    args = parser.parse_args()
    inputs = args.original, args.models, args.root
    if args.register:
        spec = design(args.original,args.models,args.register,args.day)
        args.root.mkdir(parents=True,exist_ok=False)
        atomic(args.root/'protocol.json',spec)
        print(digest(args.root/'protocol.json'))
    elif args.freeze:
        freeze(*inputs,args.freeze.lower())
    else:
        atomic(args.root/'sensitivity.json',report(*inputs,args.audit.lower(),args.root/'models'))