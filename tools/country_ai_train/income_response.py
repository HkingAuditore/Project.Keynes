"""Fit two signed, quantization-aware income-tax paths in unused PKML 3 units."""
import argparse
import json
from collections import Counter
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from audit import check_lineage, decode
from collect import atomic, digest, split
from feature_spec import SCHEMA
from risk import explain
from tax_panel import INDEX, triple
from train import (AccumulatorRelative, DIMS, Q, batch, calibration_margin, dataset,
                   encode, infer, lineage, rule_indices)


def install(parent, head):
    # First layer: positive and negative steps, positive household income.
    # Second layer: step and ReLU(step-income), both zero for a zero step.
    # No bias or existing edge may be repurposed. Keep final rounding shared.
    if (not isinstance(parent,AccumulatorRelative) or (160,*(len(w) for w,b,s in parent)) not in DIMS.values()
            or [s for w,b,s in parent] != [3]+[5]*(len(parent)-2)+[11]
            or head.shape!=(32,2) or head.dtype.kind!='i' or head.min() < -127 or head.max()>127):
        raise ValueError('incompatible parent or income weights')
    q = AccumulatorRelative((w.copy(),b.copy(),s) for w,b,s in parent)
    for j,(w,b,s) in enumerate(q[:-1]):
        unused = (w==0).all(1) & (b==0) & (q[j+1][0]==0).all(0)
        n = 3 if j==0 else 4
        idx = np.flatnonzero(unused)[:n]
        if len(idx)!=n:
            raise ValueError('no disconnected income paths')
        if j==0:
            w[idx[:2],INDEX] = [120,-120]
            w[idx[2],32] = 8
        elif j==1:
            w[idx,prev[[0,1,0,1]]] = 120
            w[idx[2:],prev[2]] = -120
        else:
            w[idx,prev] = 32
        prev = idx
    q[-1][0][:,prev] = head[:,[0,0,1,1]] * [1,-1,1,-1]
    return q


def observations(root, groups, parent):
    if (not groups or len({(g.seed,g.day) for g in groups})!=len(groups)
            or any(split(g.seed)!='train' for g in groups)):
        raise ValueError('unique training windows required')
    rows = []
    for g in groups:
        packet = json.loads((root/f'{g.seed}-{g.day}'/'group.json').read_bytes())
        ids = triple(packet)
        if not ids:
            continue
        cut,base,rise = ids
        if (base!=g.baseline or not np.array_equal([r[4:] for r in packet['actions']],g.x)
                or g.x[0,INDEX]!=0 or g.x[rise,INDEX]!=41 or g.x[base,112]!=Q
                or np.isinf(g.y).any()):
            raise ValueError('unexpected matched intervention')
        # Exact pre-rounding residual in candidate minus hold accumulator units.
        x = g.x.astype(np.int64)
        for w,b,s in parent[:-1]:
            x = np.clip((x@w.T+b+(1<<(s-1)))>>s,0,32767)
        acc = (x-x[0])@parent[-1][0].T
        income = max(0,int(g.x[base,32]))
        z = np.array([(120*v+16)//32 for v in (615,max(0,615-income))])
        for arm,side in ((cut,-1),(rise,1)):
            rows.append((g.seed,side*z,acc[arm],acc[base],(g.y[arm]-g.y[base])*Q))
    if len({r[0] for r in rows})<2:
        raise ValueError('need at least two matched training worlds')
    return rows


def rounded(acc):
    return np.clip(np.sign(acc)*((np.abs(acc)+1024)>>11),-32768,32767)


def fit(rows, conditioned):
    # Exhaust the two INT8 coefficients against the actual integer predictions.
    # The same Huber objective and L2 penalty apply to both variants. Equal
    # world mass; a missing outcome is excluded, never a zero label.
    counts = Counter(r[0] for r in rows)
    if len(counts)<2 or any(split(s)!='train' for s in counts):
        raise ValueError('need distinct training worlds')
    z, arm, base, y = [np.stack(v) for v in list(zip(*rows))[1:]]
    if np.isinf(y).any() or y.shape!=(len(rows),32) or z.shape!=(len(rows),2):
        raise ValueError('invalid income observations')
    scale = np.array([1/counts[r[0]] for r in rows])
    candidates = np.arange(-127,128,dtype=np.int64)
    a,b = np.meshgrid(candidates,candidates if conditioned else [0],indexing='ij')
    grid = np.stack([a.ravel(),b.ravel()],axis=1)
    penalty = (grid**2).sum(1)/128
    delta = grid@z.T
    head = np.zeros((32,2),dtype=np.int64)
    for k in range(32):
        valid = np.isfinite(y[:,k])
        if not valid.any():
            continue
        pred = rounded(arm[valid,k]+delta[:,valid])-rounded(base[valid,k])
        err = abs(pred-y[valid,k])
        huber = np.where(err<=8,err*err/2,8*(err-4))
        head[k] = grid[np.argmin((huber*scale[valid]).sum(1)+penalty)]
    return head


def export(root, original, out):
    if out.exists():
        raise ValueError('new income experiment directory required')
    check_lineage(root,original)
    identity = digest(original/'report.json')
    sources = {p.name:digest(p) for p in [Path(__file__),Path(__file__).with_name('tax_panel.py')]}
    before = lineage(root)
    parts = dataset(root)
    groups,val = parts['train'],parts['validation']
    raw = np.vstack([g.x for g in groups])
    x,y,mask = batch(val)
    out.parent.mkdir(exist_ok=True,parents=True)
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp)/'weights'
        for variant in ('constant','conditioned'):
            folder = stage/variant
            folder.mkdir(parents=True)
            report = dict(eligible=False,release_authorized=False,experiment='income_v1_'+variant,
                          schema=SCHEMA,input_sha256=before,parent=identity,sources=sources)
            for name in ('linear',*DIMS):
                old = (original/(name+'.pkml')).read_bytes()
                parent,bounds,margin = decode(old)
                if not np.array_equal(bounds,[raw.min(0),raw.max(0)]):
                    raise ValueError('invalid training support')
                explain(val,parent,margin)
                meta = {}
                blob = old
                if name!='linear':
                    rows = observations(root,groups,parent)
                    head = fit(rows,variant=='conditioned')
                    model = install(parent,head)
                    meta.update(head=head.tolist(),worlds=sorted({r[0] for r in rows}))
                    residual = abs(infer(model,x*Q,rule_indices(val))/Q-y)*mask
                    margin = calibration_margin(residual)
                    blob = encode(model,raw,margin)
                    if len(blob)!=len(old):
                        raise ValueError('architecture changed')
                    explain(val,decode(blob)[0],margin)
                dst = folder/(name+'.pkml')
                dst.write_bytes(blob)
                report[name] = dict(sha256=digest(dst),bytes=len(blob),margin=margin,**meta)
            atomic(folder/'report.json',report)
            check_lineage(root,folder)
        check_lineage(root,original)
        if digest(original/'report.json')!=identity or lineage(root)!=before:
            raise ValueError('changed income sources')
        atomic(stage/'comparison.json',{k:digest(p/'report.json') for k,p in
               [('parent',original),('constant',stage/'constant'),('conditioned',stage/'conditioned')]})
        stage.rename(out)


if __name__=='__main__':
    cli = argparse.ArgumentParser()
    for k in ('root','original','out'):
        cli.add_argument(k,type=Path)
    export(**vars(cli.parse_args()))