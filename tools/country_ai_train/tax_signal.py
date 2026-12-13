"""Separate income-tax signal loss in training from final integer rounding."""
import argparse
import json
from pathlib import Path
import numpy as np
from audit import check_lineage, decode
from collect import atomic, digest, split
from tax_panel import INDEX, triple
from train import (AccumulatorRelative, DIMS, Q, batch, dataset, fit, forward,
                   infer, quantize, rule_indices, utility)


def inspect(groups, ids, layers, model):
    if not groups or len(groups) != len(ids) or any(split(g.seed) != 'train' for g in groups):
        raise ValueError('only matched training packets')
    if not isinstance(model, AccumulatorRelative):
        raise ValueError('expected accumulator-relative quantization')
    dequant = [(w.T.astype(float)/(1<<s), b.astype(float)/(Q*(1<<s))) for w,b,s in model]
    rows = []
    spans = []
    for g, arms in zip(groups,ids):
        cut, base, rise = arms
        if (base != g.baseline or len(set(arms)) != 3 or min(arms)<0 or max(arms)>=len(g.x)
                or g.x[base,INDEX] != 0 or not g.x[cut,INDEX] < 0
                or g.x[cut,INDEX] != -g.x[rise,INDEX]
                or np.any(np.delete(g.x[arms]-g.x[base], INDEX, axis=1))):
            raise ValueError('invalid symmetric contrast')
        def relative(y):
            values = utility(np.where(np.isfinite(g.y),y,np.nan))
            return (values[[cut,rise]]-values[base]).tolist()
        hidden = forward(layers,g.x/Q)
        spans.append(hidden[-2][[cut,rise]]-hidden[-2][base])
        rows.append(dict(seed=g.seed,day=g.day,actual=relative(g.y*Q),
                         fitted=relative(hidden[-1]*Q),
                         rounded_weights=relative(forward(dequant,g.x/Q)[-1]*Q),
                         integer=relative(infer(model,g.x))))
    def values(key):
        return np.asarray([row[key] for row in rows])
    def mae(a,b):
        return float(np.abs(values(a)-values(b)).mean())
    return dict(rows=rows,actual_to_fit=mae('actual','fitted'),
                fit_to_quantized_weights=mae('fitted','rounded_weights'),
                quantized_to_integer=mae('rounded_weights','integer'),
                max_hidden_contrast_spread=float(np.ptp(np.asarray(spans),axis=0).max()))


def run(root, models):
    check_lineage(root,models)
    identity = digest(models/'report.json')
    report = json.loads((models/'report.json').read_bytes())
    if report.get('mlp_initialization') != 'huber_ridge_v1':
        raise ValueError('expected robust head')
    parts = dataset(root)
    train,val = parts['train'],parts['validation']
    groups, ids = [], []
    for g in train:
        arms = triple(json.loads((root/f'{g.seed}-{g.day}'/'group.json').read_bytes()))
        if arms:
            groups.append(g)
            ids.append(arms)
    result = dict(training_only=True,release_authorized=False,source_report=identity)
    for name,dims in DIMS.items():
        method = report['selection'][name]['selected']
        if method not in ('factored','move_paths','food_paths'):
            raise ValueError('expected separated channels')
        layers = fit(dims,batch(train),batch(val),train_ref=rule_indices(train),val_ref=rule_indices(val),
                     robust=True,contrast=True,factored=True,move_paths=method=='move_paths',food_paths=method=='food_paths')
        parent,_,_ = decode((models/(name+'.pkml')).read_bytes())
        q = quantize(layers)
        if any(not np.array_equal(a,b) for l,r in zip(parent,q,strict=True) for a,b in zip(l,r,strict=True)):
            raise ValueError('could not reproduce quantized parameters')
        # Evaluate the separated parent before replacing the food channel.
        result[name] = inspect(groups,ids,layers,AccumulatorRelative(q))
    check_lineage(root,models)
    if digest(models/'report.json') != identity:
        raise ValueError('changed fit report')
    return result


if __name__ == '__main__':
    cli = argparse.ArgumentParser()
    for key in ('root','models','out'):
        cli.add_argument(key,type=Path)
    args = cli.parse_args()
    atomic(args.out,run(args.root,args.models))