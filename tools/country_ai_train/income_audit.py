"""Compare locked tax heads on fresh worlds. Never tune or publish the models."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from audit import check_lineage, decode
from collect import atomic, digest
from income_response import export
from packet_vectors import trajectory_inputs
from paired_calibration import measure
from risk import explain
from tax_audit import attribution, matched
from tax_panel import INDEX
from train import dataset, infer, lineage
from validation_panel import NAMES, verify


def check_models(root, parent, weights, expected):
    path = weights/'comparison.json'
    if digest(path)!=expected:
        raise ValueError('changed comparison registration')
    folders = dict(parent=parent,constant=weights/'constant',conditioned=weights/'conditioned')
    if json.loads(path.read_bytes())!={key:digest(p/'report.json') for key,p in folders.items()}:
        raise ValueError('changed comparison report')
    for p in folders.values():
        check_lineage(root,p)
    return folders


def summarize(rows):
    # Only score matched tax triples. All other arms and unpaired worlds
    # are still included in the complete-packet metrics.
    if not rows:
        return dict(worlds=0,mae_q12=None,peak_q12=None,correct_directions=None,regret_q12=None)
    y,z = [np.asarray([row[k] for row in rows]) for k in ('actual','forecast')]
    if (len({row['seed'] for row in rows})!=len(rows) or y.shape!=(len(rows),3) or z.shape!=y.shape
            or not np.isfinite([y,z]).all() or y[:,1].any() or z[:,1].any()):
        raise ValueError('need one finite centered triple per world')
    errors = abs(y[:,::2]-z[:,::2])
    # Tie: first prefer RULES, then the earlier arm from the packet.
    picks = [min(range(3),key=lambda i:(-z[j,i],i!=1,row['indices'][i])) for j,row in enumerate(rows)]
    return dict(worlds=len(rows),mae_q12=float(errors.mean()),peak_q12=float(errors.max()),
                correct_directions=int((y[:,::2]*z[:,::2]>0).sum()),
                regret_q12=float((y.max(1)-y[np.arange(len(y)),picks]).mean()))


def opportunity(group, prediction, row):
    # Report both the lost upside and the loss vs RULES. These differ when
    # the original policy is itself suboptimal. Do not discard OOD packets.
    base = group.baseline
    best = int(np.argmax(row['actual']))
    pick = row['forced']
    contributions = attribution(group.y, prediction.astype(np.int64), (best,base,pick))
    deltas = {}
    for key,positive in contributions['cut'].items():
        negative = contributions['rise'][key]
        deltas[key] = {field:positive[field]-negative[field] for field in ('actual','forecast')}
    if not np.isclose(sum(v['actual'] for v in deltas.values()),row['forced_loss'],atol=1e-8,rtol=0):
        raise ValueError('score attribution mismatch')
    def describe(i):
        return dict(index=i,target=list(group.targets[i]),subsidy=int(group.x[i,120]),
                    tax_steps=group.x[i,122:125].tolist())
    return dict(seed=group.seed,day=group.day,supported=row['supported'],rules=describe(base),
                oracle=describe(best),forced=describe(pick),regret=row['forced_loss'],
                loss_vs_rules=max(0.,-row['forced_gain']),components=deltas)


def isolation(packets, original, variant):
    fixed = affected = changed = 0
    for x in packets:
        if x[0,INDEX]!=0:
            raise ValueError('hold has nonzero income change')
        diff = (infer(original,x)!=infer(variant,x)).any(1)
        moving = x[:,INDEX]!=0
        if (diff & ~moving).any():
            raise ValueError('unrelated action drift')
        fixed += int((~moving).sum())
        affected += int(moving.sum())
        changed += int(diff.sum())
    if not fixed or not affected:
        raise ValueError('incomplete isolation check')
    return dict(unchanged_zero_step=fixed,tax_steps=affected,changed_tax_steps=changed)


def audit(root,parent,run,panel_sha,comparison_sha,scan):
    weights,panel = run/'weights',run/'panel'
    folders = check_models(root,parent,weights,comparison_sha)
    manifest = verify(root,folders['conditioned'],panel,panel_sha)
    combined = panel/'combined'
    expected = {**manifest['original'],**manifest['added']}
    if (lineage(combined)!=expected or json.loads((combined/'validation_panel.json').read_bytes())!=manifest):
        raise ValueError('changed frozen validation')
    with TemporaryDirectory() as tmp:
        rebuilt = Path(tmp)/'weights'
        export(root,parent,rebuilt)
        if digest(rebuilt/'comparison.json') != comparison_sha:
            raise ValueError('training replay mismatch')
    initial = dataset(root)
    previous = {g.seed for g in initial['validation']}
    fresh = [g for g in dataset(combined)['validation'] if g.seed not in previous]
    if len(fresh)!=len(manifest['added']):
        raise ValueError('changed validation boundary')
    inputs,source = trajectory_inputs(scan)
    raw = np.vstack([g.x for g in initial['train']])
    result = dict(diagnostic_only=True,release_authorized=False,protocol=panel_sha,
                  comparison=comparison_sha,isolation_source=source,variants={})
    for variant,folder in folders.items():
        data = {}
        for name in NAMES:
            path = folder/(name+'.pkml')
            q,limits,margin = model = decode(path.read_bytes())
            if not np.array_equal(limits,[raw.min(0),raw.max(0)]):
                raise ValueError('wrong support')
            explain(initial['validation'],q,margin)
            rows = matched(fresh,q,combined)
            original = decode((parent/path.name).read_bytes())[0]
            full = measure(fresh,model)
            cases = [opportunity(g,infer(q,g.x),r) for g,r in zip(fresh,full['rows'],strict=True)]
            data[name] = dict(model=digest(path),summary=summarize(rows),triples=rows,
                              isolation=isolation(inputs,original,q),full=full,
                              opportunities=sorted(cases,key=lambda c:(-c['regret'],c['seed'])))
        result['variants'][variant] = data
    check_models(root,parent,weights,comparison_sha)
    if (verify(root,folders['conditioned'],panel,panel_sha)!=manifest or lineage(combined)!=expected
            or trajectory_inputs(scan)[1]!=source):
        raise ValueError('changed validation inputs')
    return result


if __name__=='__main__':
    cli = argparse.ArgumentParser()
    for field in ('root','parent','run','panel_sha','comparison_sha','scan'):
        cli.add_argument(field,type=str if field.endswith('_sha') else Path)
    args = cli.parse_args()
    atomic(args.run/'income_audit.json',audit(**vars(args)))