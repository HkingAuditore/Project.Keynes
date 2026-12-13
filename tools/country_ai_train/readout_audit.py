"""Rebuild a selected MLP and separate fitting, weight and arithmetic errors."""
import argparse
import json
from pathlib import Path
import numpy as np
from audit import check_lineage
from collect import atomic,digest,split
from scoring import policy_score
from train import (DIMS,Q,HoldRelative,batch,calibration_margin,dataset,encode,fit,forward,
                   infer,quantize,rule_indices,utility)


def observations(groups,layers,q):
    if not groups or any(split(g.seed)!='train' or len(g.x)<2 or not 0<=g.baseline<len(g.x) for g in groups):
        raise ValueError('measure only training observations')
    dequantized=[(w.T.astype(float)/(1<<s),b.astype(float)/(Q*(1<<s))) for w,b,s in q]
    results={}
    for g in groups:
        def fp(weights):
            y=forward(weights,g.x/Q)[-1]*Q
            return np.clip(y-y[0],-32768,32767) if isinstance(q,HoldRelative) else y
        integer=infer(q,g.x)
        if not np.array_equal(np.isfinite(g.y),np.broadcast_to(np.isfinite(g.y[0]),g.y.shape)):
            raise ValueError('different observation masks within packet')
        def delta(score):
            return np.delete(score-score[g.baseline],g.baseline)
        def masked(y):
            return utility(np.where(np.isfinite(g.y),y,np.nan))
        for key,score in [('actual',utility(g.y)*Q),('float',masked(fp(layers))),
                          ('rounded_weights',masked(fp(dequantized))),('integer',masked(integer)),
                          ('full_output',utility(integer)),('integer_score',np.array([
                              policy_score(y,[25,20,15,15,15,10]) for y in integer]))]:
            results.setdefault(key,[]).extend(delta(score))
    return {k:dict(arms=len(v),std=float(np.std(v)),peak=float(max(v)),ties=int(np.count_nonzero(np.array(v)==0)),
                   mae_to_float=float(np.mean(abs(np.subtract(v,results['float'])))) if k in ('rounded_weights','integer') else None)
            for k,v in results.items()}


def reproduce(groups,models):
    check_lineage(groups,models)
    initial=digest(models/'report.json')
    report=json.loads((models/'report.json').read_text())
    parts=dataset(groups)
    train,val=parts['train'],parts['validation']
    t,v=batch(train),batch(val)
    tr,vr=rule_indices(train),rule_indices(val)
    result={}
    for name,dims in DIMS.items():
        path=models/(name+'.pkml')
        method=report['selection'][name]['selected']
        if method not in ('hold','paired','all_pairs','contrast','factored','move_paths','food_paths'):
            raise ValueError('unknown fit')
        contrast=method in ('contrast','factored','move_paths','food_paths')
        kwargs={} if method=='hold' else dict(train_ref=tr,val_ref=vr)
        layers=fit(dims,t,v,robust=report.get('mlp_initialization')=='huber_ridge_v1',
                   all_pairs=method=='all_pairs',contrast=contrast,factored=method in ('factored','move_paths','food_paths'),food_paths=method=='food_paths',
                   move_paths=method=='move_paths',**kwargs)
        q=quantize(layers)
        if contrast:
            q=HoldRelative(q)
        margin=calibration_margin(abs(infer(q,v[0]*Q,vr)/Q-v[1])*v[2])
        if encode(q,t[0]*Q,margin)!=path.read_bytes():
            raise ValueError('different reconstructed PKML: '+name)
        result[name]=dict(sha256=digest(path),method=method,margin=margin,
                          stages=observations(train,layers,q))
    check_lineage(groups,models)
    if initial!=digest(models/'report.json'):
        raise ValueError('changed report during reconstruction')
    return dict(training_only=True,release_authorized=False,models=result,report_sha256=initial)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for key in ('groups','models','out'):
        parser.add_argument(key,type=Path)
    args=parser.parse_args()
    atomic(args.out,reproduce(args.groups,args.models))