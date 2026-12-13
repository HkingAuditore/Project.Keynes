"""Check materialized sampling coverage without using survey rows to fit PKML bounds."""
import argparse
import json
from pathlib import Path
import numpy as np
from audit import check_lineage, decode
from collect import atomic, digest, planned_jobs
from sample_plan import coverage, limits, schedule
from train import dataset


def check_training_bounds(jobs,groups,models):
    if {(g.seed,g.day) for g in groups}!=jobs.keys() or not jobs or len(groups)!=len(jobs):
        raise ValueError('incomplete or extra training groups')
    for group in groups:
        packet=jobs[group.seed,group.day]
        rows=[[*target,0,*x.tolist()] for target,x in zip(group.targets,group.x)]
        if packet['baseline']!=group.baseline or rows!=packet['actions']:
            raise ValueError('training data differs from survey')
    x=np.concatenate([g.x for g in groups])
    bounds=np.stack([x.min(0),x.max(0)])
    for name in ('linear','tiny','small'):
        if not np.array_equal(models[name],bounds):
            raise ValueError(f'{name}: support is not the exact training range')
    return bounds


def report(survey,plan,reference,directory,models):
    data=json.loads(survey.read_text(encoding='utf8'))
    spec=json.loads(plan.read_text(encoding='utf8'))
    jobs=planned_jobs(plan,survey,data['build'])
    old=decode(reference.read_bytes())[1]
    result=schedule(data['packets'],spec['process_budget'],old)
    if spec['reference_sha256']!=digest(reference) or any(spec[k]!=v for k,v in result.items()):
        raise ValueError('sampling decision or reference changed')
    check_lineage(directory,models)
    for path in directory.glob('*/group.json'):
        if not json.loads(path.read_text(encoding='utf8'))['build'].startswith(data['build']+':'):
            raise ValueError('different data revision')
    train=dataset(directory)['train']
    ranges={name:decode((models/(name+'.pkml')).read_bytes())[1] for name in ('linear','tiny','small')}
    bounds=check_training_bounds(jobs,train,ranges)
    selected={seed for seed,day in jobs}
    rows=[p for p in data['packets'] if len(p['actions'])>1 and (p['seed'],p['day']) not in jobs]
    def compare(items):
        if not items:
            return None
        lo,hi=limits(items)
        return dict(reference=coverage(lo,hi,old),trained=coverage(lo,hi,bounds))
    remaining=compare(rows)
    if remaining and remaining['trained']!=result['projected_unselected_choices']:
        raise ValueError('projected coverage mismatch')
    return dict(release_authorized=False,training_only=True,matched_groups=len(jobs),
                unselected_choices=remaining,unselected_worlds=compare([p for p in rows if p['seed'] not in selected]),
                by_seed={s:compare([p for p in rows if p['seed']==s]) for s in sorted({p['seed'] for p in rows})})


if __name__=='__main__':
    p=argparse.ArgumentParser()
    for key in ('survey','plan','reference','groups','models','out'):
        p.add_argument(key,type=Path)
    args=p.parse_args()
    atomic(args.out,report(args.survey,args.plan,args.reference,args.groups,args.models))
