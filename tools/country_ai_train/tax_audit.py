"""Replay the tax extension and compare frozen models on a reused validation panel."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np

from audit import check_lineage, decode
from collect import atomic, digest
from paired_calibration import measure
from risk import explain
from tax_panel import INDEX, freeze, triple
from train import Q, dataset, infer, lineage, paired_groups, utility
from validation_panel import NAMES, verify


def attribution(y, prediction, ids):
    # Reuse the actual common-mask scoring function on unit impulses. Keep
    # missing components missing in every impulse, including production.
    observed = np.isfinite(y).all(axis=0)
    if np.isinf(y).any() or not np.isfinite(prediction).all():
        raise ValueError('invalid tax outcome')
    weights = utility(np.where(observed,np.eye(32),np.nan))
    cut, base, rise = ids
    axes = ('population','hunger','satisfaction','essentials','cash','net_cash',
            'tax','subsidy','income','expense','production','research','tech',
            'milestones','territory','missions')
    result = {}
    for arm, label in [(cut,'cut'),(rise,'rise')]:
        actual = (y[arm]-y[base])*Q
        forecast = prediction[arm]-prediction[base]
        result[label] = {f'{30 if i<16 else 90}d_{axes[i%16]}':
                         dict(actual=float(actual[i]*weights[i]),forecast=float(forecast[i]*weights[i]))
                         for i in np.flatnonzero(weights)}
    return result


def matched(groups, q, root):
    rows = []
    for g in groups:
        # Target IDs are needed for a clean comparison; never infer them
        # from semantic features, since different IDs can share features.
        if len(g.targets) != len(g.x):
            raise ValueError('missing tax targets')
        packet = json.loads((root/f'{g.seed}-{g.day}'/'group.json').read_bytes())
        actions = packet['actions']
        if (packet['baseline'] != g.baseline or tuple(tuple(a[:3]) for a in actions) != g.targets
                or not np.array_equal([a[4:] for a in actions],g.x)):
            raise ValueError('different intervention packet')
        ids = triple(packet)
        if ids is None:
            continue
        truth = utility(g.y)*Q
        prediction = infer(q,g.x).astype(np.int64)
        pred = utility(np.where(np.isfinite(g.y),prediction,np.nan))
        rows.append(dict(seed=g.seed,day=g.day,indices=ids,attribution=attribution(g.y,prediction,ids),
                         actual=(truth[ids]-truth[g.baseline]).tolist(),
                         forecast=(pred[ids]-pred[g.baseline]).tolist()))
    return rows


def coverage(scan, selected, bounds):
    low, high = bounds
    other = [p for p in scan['packets'] if p['seed'] not in selected]
    covered = cuts = safe = 0
    for p in other:
        x = np.asarray(p['actions'])[:,4:]
        inside = bool(((x >= low) & (x <= high)).all())
        covered += inside
        if (x[:,INDEX] < 0).any():
            cuts += 1
            safe += inside
    return dict(packets=len(other),supported=covered,cut_packets=cuts,supported_cuts=safe)


def audit(original, parent, panel, panel_sha, run, tax_sha):
    scan, plan = run/'scan/survey.json', run/'plan.json'
    combined, models = run/'combined', run/'delta_fusion'
    with TemporaryDirectory() as d:
        rebuilt = Path(d)/'rebuilt'
        freeze(scan,original,parent,plan,run/'branches',rebuilt,tax_sha)
        if (lineage(rebuilt) != lineage(combined) or
                digest(rebuilt/'extension.json') != digest(combined/'extension.json')):
            raise ValueError('changed tax extension')
    manifest = verify(original,parent,panel,panel_sha)
    validation = paired_groups(panel/'branches')['validation']
    selected = {r['seed'] for r in json.loads(plan.read_bytes())['selected']}
    corpus = json.loads(scan.read_bytes())
    results = {}
    for label, source, weights in [('before',original,parent),('after',combined,models)]:
        identity = digest(weights/'report.json')
        check_lineage(source,weights)
        parts = dataset(source)
        train = parts['train']
        added = [g for g in train if g.seed in selected]
        x = np.vstack([g.x for g in train])
        result = dict(report=identity,train_windows=len(train),income_values=np.unique(x[:,INDEX]).tolist())
        for name in NAMES:
            path = weights/(name+'.pkml')
            q,bounds,margin = model = decode(path.read_bytes())
            if not np.array_equal(bounds,[x.min(0),x.max(0)]):
                raise ValueError('bounds not derived from training inputs')
            explain(parts['validation'],q,margin)
            contrasts = matched(added,q,source)
            if len(contrasts) != len(added):
                raise ValueError('tax intervention lost matched baseline')
            result[name] = dict(model=digest(path),survey=coverage(corpus,selected,bounds),
                                training_triples=contrasts,validation_triples=matched(validation,q,panel/'branches'),
                                reused_validation=measure(validation,model))
        check_lineage(source,weights)
        if digest(weights/'report.json') != identity:
            raise ValueError('changed report')
        results[label] = result
    if (verify(original,parent,panel,panel_sha) != manifest or digest(plan) != tax_sha
            or digest(scan) != json.loads(plan.read_bytes())['survey_sha256']):
        raise ValueError('changed audit inputs')
    return dict(diagnostic_only=True,release_authorized=False,validation_reused=True,
                validation_sha256=panel_sha,tax_sha256=tax_sha,**results)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for k in ('original','parent','panel','panel_sha','run','tax_sha'):
        parser.add_argument(k,type=str if k.endswith('_sha') else Path)
    args = parser.parse_args()
    atomic(args.run/'tax_audit.json',audit(**vars(args)))