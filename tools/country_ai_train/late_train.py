"""Fit only complete interventions; register immutable models prior to new validation worlds."""
import json
import sys
from collections import Counter
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from collect import atomic,check_seeds,digest,split
from content_identity import source_bound
from food_context import decode,infer,pack
from late_data import envelope,load
from late_head import fit,VARIANTS
from packet_audit import audit_packets
from paired_calibration import world_bound
from scoring import policy_score,weights
from train import DIMS,Q,utility


def catalog(direction,revision):
    native = direction/'native'
    source = json.loads((native/'paired.json').read_bytes())
    actual = audit_packets(direction/'scan/survey.json',direction/'models/cautious',native)
    if not source_bound(revision,source) or actual!=json.loads((native/'packet_audit.json').read_bytes()):
        raise ValueError('catalog replay mismatch')
    trial, = source['trials']
    return trial['preferences']


def measure(g,model,profile):
    q,bounds,margin = model
    pred = infer(q,g.x)
    y = g.y*Q
    if np.isinf(y).any() or not np.isfinite(y[:,[0,1,16,17]]).all() or len(g.targets)!=len(pred):
        raise ValueError('incomplete safety or action observations')
    # Integer policy first, observed utility on the common mask second. They
    # differ by personality and truncation; both comparisons are reported.
    scores = np.array([policy_score(row,profile) for row in pred])
    forced = min(range(len(scores)),key=lambda i:(-scores[i],*g.targets[i]))
    observed = utility(y)
    forecast = utility(np.where(np.isfinite(y),pred,np.nan))
    baseline = g.baseline
    gap = int(scores[forced]-scores[baseline])
    outside = np.flatnonzero(((g.x<bounds[0])|(g.x>bounds[1])).any(0)).tolist()
    reason = 'unsupported' if outside else 'margin' if gap<=margin else 'hybrid'
    pick = forced if reason=='hybrid' else baseline
    i,j = np.triu_indices(len(g.x),1)
    ordered = np.sign(observed[i]-observed[j])
    valid = ordered!=0
    acc = (ordered*np.sign(scores[i]-scores[j])+1)/2
    # One-sided overestimate of predicted utility gain over the rule package.
    residual = (forecast-forecast[baseline])-(observed-observed[baseline])
    return dict(seed=g.seed,day=g.day,arms=len(pred),baseline=baseline,chosen=pick,forced=forced,
                best=int(observed.argmax()),scores=scores.tolist(),actual=observed.tolist(),
                forecast=forecast.tolist(),margin=margin,reason=reason,outside=outside,gap=gap,
                forced_regret=float(observed.max()-observed[forced]),rules_regret=float(observed.max()-observed[baseline]),
                forced_gain=float(observed[forced]-observed[baseline]),realized_if_selected=float(observed[pick]-observed[baseline]),
                optimism=float(residual.max()),mae=float(np.nanmean(abs(pred-y))),
                worst_error=float(np.nanmax(abs(pred-y))),pair_accuracy=float(acc[valid].mean()) if valid.any() else None)


def summary(rows,validation=False):
    if (not rows or len({(r['seed'],r['day']) for r in rows})!=len(rows)
            or any(split(r['seed'])!=('validation' if validation else 'train') for r in rows)):
        raise ValueError('unexpected evaluation split')
    seeds = sorted({r['seed'] for r in rows})
    worst = [max(r['optimism'] for r in rows if r['seed']==s) for s in seeds]
    metrics = {}
    for k in ('forced_regret','rules_regret','forced_gain','realized_if_selected','mae','pair_accuracy'):
        by_world = [[r[k] for r in rows if r['seed']==s and r[k] is not None] for s in seeds]
        means = [np.mean(v) for v in by_world if v]
        metrics[k] = float(np.mean(means)) if means else None
    return dict(worlds=len(seeds),windows=len(rows),arms=sum(r['arms'] for r in rows),
                supported=sum(not r['outside'] for r in rows),reasons=dict(Counter(r['reason'] for r in rows)),
                worst_optimism=max(worst),validation_bound=world_bound(worst) if validation else None,
                forced_downside=sum(r['forced_gain']<0 for r in rows),**metrics)


def profiles(groups,folder,table):
    result = {}
    for g in groups:
        r = json.loads((folder/f'{g.seed}-{g.day}/group.json').read_bytes())['reference']
        result[g.seed,g.day] = weights(table,r['personality'],r['agenda'])
    return result


def train(root,direction,sha,out,seeds,day):
    if out.exists():
        raise ValueError('new model directory required')
    groups,evidence = load(root,direction/'models',sha)
    if json.loads((root/'evidence.json').read_bytes())!=evidence:
        raise ValueError('different late samples')
    worlds = sorted({g.seed for g in groups})
    check_seeds(seeds,day,set(worlds))
    table = catalog(direction,evidence['revision'])
    profile = profiles(groups,root/'branches',table)
    report = dict(build=evidence['revision'],seeds=seeds,day=day,original=evidence['groups'],
                  export=['linear_parent','tiny_economic','small_economic'],
                  plan=sha,evidence=digest(root/'evidence.json'),release_authorized=False,models={},table=table,
                  tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                         ('late_data','late_head','late_train','food_context','train','audit','scoring','paired_calibration')})
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp)/'models'
        stage.mkdir()
        for name in ('linear',*DIMS):
            src = direction/f'models/cautious/{name}.pkml'
            parent = decode(src.read_bytes())
            q,b,m = parent
            if digest(src)!=json.loads((direction/'models/report.json').read_bytes())['models']['cautious'][name]['sha']:
                raise ValueError('incorrect parent model')
            for v in (('parent',) if name=='linear' else ('parent',*VARIANTS)):
                cases = []
                for seed in worlds:
                    train_groups = [g for g in groups if g.seed!=seed]
                    if v=='parent':
                        model = parent
                    else:
                        network,_ = fit(q,train_groups,v)
                        model = decode(pack(network,envelope(b,groups,seed),m))
                    cases.extend(measure(g,model,profile[g.seed,g.day]) for g in groups if g.seed==seed)
                key = name+'_'+v
                path = stage/(key+'.pkml')
                head = None
                if v=='parent':
                    path.write_bytes(src.read_bytes())
                else:
                    network,coeff = fit(q,groups,v)
                    path.write_bytes(pack(network,envelope(b,groups),m))
                    head = coeff.tolist()
                if path.stat().st_size!=src.stat().st_size or decode(path.read_bytes())[2]!=m:
                    raise ValueError('changed architecture or risk threshold')
                report['models'][key] = dict(sha=digest(path),bytes=path.stat().st_size,margin=m,head=head,
                                             folds=cases,summary=summary(cases))
        if load(root,direction/'models',sha)[1]!=evidence or digest(root/'evidence.json')!=report['evidence']:
            raise ValueError('evidence changed during training')
        atomic(stage/'protocol.json',report)
        stage.rename(out)
    print(digest(out/'protocol.json'))


if __name__=='__main__':
    root,direction,sha,out,day,*seeds = sys.argv[1:]
    train(Path(root),Path(direction),sha,Path(out),list(map(int,seeds)),int(day))