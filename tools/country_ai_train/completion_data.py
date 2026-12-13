"""Freeze the original split plus complete, replay-verified training interventions."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from audit import check_lineage
from collect import atomic, digest, planned_jobs, split
from completion_plan import schedule
from train import dataset, lineage, paired_groups


def verify_rows(group,packet,rows):
    if (group['actions']!=packet['actions'] or group['baseline']!=packet['baseline'] or
            group['seed']!=packet['seed'] or group['day']!=packet['day'] or split(group['seed'])!='train'):
        raise ValueError('event packet mismatch')
    baseline=group['arms'][group['baseline']]
    if len(baseline)!=3 or len(rows)!=3:
        raise ValueError('incomplete observation window')
    for restored,continuous in zip(baseline,rows):
        if dict(restored,trace='')!=dict(continuous,trace=''):
            raise ValueError('restored baseline differs from continuous RULES survey')
    return [[arm[j]['completed']-baseline[j]['completed'] for j in (1,2)] for arm in group['arms']]


def freeze(survey,base,plan,original,models,extra,out):
    if out.exists():
        raise ValueError('choose a fresh dataset directory')
    spec=json.loads(plan.read_text(encoding='utf8'))
    if schedule(survey,base,spec['process_budget'])!=spec:
        raise ValueError('event plan or source log changed')
    jobs=planned_jobs(plan,survey,spec['build'])
    initial=planned_jobs(base,survey,spec['build'])
    extend(survey, plan, original, models, extra, out, spec, jobs, initial.keys())


def extend(survey, plan, original, models, extra, out, spec, jobs, initial):
    before,added=lineage(original),lineage(extra)
    check_lineage(original,models)
    first=dataset(original)['train']
    if {(g.seed,g.day) for g in first}!=initial:
        raise ValueError('original groups differ from sampling plan')
    if (not added or any(not (extra/name/'.ai-experiment').is_file() for name in added)
            or any(extra.glob('*/no_choice.json'))):
        raise ValueError('expected complete live training interventions')
    parts=paired_groups(extra)
    if (parts['validation'] or parts['test'] or before.keys() & added.keys() or
            {(g.seed,g.day) for g in parts['train']}!=jobs.keys()):
        raise ValueError('missing, overlapping or non-training event groups')
    effects=[]
    for src in sorted(extra.glob('*/group.json')):
        group=json.loads(src.read_text(encoding='utf8'))
        seed,day=group['seed'],group['day']
        if not group['build'].startswith(spec['build']+':') or digest(src.parent/'manual_3.pksv')!=group['hash']:
            raise ValueError('event snapshot or revision changed')
        log=survey.parent/str(seed)/'survey.log'
        records=[json.loads(l[10:]) for l in log.read_text(encoding='utf8',errors='replace').splitlines()
                 if l.startswith('AI_SURVEY=')]
        deltas=verify_rows(group,jobs[seed,day],[r for r in records if r['day'] in (day,day+30,day+90)])
        event=dict(seed=seed,day=day,delta_completed_vs_rules=deltas,
                   kinds=[a[0] for a in group['actions']])
        if any(a[2]>=0 for a in group['actions']):
            event.update(land_effects(group))
        effects.append(event)
    if json.loads(plan.read_text(encoding='utf8'))!=spec or digest(survey)!=spec['survey_sha256']:
        raise ValueError('plan or survey changed during freeze')
    out.parent.mkdir(parents=True,exist_ok=True)
    with TemporaryDirectory(dir=out.parent) as temp:
        destination=Path(temp)/'combined'
        for root in (original,extra):
            for src in root.glob('*/group.json'):
                target=destination/src.parent.name/'group.json'
                target.parent.mkdir(parents=True,exist_ok=False)
                target.write_bytes(src.read_bytes())
        if lineage(destination)!={**before,**added}:
            raise ValueError('groups changed during freeze')
        dataset(destination) # Enforce one build and unique (seed,day) across the union.
        atomic(destination/'extension.json',dict(plan_sha256=digest(plan),original=before,added=added,
               events=sorted(effects,key=lambda r:r['seed']),release_authorized=False))
        destination.rename(out)


def land_effects(group):
    arms = group['arms']
    baseline = arms[group['baseline']]
    return dict(targets=[row[2] for row in group['actions']],
                **{key+'_vs_rules': [[arm[t][key]-baseline[t][key] for t in (1,2)] for arm in arms]
                   for key in ('territory', 'colonize_started', 'colonize_failures')})


if __name__=='__main__':
    p=argparse.ArgumentParser()
    for field in ('survey','base','plan','original','models','extra','out'):
        p.add_argument(field,type=Path)
    freeze(**vars(p.parse_args()))
