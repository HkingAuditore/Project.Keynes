"""Measure actual first-production interventions on either side of the queue guard."""
import argparse
import json
from pathlib import Path
from collect import atomic, digest, planned_jobs, split, target_slot
from coverage_extension import recheck_windows
from completion_data import extend
from head_audit import audit
from producer_plan import moves
from train import dataset, paired_groups, lineage


def schedule(plan,scan):
    old=json.loads(plan.read_text())
    data=json.loads(scan.read_text())
    if (old.get('training_only') is not True or old.get('release_authorized') is not False or not old['pairs']
            or len({(r['seed'],r['event']) for r in old['pairs']})!=len(old['pairs'])):
        raise ValueError('expected unique training pairs')
    index={(p['seed'],p['day']):p for p in data['packets']}
    selected=[]
    for pair in old['pairs']:
        seed,day=pair['seed'],pair['event']
        if (day-pair['prior']!=30 or day+90>data['days'] or (seed,day) not in index
                or (seed,day-30) not in index or split(seed)!='train' or pair['slot']!=target_slot(day)
                or not 0<=pair['lead']<10 or len(moves(index[seed,day]))<2):
            raise ValueError('incomplete producer window')
        selected.append(dict(seed=seed,day=day,arms=len(index[seed,day]['actions'])))
    cost=sum(1+i['arms'] for i in selected)
    return dict(build=data['build'],survey_sha256=digest(scan),parent=digest(plan),selected=selected,
                process_budget=cost,planned_processes=cost,training_only=True,release_authorized=False)


def verify_source(plan,groups):
    manifest=json.loads((groups/'extension.json').read_text())
    spec=json.loads(plan.read_text())
    if (manifest['plan_sha256']!=digest(plan) or manifest['release_authorized'] is not False
            or spec['original']!=manifest['original'] or manifest['original'].keys() & manifest['added'].keys()
            or set(manifest['added'])!={f"{j['seed']}-{j['day']}" for j in spec['selected']}
            or lineage(groups)!={**manifest['original'],**manifest['added']}):
        raise ValueError('unmatched original intervention manifest')


def common_rows(left,right):
    # Compare raw units and missing markers before normalization. Only the
    # choice trace can differ, since it contains the entire new menu.
    def rows(group):
        result={}
        for action,arm in zip(group['actions'],group['arms'],strict=True):
            if tuple(action) in result:
                raise ValueError('duplicate candidate')
            result[tuple(action)]=[dict(r,trace='') for r in arm]
        return result
    a,b=rows(left),rows(right)
    shared=a.keys() & b.keys()
    if (left['actions'][0]!=right['actions'][0] or any(a[k]!=b[k] for k in shared)):
        raise ValueError('unchanged action produced different observations')
    return len(shared)


def effects(groups,scan,jobs,exact):
    before=lineage(groups)
    data=json.loads(scan.read_text())
    parts=paired_groups(groups)
    if not before or any(json.loads(path.read_text())['build']!=data['revision'] for path in groups.glob('*/group.json')):
        raise ValueError('unexpected source revision')
    keys={(g.seed,g.day) for g in parts['train']}
    if not jobs.keys()<=keys or (exact and (jobs.keys()!=keys or parts['validation'] or parts['test'])):
        raise ValueError('unexpected training groups')
    recheck_windows(scan,groups,jobs)
    results={}
    for g in parts['train']:
        key=g.seed,g.day
        if key not in jobs:
            continue
        if g.baseline!=0:
            raise ValueError('expected hold baseline')
        arms=moves(jobs[key])
        if not arms:
            raise ValueError('missing pure MOVE targets')
        results[key]={tech:dict(arm=i,completed=[int(g.y[i,j]) for j in (12,28)])
                      for tech,(i,_) in arms.items()}
    if lineage(groups)!=before:
        raise ValueError('data changed during audit')
    raw={}
    for path in groups.glob('*/group.json'):
        item=json.loads(path.read_text())
        raw[item['seed'],item['day']]=item
    if lineage(groups)!=before:
        raise ValueError('source changed while reading observations')
    return results,raw,before


