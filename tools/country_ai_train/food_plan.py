"""Balanced pure subsidy interventions, selected without viewing outcomes."""
import argparse
from collections import Counter
import json
from pathlib import Path
from audit import check_lineage
from collect import atomic,digest,planned_jobs
from completion_data import extend
from coverage_extension import recheck_windows
from sample_plan import limits
from producer import read_log
from survey import packets
from train import dataset,lineage


def stratum(p):
    if p['baseline']!=0 or len(p['actions'])!=2:
        return None
    hold,treatment=p['actions']
    if (hold[:3]!=[0,-1,-1] or treatment[:3]!=[3,-1,-1] or hold[125:]!=treatment[125:] or hold[124]==treatment[124]
            or max(hold[124],treatment[124])!=0 or not 0<=hold[8]<=4096):
        return None
    x=hold[4:]
    # A negative balance is not proof of low purchasing power. It is a
    # stratification variable, never a diagnosis or an input from the future.
    return ('off' if x[120] else 'on',min(2,x[4]*10//4096),int(x[32]<x[33]))


def choose(items,days,existing,per_cell):
    if type(per_cell)!=int or per_cell<1 or not items:
        raise ValueError('invalid panel size')
    limits(items)
    cells={}
    for p in items:
        key=p['seed'],p['day']
        cell=stratum(p)
        if cell and key not in existing and key[1]+90<=days:
            cells.setdefault(cell,[]).append(key)
    if {k[0] for k in cells}!={'on','off'}:
        raise ValueError('need both policy directions')
    selected=[]
    counts=Counter()
    for cell,keys in sorted(cells.items(),key=lambda kv:(len(kv[1]),kv[0])):
        taken=set()
        for _ in range(per_cell):
            choices=[k for k in keys if k[0] not in taken]
            if not choices:
                raise ValueError('not enough independent training worlds in stratum')
            seed,day=min(choices,key=lambda k:(counts[k[0]],k))
            selected.append(dict(seed=seed,day=day,arms=2,stratum=list(cell)))
            taken.add(seed)
            counts[seed]+=1
    return selected


def register(scan,groups,models,per_cell):
    check_lineage(groups,models)
    data=json.loads(scan.read_text())
    initial={(g.seed,g.day) for g in dataset(groups)['train']}
    if (not data['revision'].startswith(data['build']+':') or not data['seeds'] or sorted(set(data['seeds']))!=data['seeds'] or
            any(json.loads(p.read_text())['build']!=data['revision'] for p in groups.glob('*/group.json'))):
        raise ValueError('unexpected survey or group revision')
    raw=[]
    for seed in data['seeds']:
        rows,_,_=read_log(scan.parent/str(seed)/'survey.log')
        raw.extend(packets(seed,data['days'],rows))
    if raw!=data['packets']:
        raise ValueError('survey changed')
    index={(p['seed'],p['day']):p for p in raw}
    recheck_windows(scan,groups,{k:index[k] for k in initial if k in index and k[1]+90<=data['days']})
    selected=choose(raw,data['days'],initial,per_cell)
    return dict(build=data['build'],survey_sha256=digest(scan),original=lineage(groups),
                training_only=True,release_authorized=False,selected=selected,per_cell=per_cell,
                planned_processes=3*len(selected),process_budget=3*len(selected)),initial


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for field in ('scan','groups','models','plan'):
        cli.add_argument(field,type=Path)
    action=cli.add_mutually_exclusive_group(required=True)
    action.add_argument('--per-cell',type=int)
    action.add_argument('--freeze',type=Path,nargs=2,metavar=('EXTRA','OUT'))
    args=cli.parse_args()
    if args.freeze:
        extra,out=args.freeze
        spec=json.loads(args.plan.read_text())
        expected,initial=register(args.scan,args.groups,args.models,spec['per_cell'])
        if out.exists() or spec!=expected:
            raise ValueError('changed food panel or existing output')
        jobs=planned_jobs(args.plan,args.scan,spec['build'])
        extend(args.scan,args.plan,args.groups,args.models,extra,out,spec,jobs,initial)
    elif args.plan.exists():
        cli.error('choose a new registration path')
    else:
        atomic(args.plan,register(args.scan,args.groups,args.models,args.per_cell)[0])