"""Pair MOVE opportunities in the same country 30 days apart; never match on intervention labels."""
import argparse
import json
from pathlib import Path
from audit import check_lineage
from collect import atomic, digest, planned_jobs, target_slot
from completion_data import extend
from coverage_extension import recheck_windows
from producer import run
from train import dataset, lineage


def moves(packet):
    if packet['baseline']!=0:
        return {}
    hold=packet['actions'][0]
    # The food policy can be different on the two dates. It must not change
    # within a MOVE intervention; compare effects against each date's own hold.
    result={}
    for arm,a in enumerate(packet['actions']):
        if a[0]!=4 or a[-1]!=4096:
            continue
        if a[124:133]!=hold[124:133] or a[142:147]!=hold[142:147] or a[1] in result:
            return {}
        result[a[1]]=(arm,a[129:])
    return result


def choose(results,packets,existing,days,budget):
    selected=[]
    pairs=[]
    remaining=budget
    for world in results:
        seed=world['seed']
        choices={r['day']:r for r in world['choices']}
        for day,event in sorted(choices.items()):
            prior=choices.get(day-30)
            if (not prior or event['first_output_days'] is None or prior['first_output_days'] is not None
                    or day+90>days or prior['slot']!=event['slot'] or event['slot']!=target_slot(day)
                    or prior['lead']!=event['lead'] or event['lead']>=10
                    or any(r['active'] or r['pending'] or not r['move'] for r in (prior,event))):
                continue
            dates=[(seed,day-30),(seed,day)]
            left,right=[moves(packets[k]) for k in dates]
            if len(left)<2 or left.keys()!=right.keys() or any(left[t][1]!=right[t][1] for t in left):
                continue
            jobs=[dict(seed=s,day=d,arms=len(packets[s,d]['actions'])) for s,d in dates if (s,d) not in existing]
            cost=sum(1+j['arms'] for j in jobs)
            if not jobs or cost>remaining:
                continue
            remaining-=cost
            pairs.append(dict(seed=seed,slot=event['slot'],prior=day-30,event=day,lead=event['lead'],
                              targets=[dict(tech=t,prior_arm=left[t][0],event_arm=right[t][0]) for t in sorted(left)]))
            selected.extend(jobs)
    if not pairs:
        raise ValueError('no complete matched producer pair within budget')
    return dict(process_budget=budget,planned_processes=budget-remaining,pairs=pairs,selected=selected)


def registration(args,budget):
    evidence=run(argparse.Namespace(scan=args.scan,out=args.probes,godot=None))
    data=json.loads(args.scan.read_text())
    if evidence['survey_sha256']!=digest(args.scan):
        raise ValueError('survey changed')
    check_lineage(args.original,args.models)
    existing={(g.seed,g.day) for g in dataset(args.original)['train']}
    if any(json.loads(p.read_text())['build']!=data['revision'] for p in args.original.glob('*/group.json')):
        raise ValueError('original and probe builds differ')
    lookup={(p['seed'],p['day']):p for p in data['packets']}
    recheck_windows(args.scan,args.original,{k:lookup[k] for k in existing if k in lookup})
    registration=choose(evidence['results'],lookup,existing,data['days'],budget)
    return dict(**registration,build=data['build'],survey_sha256=digest(args.scan),original=lineage(args.original),
                training_only=True,release_authorized=False,probe=evidence['probe'],
                logs=[r['probe_sha256'] for r in evidence['results']]),existing


def main(args):
    if args.freeze:
        extra,out=args.freeze
        spec=json.loads(args.plan.read_text())
        current,initial=registration(args,spec['process_budget'])
        if out.exists() or current!=spec:
            raise ValueError('changed producer registration or existing output')
        jobs=planned_jobs(args.plan,args.scan,spec['build'])
        extend(args.scan,args.plan,args.original,args.models,extra,out,spec,jobs,initial)
    elif args.plan.exists():
        raise ValueError('choose a new plan')
    else:
        atomic(args.plan,registration(args,args.budget)[0])


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ('scan','probes','original','models','plan'):
        parser.add_argument(name,type=Path)
    mode=parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--budget',type=int)
    mode.add_argument('--freeze',type=Path,nargs=2,metavar=('EXTRA','OUT'))
    main(parser.parse_args())