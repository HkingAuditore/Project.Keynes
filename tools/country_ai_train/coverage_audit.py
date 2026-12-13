"""Replay paired economic panels against the exact fitting ranges in their PKML files."""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from audit import decode
from collect import atomic, digest
from land_network import DISABLED, OBJECTIVES, inputs, partition
from late_train import measure, summary
from objective_matrix import compare


def pinned(path, sha):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest()!=sha:
        raise ValueError('unexpected file: '+str(path))
    return raw


def panel(folder, sha, domain):
    index = json.loads(pinned(folder/'comparison.json',sha))
    if index['domain']!=domain or set(index['reports'])!=set(OBJECTIVES):
        raise ValueError('wrong comparison arm')
    reports = {k:json.loads(pinned(folder/k/'report.json',v)) for k,v in index['reports'].items()}
    if compare(reports)!={k:v for k,v in index.items() if k not in ('reports','tool')}:
        raise ValueError('stale objective comparison')
    return reports


def envelope(fitting, held):
    rows = np.vstack([g.x for g in fitting])
    bounds = np.stack((rows.min(0),rows.max(0)))
    sides = np.stack((held.x.min(0)<bounds[0],held.x.max(0)>bounds[1]))
    return bounds, int(sides.sum())


def replay(blob, bounds, held, profile, case):
    model = decode(blob)
    if model[2]!=DISABLED or not np.array_equal(bounds,model[1]):
        raise ValueError('range not from fitting data or intervention enabled')
    row = measure(held,model,profile)
    safety = (held.y[row['forced']]-held.y[held.baseline])[[0,1,16,17]].tolist()
    if case!=dict(full=row,targets=[list(a) for a in held.targets],forced_safety_vs_rules=safety):
        raise ValueError('unreproducible decision or outcome')
    return row


def paired(before, after):
    same, rows = [], []
    for a,b in zip(before,after,strict=True):
        if (any(a[k]!=b[k] for k in ('seed','day','baseline','actual','arms'))
                or not set(b['outside'])<=set(a['outside'])):
            raise ValueError('different evaluation windows or lost coverage')
        if not b['outside']:
            same.append((a,b))
        fields = ('forced','gap','outside','forced_gain','forced_regret','optimism')
        rows.append(dict(seed=a['seed'],day=a['day'],baseline=a['baseline'],
                         before={k:a[k] for k in fields},after={k:b[k] for k in fields}))
    return dict(cases=rows, all_windows=[summary(before),summary(after)],
                supported_after=[summary(list(side)) for side in zip(*same)] if same else None)


def audit(original, old_sha, expanded, new_sha, root, extension, catalog):
    left = panel(original,old_sha,'economy')
    right = panel(expanded,new_sha,'coverage')
    old, new = left['huber'],right['huber']
    plan = extension/'plan.json'
    spec = json.loads(pinned(plan,new['source_sha']))
    groups, profiles, evidence, extra = inputs('coverage',plan,new['source_sha'],[root,extension],catalog,new['catalog_sha'])
    if (old['source_sha']!=spec['anchor_sha'] or old['catalog_sha']!=new['catalog_sha']
            or old['evidence']!=evidence['original'] or new['evidence']!=evidence
            or any(old['tools'][k]!=new['tools'][k] for k in ('train','late_train','scoring','decision_loss'))):
        raise ValueError('unpaired training data, controls or labels')
    result = {}
    groups = sorted(groups,key=lambda g:g.seed)
    for key in OBJECTIVES:
        result[key] = {}
        for name in ('linear','tiny','small'):
            sides = []
            for folder, report, additions, suffix in ((original,left[key],[],'before'),(expanded,right[key],extra,'after')):
                rows, missing = [], 0
                for g,fold,case in zip(groups,report['folds'],report['models'][name]['cases'],strict=True):
                    train, _, _ = partition(groups,g.seed)
                    fit = train+[a for a in additions if a.seed in {t.seed for t in train}]
                    bounds, count = envelope(fit,g)
                    missing += count
                    sha = fold['models'][name]['sha']
                    blob = pinned(folder/key/str(g.seed)/(name+'.pkml'),sha)
                    rows.append(replay(blob,bounds,g,profiles[g.seed,g.day],case))
                if (missing!=spec['missing_sides_'+suffix] or
                        sum(not r['outside'] for r in rows)!=spec['supported_'+suffix]):
                    raise ValueError('planned and observed coverage differ')
                sides.append(rows)
            result[key][name] = paired(*sides)
    return dict(training_only=True,release_authorized=False,calibration=None,original=old_sha,
                expanded=new_sha,plan=new['source_sha'],tool=digest(Path(__file__)),results=result)


if __name__=='__main__':
    parser = argparse.ArgumentParser()
    for key in ('original','old_sha','expanded','new_sha','root','extension','catalog','out'):
        parser.add_argument(key,type=str.lower if key.endswith('_sha') else Path)
    args = vars(parser.parse_args())
    out = args.pop('out')
    if out.exists():
        parser.error('new output file required')
    atomic(out,audit(**args))
    print(digest(out))
