"""Precommit matched within-country subsidy withdrawal contrasts on new training worlds."""
import argparse
import json
from pathlib import Path
from collect import atomic,digest,planned_jobs,split,target_slot
from coverage_extension import recheck_windows
from food_plan import stratum
from producer import read_log
from survey import packets
from train import dataset,lineage,paired_groups


def choose(data,seen):
    seeds=data['seeds']
    if (not seeds or seeds!=sorted(set(seeds)) or set(seeds)&seen
            or any(type(s)!=int or s<=0 or split(s)!='train' for s in seeds)):
        raise ValueError('need disjoint training worlds')
    selected=[]
    for s in seeds:
        candidates={}
        for p in data['packets']:
            if p['seed']!=s or p['day']+90>data['days'] or (stratum(p) or [''])[0]!='off':
                continue
            day=p['day']
            if day in candidates:
                raise ValueError('duplicate subsidy window')
            candidates[day]=p['actions'][0][8]
        pairs=[(a,b) for a in candidates for b in candidates if target_slot(a)==target_slot(b)
               and candidates[a]>candidates[b]]
        if not pairs:
            raise ValueError(f'no same-country hunger contrast: {s}')
        high,low=min(pairs,key=lambda ab:(candidates[ab[1]]-candidates[ab[0]],abs(ab[0]-ab[1]),*ab))
        for d,pressure in [(high,'higher'),(low,'lower')]:
            selected.append(dict(seed=s,day=d,arms=2,pressure=pressure,slot=target_slot(d),hunger=candidates[d]))
    return selected


def register(scan,roots):
    data=json.loads(scan.read_text())
    before=[lineage(p) for p in roots]
    parts=[dataset(roots[0]),paired_groups(roots[1])]
    worlds=[{g.seed for groups in part.values() for g in groups} for part in parts]
    if (worlds[0]&worlds[1] or parts[1]['validation'] or parts[1]['test'] or not data['revision'].startswith(data['build']+':')
            or any(json.loads(p.read_text())['build']!=data['revision'] for root in roots for p in root.glob('*/group.json'))):
        raise ValueError('need same-build independent observations')
    selected=choose(data,worlds[0]|worlds[1])
    logs={}
    items=[]
    for s in data['seeds']:
        rows,_,logs[str(s)]=read_log(scan.parent/str(s)/'survey.log')
        items.extend(packets(s,data['days'],rows))
        targets={v['day'] for v in selected if v['seed']==s}
        if len({r['handle'] for r in rows if r['day'] in targets})!=1:
            raise ValueError('different target countries')
    if data['packets']!=items or before!=[lineage(p) for p in roots]:
        raise ValueError('survey or fit data changed')
    return dict(training_only=True,release_authorized=False,selected=selected,build=data['build'],
                survey_sha256=digest(scan),logs=logs,training=before,process_budget=3*len(selected),
                planned_processes=3*len(selected),tools={k:digest(Path(__file__).with_name(k+'.py'))
                for k in ('stress_plan','train','collect','food_plan','producer','survey','channels','feature_spec')})


def verify(args):
    if digest(args.plan)!=args.sha or json.loads(args.plan.read_text())!=register(args.scan,args.roots):
        raise ValueError('different frozen selection or source')
    data=json.loads(args.scan.read_text())
    return planned_jobs(args.plan,args.scan,data['build'])


def live(args,root):
    before=lineage(root)
    jobs=verify(args)
    revision=json.loads(args.scan.read_text())['revision']
    parts=paired_groups(root)
    groups={(g.seed,g.day):g for g in parts['train']}
    if (parts['validation'] or parts['test'] or groups.keys()!=jobs.keys() or any(root.glob('*/no_choice.json'))
            or any(not (p.parent/'.ai-experiment').is_file() or json.loads(p.read_text())['build']!=revision
                   for p in root.glob('*/group.json'))):
        raise ValueError('missing or unexpected live interventions')
    recheck_windows(args.scan,root,jobs)
    if lineage(root)!=before or digest(args.plan)!=args.sha:
        raise ValueError('changed during evaluation')
    return [groups[k] for k in jobs],before


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('scan',type=Path)
    cli.add_argument('roots',nargs=2,type=Path)
    cli.add_argument('plan',type=Path)
    args=cli.parse_args()
    if args.plan.exists():
        cli.error('choose a fresh protocol path')
    atomic(args.plan,register(args.scan,args.roots))
    print(digest(args.plan))