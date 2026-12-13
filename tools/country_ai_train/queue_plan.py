"""Pre-register complete MOVE comparisons just before RULES completions, training worlds only."""
import argparse
import json
from pathlib import Path
from collect import atomic, digest, planned_jobs
from completion_data import extend
from coverage_extension import recheck_windows, verified_survey
from survey import packets
from train import dataset, lineage


def opportunities(seed,days,records,expected,anchors=None):
    if packets(seed,days,records)!=expected:
        raise ValueError('survey differs from logs')
    by_day={r['day']:r for r in records if r['day']>1}
    candidates=[]
    for packet in expected:
        day=packet['day']
        actions=packet['actions']
        if day+90>days or packet['baseline']!=0:
            continue
        moves=[a for a in actions if a[0]==4 and a[-1]==4096]
        if len({a[1] for a in moves})<2:
            continue
        # Same slot every five days. Use future RULES only to choose a date,
        # never for estimating an arm's outcome or building input features.
        window=[by_day[t] for t in range(day,day+91,5)]
        counts=[r['completed'] for r in window]
        if any(type(v)!=int or v<0 for v in counts) or any(not r['population'] for r in window):
            continue
        if counts!=sorted(counts):
            raise ValueError('technology completion count regressed')
        domains={a[4+144] for a in moves}
        if anchors is None:
            if counts[6]==counts[0]:
                continue
            lead=next(i*5 for i,n in enumerate(counts) if n>counts[0])
        else:
            # Match whole domain sets without reading any intervention labels.
            # Here lead is distance to the reference date, not a completion.
            refs=[a for a in anchors if a['seed']==seed]
            if len(refs)!=1 or counts[-1]!=counts[0] or day==refs[0]['day']:
                continue
            if domains!={a[148] for a in refs[0]['actions'] if a[0]==4 and a[-1]==4096}:
                continue
            lead=abs(day-refs[0]['day'])
        candidates.append(dict(seed=seed,day=day,arms=len(actions),lead=lead,domains=len(domains)))
    return candidates


def choose(options,budget):
    selected=[]
    left=budget
    seen=set()
    for row in sorted(options,key=lambda r:(-r['domains'],r['lead'],r['arms'],r['seed'],r['day'])):
        if row['seed'] in seen or row['arms']+1>left:
            continue
        selected.append(row)
        left-=row['arms']+1
        seen.add(row['seed'])
    if not selected:
        raise ValueError('no complete MOVE comparison fits budget')
    return dict(process_budget=budget,planned_processes=budget-left,selected=selected)


def schedule(survey,original,models,budget,controls=None):
    data,_=verified_survey(survey,original,models)
    anchors=None
    source={}
    if controls is not None:
        ref=json.loads(controls.read_text(encoding='utf8'))
        if schedule(survey,original,models,ref['process_budget'])!=ref:
            raise ValueError('changed event registration')
        anchors=list(planned_jobs(controls,survey,data['build']).values())
        source=dict(controls_for=digest(controls))
    options=[]
    hashes={}
    for seed in data['seeds']:
        path=survey.parent/str(seed)/'survey.log'
        hashes[str(seed)]=digest(path)
        records=[json.loads(line[10:]) for line in path.read_text(encoding='utf8',errors='replace').splitlines()
                 if line.startswith('AI_SURVEY=')]
        expected=[p for p in data['packets'] if p['seed']==seed]
        options.extend(opportunities(seed,data['days'],records,expected,anchors))
    return dict(build=data['build'],survey_sha256=digest(survey),original=lineage(original),
                training_only=True,release_authorized=False,logs=hashes,eligible=len(options),
                **source,**choose(options,budget))


def verify_parent(before,current,manifest,expected_hash):
    added=manifest['added']
    if (manifest['plan_sha256']!=expected_hash or manifest['original']!=before or not added
            or before.keys() & added.keys() or {**before,**added}!=current
            or manifest['release_authorized'] is not False):
        raise ValueError('control parent differs from registered events')


def freeze(survey,original,models,plan,extra,out,controls=None,after=None):
    spec=json.loads(plan.read_text(encoding='utf8'))
    if out.exists() or schedule(survey,original,models,spec['process_budget'],controls)!=spec:
        raise ValueError('existing output or changed MOVE registration')
    jobs=planned_jobs(plan,survey,spec['build'])
    initial={(g.seed,g.day) for g in dataset(original)['train']}
    if (controls is None)!=(after is None):
        raise ValueError('controls require both event plan and frozen event dataset')
    if controls is not None:
        parent,weights=after
        manifest=json.loads((parent/'extension.json').read_text(encoding='utf8'))
        verify_parent(spec['original'],lineage(parent),manifest,spec['controls_for'])
        events=planned_jobs(controls,survey,spec['build'])
        if events.keys() & jobs.keys():
            raise ValueError('control date overlaps event')
        recheck_windows(survey,parent,events)
        initial.update(events)
        original,models=parent,weights
    extend(survey,plan,original,models,extra,out,spec,jobs,initial)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ('survey','original','models','plan'):
        parser.add_argument(name,type=Path)
    parser.add_argument('--controls',type=Path,help='match domains of this pre-registered event plan on stable RULES windows')
    parser.add_argument('--after',nargs=2,type=Path,metavar=('EVENT_DATA','EVENT_MODELS'))
    mode=parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--budget',type=int)
    mode.add_argument('--freeze',nargs=2,type=Path,metavar=('EXTRA','OUT'))
    args=parser.parse_args()
    if args.after and not args.freeze:
        parser.error('--after applies to freezing controls only')
    if args.freeze:
        freeze(args.survey,args.original,args.models,args.plan,*args.freeze,controls=args.controls,after=args.after)
    elif args.plan.exists():
        parser.error('use a new registration path')
    else:
        atomic(args.plan,schedule(args.survey,args.original,args.models,args.budget,args.controls))