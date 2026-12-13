"""Freeze food-effect forecasts on new training worlds *before* branching."""
import argparse
import json
from pathlib import Path
import numpy as np
from collect import atomic,digest,planned_jobs,split
from coverage_extension import recheck_windows
from food_market import Q,run
from food_plan import stratum
from market_ablation import STATE,VARIANTS,inputs,measure,predict
from train import dataset,lineage,paired_groups,utility


def choose(data,seen):
    seeds=data['seeds']
    if (not seeds or seeds!=sorted(set(seeds)) or set(seeds)&seen
            or any(split(s)!='train' for s in seeds)):
        raise ValueError('need unseen ordered training worlds')
    picks=[]
    for seed in seeds:
        pool=[p for p in data['packets'] if p['seed']==seed and p['day']+90<=data['days'] and stratum(p)]
        for direction,anchor in [('on',4),('off',88)]:
            valid=[p for p in pool if stratum(p)[0]==direction]
            if not valid:
                raise ValueError(f'missing {direction} window for {seed}')
            picks.append(min(valid,key=lambda p:(abs(p['day']-anchor),p['day'])))
    return picks


def register(args):
    base=measure(args)
    fresh=run(argparse.Namespace(scan=args.fresh,out=args.probes,godot=None))
    data=json.loads(args.fresh.read_text())
    source=json.loads(args.scan.read_text())
    if (fresh['revision']!=source['revision'] or fresh['probe']!=base['probe']
            or digest(args.fresh)!=fresh['survey_sha256'] or not fresh['revision'].startswith(data['build']+':')):
        raise ValueError('different build or probe')
    seen={g.seed for part in dataset(args.groups).values() for g in part}|set(source['seeds'])
    picks=choose(data,seen)
    features={(r['seed'],v['day']):v['features'] for r in fresh['results'] for v in r['choices']}
    selected=[]
    holdout=[]
    for p in picks:
        seed,day=p['seed'],p['day']
        a,b=p['actions']
        selected.append(dict(seed=seed,day=day,arms=2,direction=stratum(p)[0]))
        holdout.append(dict(state=[a[i+4] for i in STATE]+[b[124]-a[124]],market=features[seed,day]))
    train=base['samples']
    # No outcomes for the new windows, not even a placeholder zero label.
    y=np.array([r['gain'] for r in train]+[np.nan]*len(picks))
    fit=np.isfinite(y)
    if fit.sum()!=len(train):
        raise ValueError('missing training outcomes')
    forecasts={}
    for name,fields in VARIANTS.items():
        x=inputs(train+holdout,fields)
        forecasts[name]=predict(x,y,fit,~fit).tolist() if name!='zero' else [0.]*len(picks)
    return dict(training_only=True,release_authorized=False,build=data['build'],selected=selected,
                process_budget=3*len(picks),planned_processes=3*len(picks),survey_sha256=digest(args.fresh),
                base_survey=base['survey'],groups=base['groups'],probe=base['probe'],base_logs=base['logs'],
                logs=[r['probe_sha256'] for r in fresh['results']],forecasts=forecasts,
                tools={f:digest(Path(__file__).with_name(f+'.py')) for f in ('market_trial','food_plan',
                    'market_ablation','food_market','train','survey','producer','collect')})


def evaluate(args):
    root,expected=args.verify
    root=Path(root)
    if digest(args.plan)!=expected or json.loads(args.plan.read_text())!=register(args):
        raise ValueError('changed registered forecast or source')
    spec=json.loads(args.plan.read_text())
    jobs=planned_jobs(args.plan,args.fresh,spec['build'])
    before=lineage(root)
    parts=paired_groups(root)
    by_key={(g.seed,g.day):g for g in parts['train']}
    revision=json.loads(args.fresh.read_text())['revision']
    if (by_key.keys()!=jobs.keys() or parts['validation'] or parts['test'] or any(root.glob('*/no_choice.json'))
            or any(not (p.parent/'.ai-experiment').is_file() or json.loads(p.read_text())['build']!=revision
                   for p in root.glob('*/group.json'))):
        raise ValueError('missing, unregistered or non-live intervention')
    recheck_windows(args.fresh,root,jobs)
    truth=np.array([np.diff(utility(by_key[k].y))[0]*Q for k in jobs])
    if not np.isfinite(truth).all():
        raise ValueError('missing outcome')
    scores={}
    for key,values in spec['forecasts'].items():
        pred=np.asarray(values)
        score={}
        for scope in ('all','on','off'):
            mask=np.array([scope in ('all',p['direction']) for p in spec['selected']])
            a,b=truth[mask],pred[mask]
            score[scope]=dict(n=len(a),mae=float(abs(a-b).mean()),
                regret=float((np.maximum(0,a)-np.where(b>0,a,0)).mean()),
                rank=float((.5+.5*np.sign(a)*np.sign(b)).mean()))
        scores[key]=score
    if before!=lineage(root) or digest(args.plan)!=expected:
        raise ValueError('changed during evaluation')
    return dict(training_only=True,release_authorized=False,protocol=expected,groups=before,
                actual=truth.tolist(),scores=scores)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for key in ('scan','out','groups','models','fresh','probes','plan'):
        cli.add_argument(key,type=Path)
    cli.add_argument('--verify',nargs=2,metavar=('BRANCHES','SHA256'))
    args=cli.parse_args()
    args.godot=None
    if args.verify:
        atomic(Path(args.verify[0])/'market_trial.json',evaluate(args))
    elif args.plan.exists():
        cli.error('choose a new registration path')
    else:
        atomic(args.plan,register(args))
        print(digest(args.plan))