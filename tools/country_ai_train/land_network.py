"""Full-network outer world holdout on pinned, training-only policy captures."""
import argparse
import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
import economy_windows
import coverage_windows
from audit import decode
from decision_loss import stopping_regret
from collect import atomic, digest, split
from feature_spec import cross_world_coverage
from land_head import observations
from land_train import combine, land_case, publish, summarize_land
from late_train import measure, summary
from scoring import preferences
from train import (DIMS, HoldRelative, batch, encode, fit, hold_rows, masked_ridge,
                   quantize, rule_indices, vector_rows)

# This diagnostic has no independent calibration cohort. Even the maximum
# possible signed INT16 score difference cannot exceed this threshold.
DISABLED = 65535


def partition(groups, held):
    seeds = sorted({g.seed for g in groups})
    if (len(seeds) < 4 or held not in seeds or any(split(s) != 'train' for s in seeds)
            or len({(g.seed,g.day) for g in groups}) != len(groups)):
        raise ValueError('expected four or more distinct training worlds and unique windows')
    # Rotate once in seed order. No inspection of the candidate counts or labels.
    stop = seeds[(seeds.index(held)+1) % len(seeds)]
    rows = sorted(groups, key=lambda g: (g.seed,g.day))
    return ([g for g in rows if g.seed not in (held, stop)],
            [g for g in rows if g.seed == stop], [g for g in rows if g.seed == held])


OBJECTIVES = ('huber', 'regret', 'selection', 'combined')


def train_models(training, stopping, *, objective='huber', stop_profiles=None, domain='land'):
    if objective not in OBJECTIVES:
        raise ValueError('unknown training objective')
    selector = None
    if objective in ('selection','combined'):
        if stop_profiles is None or set(stop_profiles) != {(g.seed,g.day) for g in stopping}:
            raise ValueError('expected only stopping-world profiles')
        def selector(predicted):
            return stopping_regret(stopping, stop_profiles, predicted)
    if domain not in ('land','economy'):
        raise ValueError('unknown intervention domain')
    validate = observations if domain == 'land' else economy_windows.validate
    fit_seeds, stop_seeds = set(validate(training)), set(validate(stopping))
    if len(fit_seeds) < 2 or len(stop_seeds) != 1 or fit_seeds & stop_seeds:
        raise ValueError('early stopping world must be independent')
    train, val = batch(training), batch(stopping)
    ref, vref = rule_indices(training), rule_indices(stopping)
    raw = np.vstack([g.x for g in training])
    x, y, mask = train
    anchor = hold_rows(ref)
    ridge = masked_ridge(x-x[anchor], y, mask & mask[anchor])
    models = {}
    for name in ('zero', 'linear', *DIMS):
        if name in DIMS:
            layers = fit(DIMS[name], train, val, train_ref=ref, val_ref=vref, contrast=True, robust=True,
                         regret=objective in ('regret','combined'), selection_loss=selector)
        else:
            layers = [(ridge if name == 'linear' else np.zeros_like(ridge), np.zeros(32))]
        # Early stopping in train.fit evaluates this same integer PKML 2 path.
        q = HoldRelative(quantize(layers))
        models[name] = decode(encode(q, raw, DISABLED))
    return models


def evaluate(groups, profiles, stage=None, *, objective='huber', domain='land', extra=None):
    expected = {(g.seed,g.day) for g in groups}
    if set(profiles) != expected or not groups:
        raise ValueError('expected a profile for each decision')
    report = dict(domain=domain, training_only=True, release_authorized=False, calibration=None,
                  held_out_scope='whole_network', objective=objective, coverage=cross_world_coverage(groups),
                  folds=[], models={})
    for seed in sorted({g.seed for g in groups}):
        if extra is not None:
            if domain!='economy':
                raise ValueError('only mixed economic windows support supplemental fitting')
            training, stopping, held = coverage_windows.augment(groups,extra,seed)
        else:
            training, stopping, held = partition(groups, seed)
        subset = {(g.seed,g.day): profiles[g.seed,g.day] for g in stopping}
        models = train_models(training, stopping, objective=objective, stop_profiles=subset, domain=domain)
        fold = dict(held=seed, stop=stopping[0].seed, training=sorted({g.seed for g in training}), models={})
        if extra is not None:
            fold['fit_dates'] = [[g.seed,g.day] for g in training]
        for name, model in models.items():
            entry = report['models'].setdefault(name, dict(cases=[]))
            blob = encode(*model)
            info = dict(sha=hashlib.sha256(blob).hexdigest(), bytes=len(blob))
            if stage is not None and name != 'zero':
                folder = stage/str(seed)
                folder.mkdir(exist_ok=True)
                (folder/(name+'.pkml')).write_bytes(blob)
                dest = folder/(name+'.vectors')
                np.savetxt(dest, vector_rows(model[0], [g.x for g in held]), fmt='%d')
                info['vectors'] = digest(dest)
            fold['models'][name] = info
            for g in held:
                profile = profiles[g.seed,g.day]
                policy = measure(g, model, profile)
                i, b = policy['forced'], policy['baseline']
                safety = (g.y[i]-g.y[b])[[0,1,16,17]]
                case = dict(full=policy, targets=[list(a) for a in g.targets],
                            forced_safety_vs_rules=safety.tolist())
                if domain == 'land':
                    case['land'] = land_case(g, model, profile, policy)
                if policy['chosen'] != g.baseline or policy['reason'] == 'hybrid':
                    raise ValueError('uncalibrated fold must never intervene')
                entry['cases'].append(case)
        report['folds'].append(fold)
    for entry in report['models'].values():
        entry['full'] = summary([r['full'] for r in entry['cases']])
        if domain == 'land':
            entry['land'] = summarize_land([r['land'] for r in entry['cases']], expected)
    return report