def prepare(args):
    verify_source(args.plan,args.original)
    proof=audit(argparse.Namespace(scan=args.scan,after=args.after,out=args.heads,godot=None))
    spec=json.loads(args.plan.read_text())
    if digest(args.scan)!=spec['survey_sha256']:
        raise ValueError('original survey changed')
    index={(p['seed'],p['day']):p for p in json.loads(args.scan.read_text())['packets']}
    old_jobs={(r['seed'],r[k]):index[r['seed'],r[k]] for r in spec['pairs'] for k in ('prior','event')}
    for r in spec['pairs']:
        first,last=[moves(old_jobs[r['seed'],r[k]]) for k in ('prior','event')]
        if (len(first)<2 or first.keys()!=last.keys() or any(first[t][1]!=last[t][1] for t in first)
                or r['targets']!=[dict(tech=t,prior_arm=first[t][0],event_arm=last[t][0]) for t in sorted(first)]):
            raise ValueError('changed target registration')
    return schedule(args.plan,args.after),spec,proof,old_jobs


def compare(args):
    expected,spec,proof,old_jobs=prepare(args)
    if json.loads(args.registration.read_text())!=expected:
        raise ValueError('guarded registration changed')
    plan=planned_jobs(args.registration,args.after,expected['build'])
    old,left,original=effects(args.original,args.scan,old_jobs,False)
    new,right,guarded=effects(args.guarded,args.after,plan,True)
    removed={(r['seed'],r['day']):set(r['removed']) for r in proof['comparison']['changed']}
    pairs=[]
    shared=0
    for pair in spec['pairs']:
        key=pair['seed'],pair['event']
        prior=old[pair['seed'],pair['prior']]
        event=old[key]
        after=new[key]
        shared+=common_rows(left[key],right[key])
        if {event[t]['arm'] for t in event.keys()-after.keys()}!=removed.get(key,set()):
            raise ValueError('changed target registration')
        pairs.append(dict(seed=key[0],slot=pair['slot'],day=key[1],prior=prior,event=event,guarded=after))
    summary={}
    for key in ('prior','event','guarded'):
        changes=[v['completed'] for pair in pairs for v in pair[key].values()]
        summary[key]=dict(arms=len(changes),fewer=[sum(r[i]<0 for r in changes) for i in (0,1)],
                          more=[sum(r[i]>0 for r in changes) for i in (0,1)])
    verify_source(args.plan,args.original)
    if lineage(args.guarded)!=guarded or lineage(args.original)!=original:
        raise ValueError('interventions changed during comparison')
    return dict(training_only=True,release_authorized=False,summary=summary,pairs=pairs,
                shared_arms=shared,guarded=guarded,original=original,
                registration_sha256=digest(args.registration),observed_days=[30,90])


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ('scan','heads','plan','original','after','registration'):
        parser.add_argument(name,type=Path)
    parser.add_argument('--guarded',type=Path,help='verify actual interventions; omit to register')
    parser.add_argument('--freeze',type=Path,nargs=3,metavar=('NEW_BASE','NEW_MODELS','OUT'),
                        help='extend a same-build base after checking the guarded arms')
    args=parser.parse_args()
    if args.freeze and not args.guarded:
        parser.error('--freeze requires --guarded')
    if args.guarded:
        report=compare(args)
        if args.freeze:
            base,models,out=args.freeze
            spec=json.loads(args.registration.read_text())
            jobs=planned_jobs(args.registration,args.after,spec['build'])
            initial={(g.seed,g.day) for g in dataset(base)['train']}
            if (out.exists() or lineage(args.guarded)!=report['guarded']
                    or digest(args.registration)!=report['registration_sha256']):
                raise ValueError('existing output or changed guarded evidence')
            extend(args.after,args.registration,base,models,args.guarded,out,spec,jobs,initial)
        atomic(args.guarded/'producer_effects.json',report)
    else:
        if args.registration.exists():
            parser.error('use a new registration path')
        atomic(args.registration,prepare(args)[0])