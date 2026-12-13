"""Registered independent validation; all results diagnostic, no PKML edits."""
import argparse
from collections import Counter
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from audit import decode
from balanced_freeze import freeze
from collect import atomic, check_seeds, digest, split
from coverage_audit import pinned
from feature_spec import NAMES
from land_network import DISABLED
from late_train import measure, profiles, summary
from paired_calibration import world_bound
from rank_panel import verified
from train import lineage, vector_rows
from verify_land_network import inventory


def check_protocol(spec):
    dates = spec['fit_dates']
    worlds = {s for s,d in dates}
    check_seeds(spec['seeds'],spec['day'],worlds|{spec['stop']})
    if (len(spec['seeds'])<19 or spec['diagnostic_only'] is not True
            or spec['release_authorized'] is not False or spec['calibration'] is not None
            or set(spec['models'])!={'zero','linear','tiny','small','tiny_tight','small_tight'}
            or spec['stop'] in worlds or len(worlds)<2 or any(split(s)!='train' for s in worlds|{spec['stop']})
            or dates!=sorted(dates) or len(set(map(tuple,dates)))!=len(dates)):
        raise ValueError('invalid validation registration')


def calibration(rows):
    # Compare the actual personality-weighted integer score gap to observed
    # external utility. A utility-only forecast error does not bound that gap.
    if len(rows)<19 or len({r['seed'] for r in rows})!=len(rows):
        raise ValueError('one decision per independent world required')
    errors, supported = [], []
    for row in rows:
        a = np.asarray(row['actual'],dtype=float)
        p = np.asarray(row['scores'])
        b = row['baseline']
        if (a.ndim!=1 or not 2<=len(a)<=16 or p.shape!=a.shape or p.dtype.kind!='i'
                or not np.isfinite(a).all() or not 0<=b<len(a) or p.min()<-32768 or p.max()>32767):
            raise ValueError('invalid observed or predicted utility')
        residual = (p.astype(float)-p[b])-(a-a[b])
        errors.append(float(residual.max()))
        if not row['outside']: supported.append(errors[-1])
    return dict(gap_bound=world_bound(errors),supported=len(supported),
                supported_gap_bound=world_bound(supported) if supported else None,
                worst_gap_overestimates=errors)


def module_scores(cases):
    # These are full packages differing from RULES. Comparing to hold instead
    # may also change other due modules, and confound the module attribution.
    if not cases or len({c['full']['seed'] for c in cases})!=len(cases):
        raise ValueError('expected one observation per world')
    result = {}
    for kind,key in enumerate(('tax','food','research','land','joint'),2):
        gains,regrets = [],[]
        count = supported = changes = 0
        for case in cases:
            row,targets = case['full'],case['targets']
            b,a,p = row['baseline'],row['actual'],row['scores']
            if len(targets)!=len(a) or len(a)!=len(p) or not 0<=b<len(a) or targets[b][0] not in (0,1):
                raise ValueError('invalid baseline or module alternatives')
            options = [i for i,t in enumerate(targets) if t[0]==kind]
            if not options: continue
            count += len(options)
            supported += int(not row['outside'])
            pool = [b,*options]
            pick = min(pool,key=lambda i:(-p[i],*targets[i]))
            changes += int(pick!=b)
            gains.append(a[pick]-a[b])
            regrets.append(max(a[i] for i in pool)-a[pick])
        result[key] = dict(windows=len(gains),arms=count,supported=supported,changes=changes,
                           wins=sum(v>0 for v in gains),losses=sum(v<0 for v in gains),
                           mean_gain=float(np.mean(gains)) if gains else None,
                           mean_regret=float(np.mean(regrets)) if regrets else None)
    return result


def evaluate(root,extension,catalog,frozen,sha,capture,out):
    spec = json.loads(pinned(frozen/'protocol.json',sha))
    check_protocol(spec)
    snapshot = inventory(frozen)
    with TemporaryDirectory() as tmp:
        other = Path(tmp)/'frozen'
        if (freeze(root,extension,catalog,spec['parent'],spec['seeds'],spec['day'],other)!=sha
                or inventory(other)!=snapshot):
            raise ValueError('frozen models do not reproduce')
    return score_panel(frozen,sha,capture,out,spec,snapshot)


def score_panel(frozen,sha,capture,out,spec,snapshot,*,paired=None):
    groups,evidence = verified(capture,spec)
    groups.sort(key=lambda g:g.seed)
    if [(g.seed,g.day) for g in groups]!=[(s,spec['day']) for s in spec['seeds']]:
        raise ValueError('missing or substituted validation observation')
    profile = profiles(groups,capture,spec['table'])
    out.mkdir(exist_ok=False)
    report = dict(protocol=sha,validation_only=True,release_authorized=False,groups=evidence,
                  tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                         ('balanced_validation','rank_panel','feature_spec','audit')},models={})
    common = None
    for name,identity in spec['models'].items():
        model = decode(pinned(frozen/(name+'.pkml'),identity))
        q,bounds,margin = model
        if margin!=DISABLED or (common is not None and not np.array_equal(common,bounds)):
            raise ValueError('different input range or unauthorized risk threshold')
        common = bounds
        rows, cases, safety = [], [], []
        failures = Counter()
        for g in groups:
            row = measure(g,model,profile[g.seed,g.day])
            if row['chosen']!=g.baseline: raise ValueError('unexpected intervention')
            rows.append(row)
            failures.update(NAMES[i] for i in row['outside'])
            delta = (g.y[row['forced']]-g.y[g.baseline])[[0,1,16,17]]
            safety.append(delta)
            cases.append(dict(full=row,targets=[list(t) for t in g.targets],safety=delta.tolist()))
        safe = np.stack(safety)
        vec = out/(name+'.vectors')
        np.savetxt(vec,vector_rows(q,[g.x for g in groups]),fmt='%d')
        supported = [r for r in rows if not r['outside']]
        report['models'][name]=dict(cases=cases,full=summary(rows,True),
            supported_only=summary(supported,True) if supported else None,
            modules=module_scores(cases),score_error=calibration(rows),outside=dict(failures),vectors=digest(vec),
            lower_population=(safe[:,::2]<0).sum(0).tolist(),higher_hunger=(safe[:,1::2]>0).sum(0).tolist(),
            forced_wins=sum(r['forced_gain']>0 for r in rows),max_gap=max(r['gap'] for r in rows))
    if lineage(capture)!=evidence or inventory(frozen)!=snapshot:
        raise ValueError('changed weights or evidence')
    if paired is not None:
        report['pairs']=paired(report['models'])
        report['tools']['fiscal_validation']=digest(Path(__file__).with_name('fiscal_validation.py'))
    atomic(out/'report.json',report)
    return digest(out/'report.json')


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for name in ('root','extension','catalog','frozen','sha','capture','out'):
        cli.add_argument(name,type=str.lower if name=='sha' else Path)
    print(evaluate(**vars(cli.parse_args())))
