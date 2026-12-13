"""Measure policy-gain errors on a registered validation extension. Never write model bytes."""
import argparse
import json
from pathlib import Path
import numpy as np
from audit import check_lineage,decode
from collect import atomic,digest,split
from feature_spec import Q, NAMES as FEATURES
from risk import explain
from train import dataset,infer,lineage,metrics,utility
from validation_panel import NAMES,sensitivity,verify


def world_bound(values):
    # Finite-sample upper order statistic for 95%. Fewer than 19 worlds
    # cannot give a finite cutoff, even if all observed errors are zero.
    v=np.asarray(values,dtype=float)
    if v.ndim!=1 or not len(v) or not np.isfinite(v).all() or (v<0).any():
        raise ValueError('expected nonnegative finite world errors')
    rank=(95*(len(v)+1)+99)//100
    return int(np.ceil(np.sort(v)[rank-1])) if rank<=len(v) else None


def measure(groups,model):
    if (not groups or len({(g.seed,g.day) for g in groups})!=len(groups)
            or any(split(g.seed)!='validation' for g in groups)):
        raise ValueError('unique validation windows only')
    q,(low,high),margin=model
    worlds={}
    rows=[]
    for g in groups:
        if (len(g.x)<2 or g.y.shape!=(len(g.x),32) or not 0<=g.baseline<len(g.x)
                or np.isinf(g.y).any() or not (np.isnan(g.y)==np.isin(np.arange(32),[10,26])).all()):
            raise ValueError('incomplete compared outcomes')
        pred=infer(q,g.x)
        score=utility(np.where(np.isfinite(g.y),pred,np.nan))
        truth=utility(g.y)*Q
        score-=score[g.baseline]
        truth-=truth[g.baseline]
        errors=score-truth
        best=int(score.argmax())
        outside=np.flatnonzero(((g.x<low)|(g.x>high)).any(axis=0))
        unsupported=[FEATURES.get(i,f'reserved_{i}') for i in outside]
        supported=not unsupported
        pos=max(0.,float(errors.max()))
        worlds[g.seed]=max(pos,worlds.get(g.seed,0.))
        rows.append(dict(seed=g.seed,day=g.day,baseline=g.baseline,kinds=list(g.kinds),
                         unsupported=unsupported,supported=supported,rules_loss=float(truth.max()),
                         forced_gain=float(truth[best]),forecast=score.tolist(),actual=truth.tolist(),
                         worst_optimism=pos,worst_absolute=float(abs(errors).max()),
                         forced=best,forced_loss=float(truth.max()-truth[best]),
                         above_stored_margin=bool(supported and score[best]>margin)))
    results=metrics(groups,lambda x:infer(q,x)/Q)
    results.pop('groups')
    return dict(windows=len(rows),worlds=len(worlds),arms=sum(len(g.x) for g in groups),
                supported=sum(r['supported'] for r in rows),margin=margin,forced=results,
                rules_regret=float(np.mean([r['rules_loss'] for r in rows]))/Q,
                forced_wins=sum(r['forced_gain']>0 for r in rows),
                forced_losses=sum(r['forced_gain']<0 for r in rows),
                world_bound_q12=world_bound(list(worlds.values())),worst_optimism=max(worlds.values()),
                worst_absolute=max(r['worst_absolute'] for r in rows),rows=rows)


def audit(original,models,panel,expected):
    manifest=verify(original,models,panel,expected)
    root=panel/'combined'
    before=lineage(root)
    if (manifest!=json.loads((root/'validation_panel.json').read_text()) or
            before!={**manifest['original'],**manifest['added']}):
        raise ValueError('changed validation extension')
    parts=dataset(root)
    old=dataset(original)['validation']
    full=parts['validation']
    previous={g.seed for g in old}
    fresh=[g for g in full if g.seed not in previous]
    if len(fresh)!=len(manifest['added']):
        raise ValueError('changed validation world boundary')
    raw=np.concatenate([g.x for g in parts['train']])
    results={}
    for name in NAMES:
        path=models/(name+'.pkml')
        model=decode(path.read_bytes())
        q,bounds,margin=model
        if not np.array_equal(bounds,[raw.min(0),raw.max(0)]):
            raise ValueError('non-training bounds')
        explain(old,q,margin)
        # Old validation may have selected model weights. Keep its results
        # separate. Only untouched worlds are candidates for calibration.
        results[name]=dict(model=digest(path),old=measure(old,model),fresh=measure(fresh,model),
                           pooled_sensitivity=sensitivity(full,q))
    check_lineage(original,models)
    if verify(original,models,panel,expected)!=manifest or lineage(root)!=before:
        raise ValueError('changed calibration sources')
    return dict(diagnostic_only=True,release_authorized=False,protocol=expected,
                metric='common_observed_axes_v2_q12_vs_rules',models=results)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for k in ('original','models','panel'):
        cli.add_argument(k,type=Path)
    cli.add_argument('expected')
    args=cli.parse_args()
    atomic(args.panel/'paired_calibration.json',audit(**vars(args)))