def load_inputs(manifest, sha, roots, catalog, catalog_sha):
    raw = manifest.read_bytes()
    if hashlib.sha256(raw).hexdigest() != sha:
        raise ValueError('capture manifest changed')
    source = json.loads(raw)
    if (not roots or source.get('training_only') is not True or source.get('release_authorized') is not False
            or len(source['sources']) != len(roots)):
        raise ValueError('incomplete training manifest')
    table = read_catalog(catalog,catalog_sha,source['worlds'])
    sources = [(root,p['plan']) for root,p in zip(roots,source['sources'],strict=True)]
    groups, profiles, proof = combine(sources,table)
    if proof != source['sources'] or sorted({g.seed for g in groups}) != source['worlds']:
        raise ValueError('different branch evidence')
    return groups, profiles


def read_catalog(catalog,catalog_sha,worlds):
    log = catalog.read_bytes()
    if hashlib.sha256(log).hexdigest() != catalog_sha or b'SCRIPT ERROR:' in log:
        raise ValueError('invalid preference source')
    lines = [line for line in log.decode().splitlines() if line.startswith('AI_PREFERENCES=')]
    if [json.loads(line.split('=',1)[1])['seed'] for line in lines] != worlds or not lines:
        raise ValueError('missing or repeated native world preferences')
    table = preferences(lines[0])
    if any(preferences(line) != table for line in lines[1:]):
        raise ValueError('different catalogs across worlds')
    return table


def inputs(domain, manifest, sha, roots, catalog, catalog_sha):
    if domain == 'land':
        groups, profiles = load_inputs(manifest,sha,roots,catalog,catalog_sha)
        return groups, profiles, sha, None
    if domain=='coverage':
        if len(roots)!=2 or manifest.resolve()!=(roots[1]/'plan.json').resolve() or digest(manifest)!=sha:
            raise ValueError('pinned extension plan and both capture roots required')
        base = json.loads((roots[0]/'plan.json').read_bytes())
        table = read_catalog(catalog,catalog_sha,[r['seed'] for r in base['selected']])
        return coverage_windows.load(roots[0],roots[1],sha,table)
    if domain != 'economy' or len(roots)!=1 or manifest.resolve()!=(roots[0]/'plan.json').resolve():
        raise ValueError('need one pinned economy plan and capture root')
    if digest(manifest)!=sha:
        raise ValueError('changed plan')
    seeds = [r['seed'] for r in json.loads(manifest.read_bytes())['selected']]
    table = read_catalog(catalog,catalog_sha,seeds)
    return (*economy_windows.load(roots[0],sha,table), None)


def run(out, *, objective='huber', domain='land', **kwargs):
    if out.exists():
        raise ValueError('new experiment path required')
    groups, profiles, evidence, extra = inputs(domain, **kwargs)
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp)
        report = evaluate(groups, profiles, stage, objective=objective,
                          domain='economy' if domain=='coverage' else domain,extra=extra)
        if domain=='coverage':
            report['domain'] = domain
            report['anchor_only_coverage'] = report.pop('coverage')
            spec = json.loads(kwargs['manifest'].read_bytes())
            outside = sorted(r['full']['seed'] for r in report['models']['zero']['cases'] if r['full']['outside'])
            if outside!=spec['remaining_worlds'] or len(groups)-len(outside)!=spec['supported_after']:
                raise ValueError('actual labeled model bounds differ from precommitted coverage')
            report['coverage'] = {k:spec[k] for k in ('supported_before','supported_after','remaining_worlds',
                                  'missing_sides_before','missing_sides_after')}
        report.update(evidence=evidence, source_sha=kwargs['sha'], catalog_sha=kwargs['catalog_sha'],
                      tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                             ('land_network','train','land_train','land_resolution','late_train','scoring','decision_loss','economy_windows','coverage_windows')})
        if inputs(domain, **kwargs)[2]!=evidence:
            raise ValueError('capture changed during fit')
        out.mkdir(exist_ok=False)
        for fold in report['folds']:
            key = str(fold['held'])
            export = {k:v for k,v in fold['models'].items() if k != 'zero'}
            publish(stage/key, out/key, dict(training_only=True, release_authorized=False,
                    source_sha=kwargs['sha'], held=fold['held'], training=fold['training'],
                    stop=fold['stop'], models=export))
        atomic(out/'report.json', report)
    return digest(out/'report.json')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--domain',choices=('land','economy','coverage'),default='land')
    parser.add_argument('--objective',choices=OBJECTIVES,default='huber')
    parser.add_argument('manifest',type=Path)
    parser.add_argument('sha',type=str.lower)
    parser.add_argument('catalog',type=Path)
    parser.add_argument('catalog_sha',type=str.lower)
    parser.add_argument('out',type=Path)
    parser.add_argument('roots',nargs='+',type=Path)
    print(run(**vars(parser.parse_args())))
