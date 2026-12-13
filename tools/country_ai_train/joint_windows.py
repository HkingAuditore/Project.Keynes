"""Sample matched fiscal alternatives near recorded RULES research completions."""
import argparse
import json
from pathlib import Path
from collect import atomic,digest,planned_jobs,split
from completion_data import extend
from coverage_extension import verified_survey
from train import dataset,lineage


def instruments(packet):
    actions = packet['actions']
    ref = actions[0]
    if (packet['baseline']!=0 or ref[0]!=0 or ref[124]!=-1228 or any(ref[126:129])
            or not any(a[0]==4 for a in actions)):
        return None
    def find(kind,col,value):
        ids = [i for i,a in enumerate(actions) if a[0]==kind and a[col]==value
               and a[1:col]==ref[1:col] and a[col+1:]==ref[col+1:]]
        if len(ids)>1:
            raise ValueError('ambiguous intervention')
        return ids[0] if ids else None
    business,food = find(2,128,-82),find(3,124,0)
    return None if business is None or food is None else dict(business=business,food=food)


def timeline(packet, rows, days):
    seed,day = packet['seed'],packet['day']
    if split(seed)!='train':
        raise ValueError('training seeds only')
    pair = instruments(packet)
    if pair is None or day+90>days:
        return None
    times = list(range(day,day+91,5))
    if any(d not in rows for d in times):
        raise ValueError('missing research observation')
    baseline = rows[day]
    counts = [rows[d]['completed'] for d in times]
    if (any(rows[d]['handle']!=baseline['handle'] or rows[d]['slot']!=baseline['slot'] for d in times)
            or any(type(n)!=int or n<0 for n in counts) or counts!=sorted(counts)):
        raise ValueError('inconsistent research timeline')
    if any(rows[d]['population']<=0 for d in times) or counts[0]==counts[-1]:
        return None
    first = next(d-day for d,n in zip(times,counts) if n>counts[0])
    return dict(seed=seed,day=day,arms=len(packet['actions']),first_observed=first,
                rules_counts=counts,**pair)


def select(options):
    selected = []
    # First two seek boundaries, last is a distinct intermediate control.
    # Use no treated-branch labels. Horizon times are observation dates.
    for target in (90,30,60):
        eligible = [p for p in options if all(r['seed']!=p['seed'] for r in selected)]
        if not eligible:
            raise ValueError('need three eligible training worlds')
        chosen = min(eligible,key=lambda p:(abs(p['first_observed']-target),p['seed'],p['day']))
        selected.append(dict(chosen,target=target))
    return selected


def design(survey,original,models):
    data,_ = verified_survey(survey,original,models)
    options,logs = [],{}
    for seed in data['seeds']:
        path = survey.parent/str(seed)/'survey.log'
        logs[str(seed)] = digest(path)
        records = [json.loads(line[10:]) for line in path.read_text(encoding='utf8',errors='replace').splitlines()
                   if line.startswith('AI_SURVEY=')]
        rows = {r['day']:r for r in records if r['day']>1}
        for packet in data['packets']:
            if packet['seed']==seed:
                window = timeline(packet,rows,data['days'])
                if window:
                    options.append(window)
    selected = select(options)
    cost = sum(p['arms']+1 for p in selected)
    return dict(strategy='joint_windows_v1',original=lineage(original),parent=digest(models/'report.json'),
                build=data['build'],survey_sha256=digest(survey),logs=logs,selected=selected,
                eligible=len(options),planned_processes=cost,process_budget=cost,release_authorized=False)


def freeze(survey,original,models,path,extra,out,expected):
    spec = json.loads(path.read_bytes())
    if digest(path)!=expected or spec!=design(survey,original,models):
        raise ValueError('changed joint registration')
    jobs = planned_jobs(path,survey,spec['build'])
    initial = {(g.seed,g.day) for g in dataset(original)['train']}
    extend(survey,path,original,models,extra,out,spec,jobs,initial)


if __name__=='__main__':
    parser = argparse.ArgumentParser()
    for k in ('survey','original','models','plan'):
        parser.add_argument(k,type=Path)
    parser.add_argument('--freeze',nargs=3,metavar=('BRANCHES','OUT','SHA'))
    args = parser.parse_args()
    inputs = args.survey,args.original,args.models
    if args.freeze:
        extra,out,sha = args.freeze
        freeze(*inputs,args.plan,Path(extra),Path(out),sha)
    else:
        if args.plan.exists():
            parser.error('use a new registration path')
        atomic(args.plan,design(*inputs))
        print(digest(args.plan))