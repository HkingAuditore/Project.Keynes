"""Refit both paths per training-world fold; never use deployment weights in CV."""
import argparse
from pathlib import Path
import numpy as np
from collect import atomic,split
from food_fusion import coefficients,fuse,drift
from stress_model import score
from train import (DIMS,Q,HoldRelative,batch,dataset,fit,infer,lineage,masked_ridge,
                   metrics,quantize,rule_indices,utility)
from world_cv import folds,gated,summarize,training_paths


def evaluate(groups,q):
    def predict(x):
        return infer(q,x)/Q if q is not None else np.zeros((len(x),32))
    stats=metrics(groups,predict)
    del stats['groups']
    cases=[]
    for g in groups:
        y=g.y*Q
        if not (np.isnan(y)==np.isin(np.arange(32),[10,26])).all():
            raise ValueError('unexpected observation mask')
        pred=predict(g.x)*Q
        chosen=int(utility(np.where(np.isnan(y),np.nan,pred)).argmax())
        def difference(z,i):
            return score(np.nan_to_num(z[i]-z[g.baseline]))
        actual=difference(y,chosen)
        alternatives=[i for i in range(len(y)) if i!=g.baseline]
        adverse=[i for i in alternatives if difference(y,i)['welfare']<=-Q/100]
        flags=[i for i in alternatives if difference(pred,i)['welfare']<=-Q/100]
        cases.append(dict(seed=g.seed,day=g.day,chosen=chosen,baseline=g.baseline,
                          actual=actual,predicted=difference(pred,chosen),adverse=adverse,flags=flags))
    stats['gain_q12']=float(np.mean([c['actual']['gain'] for c in cases]))
    return stats,cases


def count(cases):
    return dict(windows=len(cases),switches=sum(c['chosen']!=c['baseline'] for c in cases),
                adverse_arms=sum(len(c['adverse']) for c in cases),
                caught=sum(len(set(c['adverse'])&set(c['flags'])) for c in cases),
                false_alarms=sum(len(set(c['flags'])-set(c['adverse'])) for c in cases),
                adverse_chosen=sum(c['chosen'] in c['adverse'] for c in cases))


def refit(train,stop,probe):
    seeds=[{g.seed for g in gs} for gs in (train,stop,probe)]
    if (not seeds[0] or len(seeds[1])!=1 or len(seeds[2])!=1 or any(split(s)!='train' for g in seeds for s in g)
            or len(set.union(*seeds))!=sum(map(len,seeds))):
        raise ValueError('training, early stop and probe worlds must be disjoint')
    t,v=batch(train),batch(stop)
    tr,vr=rule_indices(train),rule_indices(stop)
    bounds=t[0].min(0)*Q,t[0].max(0)*Q
    head=coefficients(train)
    models={'zero':None,'linear':quantize([(masked_ridge(*t),np.zeros(32))])}
    cross={}
    for name,dims in DIMS.items():
        # Fixed factored baseline for both sizes; avoid selecting paths on the probe.
        layers=fit(dims,t,v,train_ref=tr,val_ref=vr,robust=True,factored=True,contrast=True)
        model=HoldRelative(quantize(layers))
        models[name]=model
        models[name+'_fusion']=fuse(model,head)
        cross[name]=drift(probe,model,models[name+'_fusion'])
    stats={}
    for name,model in models.items():
        summary,cases=evaluate(probe,model)
        gate=gated(probe,model,bounds,v,vr) if model is not None else None
        stats[name]=dict(summary=summary,cases=cases,gate=gate)
    return dict(train=sorted(seeds[0]),stop=stop[0].seed,probe=probe[0].seed,models=stats,drift=cross)


def run(root):
    before=lineage(root)
    groups=dataset(root)['train']
    paths=training_paths(root)
    results=[refit(*parts) for parts in folds(groups)]
    summary={}
    for name in results[0]['models']:
        items=[r['models'][name] for r in results]
        all_cases=[c for item in items for c in item['cases']]
        if len(all_cases)!=len(groups) or {(c['seed'],c['day']) for c in all_cases}!={(g.seed,g.day) for g in groups}:
            raise ValueError('incomplete fold coverage')
        summary[name]=dict(world_mean=summarize([v['summary'] for v in items]),forced=count(all_cases),
                           gated_changes=sum(v['gate']['switched'] for v in items if v['gate']))
    if lineage(root)!=before:
        raise ValueError('changed training groups')
    return dict(training_only=True,release_authorized=False,worlds=len(results),summary=summary,
                folds=results,training={k:v for k,v in before.items() if k in paths})


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('root',type=Path)
    cli.add_argument('out',type=Path)
    args=cli.parse_args()
    atomic(args.out,run(args.root))