"""World-held-out, offline-only fiscal residuals. Never publish uncalibrated weights."""
import json
from pathlib import Path
import sys
import numpy as np
from audit import decode
from collect import atomic,digest,split
from factor_audit import audit,effects
from packet_vectors import trajectory_inputs
from train import AccumulatorRelative,DIMS,Q,encode,infer,paired_groups,lineage,utility


def install(parent,head):
    if (not isinstance(parent,AccumulatorRelative) or (160,*(len(w) for w,b,s in parent)) not in DIMS.values()
            or [s for w,b,s in parent]!=[3]+[5]*(len(parent)-2)+[11]
            or head.shape!=(32,) or head.dtype.kind!='i' or head.min() < -127 or head.max()>127):
        raise ValueError('incompatible fiscal model')
    model = AccumulatorRelative((w.copy(),b.copy(),s) for w,b,s in parent)
    for j,(w,b,s) in enumerate(model[:-1]):
        free = np.flatnonzero((w==0).all(1) & (b==0) & (model[j+1][0]==0).all(0))
        if len(free)<(4 if j==0 else 1):
            raise ValueError('no disconnected fiscal path')
        if j==0:
            # Positive cut, cut net of recent relief, and retained subsidy.
            # Their rectified difference vanishes for a zero cut or zero relief.
            # Recent relief alone can persist after automatic withdrawal.
            # Subtract any cut not covered by observed hunger as well.
            prev = free[:4]
            w[prev[3],[124,4]] = -120
            w[prev[:2],124] = -120
            w[prev[1],21] = -16
            w[prev[2],120] = -16
        else:
            w[free[0],prev] = [120,-120,-120,-120] if j==1 else 32
            prev = free[0]
    model[-1][0][:,prev] = head
    return model


def contrast(values):
    return values[3]-values[1]-values[2]+values[0]


def fit(parent,rows):
    seeds = {g.seed for g,_ in rows}
    if len(seeds)<2 or len(seeds)!=len(rows) or any(split(s)!='train' for s in seeds):
        raise ValueError('independent training worlds required')
    # Each output is independent. Test every coefficient through the exact
    # quantized network, including clipping and final hold-relative rounding.
    grid = np.arange(-127,128,dtype=np.int64)
    loss = np.zeros((len(grid),32))
    for i,k in enumerate(grid):
        q = install(parent,np.full(32,k,dtype=np.int64))
        for g,ids in rows:
            y = g.y[ids]*Q
            if np.isinf(y).any():
                raise ValueError('infinite label')
            valid = np.isfinite(y).all(0)
            err = np.abs(contrast(infer(q,g.x)[ids])-contrast(y))[valid]
            loss[i,valid] += np.where(err<=8,err**2/2,8*(err-4))
    return grid[np.argmin(loss+grid[:,None]**2/128,axis=0)]


def full_packet(y,pred):
    if y.shape!=pred.shape or not np.isfinite(pred).all():
        raise ValueError('incomplete predictions')
    actual = utility(y)*Q
    scores = utility(np.where(np.isfinite(y),pred,np.nan))
    pick = int(scores.argmax())
    return dict(best=int(actual.argmax()),pick=pick,forced_regret=float(actual.max()-actual[pick]))


def evaluate(root,models,sha,original):
    source = audit(root,models,sha,original)
    spec = json.loads((root/'factor.json').read_bytes())
    groups = paired_groups(root/'factorbranches')['train']
    ids = {w['seed']:[w['indices'][k] for k in source['order']] for w in spec['selected']}
    inputs,_ = trajectory_inputs(root/'newscan/survey.json')
    packets = json.loads((root/'newscan/survey.json').read_bytes())['packets']
    kinds = np.array([a[0] for p in packets for a in p['actions']])
    x = np.vstack(inputs)
    ref = np.repeat(np.cumsum([0]+list(map(len,inputs[:-1]))),list(map(len,inputs)))
    report = dict(training_only=True,release_authorized=False,protocol=sha,parent=source['parent'],groups=source['groups'],models={})
    for name in DIMS:
        blob = (models/(name+'.pkml')).read_bytes()
        parent,bounds,margin = decode(blob)
        trials = []
        for g in groups:
            train = [(t,ids[t.seed]) for t in groups if t.seed!=g.seed]
            head = fit(parent,train)
            model = install(parent,head)
            model = decode(encode(model,bounds,margin))[0]
            indices = ids[g.seed]
            pred = infer(model,g.x)
            base = infer(parent,g.x)
            others = np.arange(len(pred))!=indices[3]
            if not np.array_equal(pred[others],base[others]):
                raise ValueError('changed standalone policy')
            mask = np.isfinite(g.y[indices]).all(0)
            y = effects(Q*g.y[indices],mask)
            def score(a):
                r = effects(a[indices],mask)
                return dict(full=full_packet(g.y,a),error=abs(r['interaction']-y['interaction']),
                            forced_regret=max(y['scores'])-y['scores'][r['best']])
            trials.append(dict(seed=g.seed,head=head.tolist(),parent=score(base),fitted=score(pred)))
        # Check potential side effects of this feature gate beyond matched windows.
        probe = install(parent,np.full(32,127,dtype=np.int64))
        changed = (infer(probe,x,ref)!=infer(parent,x,ref)).any(1)
        if np.any(changed & (kinds!=6)):
            raise ValueError('fiscal probe reached standalone candidate')
        report['models'][name] = dict(folds=trials,probe_changed_by_kind=np.bincount(kinds[changed],minlength=7).tolist())
    if (digest(models/'report.json')!=source['parent'] or lineage(root/'factorbranches')!=source['groups'] or digest(root/'factor.json')!=sha
            or any(digest(models/(k+'.pkml'))!=v for k,v in spec['models'].items())
            or trajectory_inputs(root/'newscan/survey.json')[1]['survey_sha256']!=spec['survey_sha256']):
        raise ValueError('changed inputs during training')
    return report


if __name__=='__main__':
    root,models,sha,original = sys.argv[1:]
    atomic(Path(root)/'factor_fit.json',evaluate(Path(root),Path(models),sha,Path(original)))