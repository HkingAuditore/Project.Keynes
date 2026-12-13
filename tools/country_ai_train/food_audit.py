"""Ex ante subsidy model error on all registered interventions, before refitting."""
import argparse
import json
from pathlib import Path
import numpy as np
from audit import check_lineage, decode
from collect import atomic, digest, planned_jobs, split
from compare_completion import check_extension
from coverage_extension import recheck_windows
from food_plan import register, stratum
from train import Q, dataset, infer, lineage, utility


def impact(g,packet,models):
    key=stratum(packet)
    if (not key or g.kinds!=(0,3) or g.baseline!=0 or split(g.seed)!='train'
            or (g.seed,g.day)!=(packet['seed'],packet['day'])
            or not np.array_equal(g.x,[a[4:] for a in packet['actions']])
            or not np.isfinite(g.y[:,[0,1,2,3,4,16,17,18,19,20]]).all()):
        raise ValueError('need matched pure subsidy comparison')
    def outcome(values):
        diff=values[1]-values[0]
        score=utility(np.where(np.isfinite(g.y),values,np.nan))
        return dict(gain_q12=float(Q*(score[1]-score[0])),**{
            f'day{day}':dict(population_fraction=float(diff[i]),hunger_pp=float(100*diff[i+1]),
                              satisfaction_pp=float(100*diff[i+2]),essentials_pp=float(100*diff[i+3]),
                              treasury_per_capita=float(1e6*diff[i+4])) for i,day in ((0,30),(16,90))})
    predictions={}
    for name,(q,bounds,margin) in models.items():
        predicted=outcome(infer(q,g.x)/Q)
        predictions[name]=dict(supported=bool(((g.x>=bounds[0]) & (g.x<=bounds[1])).all()),
                               margin=margin,**predicted)
    return dict(seed=g.seed,day=g.day,stratum=list(key),actual=outcome(g.y),predictions=predictions)


def summarize(results):
    summary={}
    for action in ('on','off'):
        group=[r for r in results if r['stratum'][0]==action]
        if not group:
            raise ValueError('missing direction')
        actual=np.array([r['actual']['gain_q12'] for r in group])
        score={}
        for name in ('linear','tiny','small'):
            pred=np.array([r['predictions'][name]['gain_q12'] for r in group])
            score[name]=dict(supported=sum(r['predictions'][name]['supported'] for r in group),
                             mae=float(np.mean(abs(actual-pred))),correct_sign=int((pred*actual>0).sum()),
                             tied=int((pred==0).sum()))
        summary[action]=dict(n=len(group),positive=int((actual>0).sum()),negative=int((actual<0).sum()),
                             zero_mae=float(np.mean(abs(actual))),models=score)
    return summary


def audit(scan,base,weights,plan,combined):
    spec=json.loads(plan.read_text())
    if register(scan,base,weights,spec['per_cell'])[0]!=spec:
        raise ValueError('different subsidy plan')
    jobs=planned_jobs(plan,scan,spec['build'])
    manifest=json.loads((combined/'extension.json').read_text())
    before,after=lineage(base),lineage(combined)
    parts=dataset(combined)
    check_extension(before,after,manifest,dataset(base),parts)
    if (manifest['plan_sha256']!=digest(plan) or manifest['release_authorized'] is not False
            or set(manifest['added'])!={f'{s}-{d}' for s,d in jobs}):
        raise ValueError('different frozen interventions')
    recheck_windows(scan,combined,jobs)
    models={k:decode((weights/(k+'.pkml')).read_bytes()) for k in ('linear','tiny','small')}
    lookup={(g.seed,g.day):g for g in parts['train']}
    results=[impact(lookup[k],p,models) for k,p in jobs.items()]
    check_lineage(base,weights)
    if after!=lineage(combined) or before!=lineage(base):
        raise ValueError('changed groups')
    return dict(training_only=True,release_authorized=False,pre_refit=True,plan=digest(plan),
                base_models=digest(weights/'report.json'),new_groups=manifest['added'],
                summary=summarize(results),results=results)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for name in ('scan','base','weights','plan','combined','out'):
        cli.add_argument(name,type=Path)
    args=vars(cli.parse_args())
    out=args.pop('out')
    atomic(out,audit(**args))