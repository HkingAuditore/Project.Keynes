"""Offline, packet-wide rank selection for two independent PKML3 residual paths."""
import json
import sys
from pathlib import Path
import numpy as np
from audit import decode
from collect import atomic,check_seeds,digest,split
from factor_audit import audit
from factor_fit import fit,install
from train import AccumulatorRelative,DIMS,Q,encode,infer,lineage,paired_groups,utility


def prune(q):
    # Discard incoming edges ONLY where all outgoing edges are exactly zero.
    # Reverse order means each removed unit is provably unreachable from outputs.
    result = AccumulatorRelative((w.copy(),b.copy(),s) for w,b,s in q)
    for i in reversed(range(len(result)-1)):
        dead = (result[i+1][0]==0).all(axis=0)
        w,b,_ = result[i]
        w[dead] = 0
        b[dead] = 0
    return result


def add_food(q,head):
    if (not isinstance(q,AccumulatorRelative) or (160,*(len(w) for w,b,s in q)) not in DIMS.values()
            or [s for w,b,s in q]!=[3]+[5]*(len(q)-2)+[11]
            or head.shape!=(32,) or head.dtype.kind!='i' or head.min() < -127 or head.max()>127):
        raise ValueError('invalid fiscal head')
    result = AccumulatorRelative((w.copy(),b.copy(),s) for w,b,s in q)
    for j,(w,b,s) in enumerate(result[:-1]):
        ids = np.flatnonzero((w==0).all(1) & (b==0) & (result[j+1][0]==0).all(0))
        if len(ids)<(4 if j==0 else 1):
            raise ValueError('no free fiscal units')
        if not j:
            # Trapezoid in Q12 hunger. Zero outside (82,245), for zero
            # subsidy receipts and for retained standard relief (-1228).
            prev = ids[:4]
            w[prev,[4,4,21,120]] = [-120,120,-120,-120]
            b[prev] = np.array([123,-204,41,0])*120
        else:
            w[ids[0],prev] = -120 if j==1 else 32
            if j==1:
                b[ids[0]] = 41*15*120
            prev = ids[0]
    result[-1][0][:,prev] = head
    return result


def loss(g,pred):
    if pred.shape!=g.y.shape or not np.isfinite(pred).all() or np.isinf(g.y).any():
        raise ValueError('invalid rank data')
    a,b = np.triu_indices(len(g.x),1)
    y = g.y*Q
    err = np.abs((pred[a]-pred[b])-(y[a]-y[b]))
    valid = np.isfinite(err)
    huber = np.where(err<=8,err**2/2,8*(err-4))
    mean = np.nansum(huber,0)/np.maximum(1,valid.sum(0))
    truth = utility(y)
    estimate = utility(np.where(np.isfinite(y),pred,np.nan))
    gap = truth[a]-truth[b]
    direction = np.sign(gap)*np.sign(estimate[a]-estimate[b])
    return mean,dict(regret=float(truth.max()-truth[estimate.argmax()]),
                     rank_loss=float(np.mean(abs(gap)*(1-direction)/2)),
                     pick=int(estimate.argmax()),best=int(truth.argmax()),
                     mae=float(np.mean(abs(pred-y)[np.isfinite(y)])))


def train(parent,rows):
    if len(rows)<2 or len({g.seed for g,_ in rows})!=len(rows) or any(split(g.seed)!='train' for g,_ in rows):
        raise ValueError('independent training packets required')
    joint = fit(parent,rows)
    base = install(prune(parent),joint)
    grid = np.arange(-127,128,dtype=np.int64)
    values = []
    for k in grid:
        model = add_food(base,np.full(32,k,dtype=np.int64))
        values.append(np.mean([loss(g,infer(model,g.x))[0] for g,_ in rows],0)+k*k/128)
    head = grid[np.argmin(values,axis=0)]
    # Pick shrinkage by all-arm regret and gap-weighted pair ranking, not
    # performance on the four fiscal alternatives in isolation.
    def objective(scale):
        q = add_food(base,np.rint(head*scale/8).astype(np.int64))
        cases = [loss(g,infer(q,g.x))[1] for g,_ in rows]
        return np.mean([r['regret']+r['rank_loss'] for r in cases]),scale
    _,scale = min(objective(s) for s in range(9))
    best = np.rint(head*scale/8).astype(np.int64)
    return base,add_food(base,best),dict(joint=joint.tolist(),food=best.tolist(),scale=scale)


def build(root,models,sha,original,out,seeds,day):
    if out.exists():
        raise ValueError('new registration required')
    proof = audit(root,models,sha,original)
    spec = json.loads((root/'factor.json').read_bytes())
    groups = paired_groups(root/'factorbranches')['train']
    check_seeds(seeds,day,{int(k.split('-')[0]) for k in lineage(original)}|{g.seed for g in groups})
    index = {w['seed']:[w['indices'][k] for k in proof['order']] for w in spec['selected']}
    rows = [(g,index[g.seed]) for g in groups]
    report = dict(build=spec['revision'],seeds=seeds,day=day,protocol=sha,groups=proof['groups'],
                  parent=proof['parent'],release_authorized=False,models={},
                  tools={n:digest(Path(__file__).with_name(n+'.py')) for n in
                         ('fiscal_rank','factor_fit','factor_audit','factorial','train','collect','audit','feature_spec')})
    out.mkdir()
    for name in ('linear',*DIMS):
        blob = (models/(name+'.pkml')).read_bytes()
        parent,bounds,margin = decode(blob)
        versions = dict(parent=parent)
        meta = {}
        if name in DIMS:
            versions['joint'],versions['rank'],meta = train(parent,rows)
        for variant,q in versions.items():
            path = out/f'{name}_{variant}.pkml'
            # Preserve parent support. These experimental files are not
            # recalibrated releases and must never enable formal decisions.
            raw = encode(q,bounds,margin)
            if len(raw)!=len(blob) or (variant=='parent' and raw!=blob):
                raise ValueError('changed architecture or parent')
            path.write_bytes(raw)
            report['models'][path.stem] = dict(sha=digest(path),bytes=len(raw),margin=margin)
        if meta:
            report['models'][name+'_rank']['head'] = meta
    if (digest(root/'factor.json')!=sha or lineage(root/'factorbranches')!=proof['groups']
            or any(digest(models/(k+'.pkml'))!=v for k,v in spec['models'].items())):
        raise ValueError('source drift')
    atomic(out/'protocol.json',report)
    print(digest(out/'protocol.json'))


if __name__=='__main__':
    root,models,sha,original,out,day,*seeds = sys.argv[1:]
    build(Path(root),Path(models),sha,Path(original),Path(out),list(map(int,seeds)),int(day))