"""Explain errors for a locked PKML4 panel without tuning the stored risk threshold."""
import json
import sys
from pathlib import Path
import numpy as np
from collect import atomic,digest,split
from food_context import decode,infer
from late_data import load
from late_audit import read_lock
from rank_panel import verified
from risk import OUTPUTS,unseen_effects
from stable_train import verify
from train import Q,calibration_margin,lineage,utility


def attribution(g,pred,margin):
    if (split(g.seed)!='validation' or pred.shape!=g.y.shape or pred.dtype.kind!='i' or
            np.isinf(g.y).any() or not np.isfinite(g.y).all(0).any() or not 0<=margin<=65535):
        raise ValueError('invalid outcome comparison')
    truth = g.y*Q
    valid = np.isfinite(truth)
    errors = np.where(valid,abs(truth-pred),0)
    observed = utility(truth)
    forecast = utility(np.where(valid,pred,np.nan))
    cases = []
    for i,j in zip(*np.nonzero(errors>margin)):
        cases.append(dict(arm=int(i),index=int(j),horizon=30 if j<16 else 90,label=OUTPUTS[j%16],
                          true_q12=float(truth[i,j]),forecast_q12=int(pred[i,j]),error_q12=float(errors[i,j])))
    return dict(seed=g.seed,day=g.day,baseline=g.baseline,actual=observed.tolist(),forecast=forecast.tolist(),
                above_stored_margin=cases),errors/Q


def contrasts(groups):
    result = []
    for g in groups:
        ids = np.flatnonzero(g.x[:,120]!=g.x[0,120])
        if g.baseline or len(ids)!=1 or g.kinds[ids[0]]!=3 or not np.array_equal(g.x[0,121:],g.x[ids[0],121:]):
            continue
        i = int(ids[0])
        result.append(g._replace(x=g.x[[0,i]],y=g.y[[0,i]],kinds=(g.kinds[0],g.kinds[i]),targets=(g.targets[0],g.targets[i])))
    return result


def explain(root,late,direction,sha):
    spec = verify(root/'locked',sha)
    prior = read_lock(late/'locked',spec['parent'])
    groups,proof = load(late,direction/'models',prior['plan'])
    if (proof['groups']!=prior['original'] or spec['training']!=digest(late/'evidence.json')
            or proof['revision']!=spec['build']):
        raise ValueError('different source experiment')
    val,before = verified(root/'validation',spec)
    audit = json.loads((root/'audit.json').read_bytes())
    if audit['protocol']!=sha or audit['groups']!=before:
        raise ValueError('wrong audit')
    train,panel = contrasts(groups),contrasts(val)
    unseen = unseen_effects(train,panel)
    for r in unseen:
        original, = [g for g in val if (g.seed,g.day)==(r['seed'],r['day'])]
        if r['arm']!=1:
            raise ValueError('nonzero hold effect')
        r['arm'] = int(np.flatnonzero(original.x[:,120]!=original.x[0,120])[0])
    report = dict(release_authorized=False,diagnostic_only=True,protocol=sha,training_contrasts=len(train),
                  validation_contrasts=len(panel),unseen_food_effects=unseen,models={})
    for key in spec['export']:
        q,b,m = decode((root/'locked'/(key+'.pkml')).read_bytes())
        cases,residuals = zip(*(attribution(g,infer(q,g.x),m) for g in val))
        threshold = calibration_margin(np.vstack(residuals))
        if threshold!=audit['models'][key]['diagnostic_margin']:
            raise ValueError('different validation errors')
        report['models'][key] = dict(cases=cases,locked_margin=m,diagnostic_margin=threshold)
    if lineage(root/'validation')!=before or verify(root/'locked',sha)!=spec:
        raise ValueError('changed inputs')
    atomic(root/'risk.json',report)


if __name__=='__main__':
    root,late,direction,sha = sys.argv[1:]
    explain(Path(root),Path(late),Path(direction),sha)