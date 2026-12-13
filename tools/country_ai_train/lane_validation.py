"""Frozen research head vs same-support parent on pre-registered unseen worlds."""
import json
import sys
from pathlib import Path
import numpy as np
from collect import atomic,check_seeds,digest
from food_context import decode,infer
from lane_head import OUTPUT,check
from lane_train import completion_metrics
from late_train import measure,profiles,summary
from rank_panel import verified
from stable_train import verify
from train import Q,lineage


def locked(path,sha,models):
    if digest(path)!=sha:
        raise ValueError('changed validation registration')
    spec = json.loads(path.read_bytes())
    file = models/'report.json'
    if (spec['release_authorized'] is not False or spec['diagnostic_only'] is not True
            or digest(file)!=spec['report'] or set(spec['models'])!={'tiny','small','linear'}):
        raise ValueError('not a frozen diagnostic experiment')
    report = json.loads(file.read_bytes())
    check_seeds(spec['seeds'],spec['day'],{int(k.split('-')[0]) for k in report['groups']})
    if (report['revision']!=spec['training_revision'] or report['release_authorized'] is not False
            or any(digest(models/(key+'.pkml'))!=value or report['models'][key]['sha']!=value
                   for key,value in spec['models'].items())):
        raise ValueError('training revision or weights changed')
    return spec,report


def evaluate(root,sha,models,prior):
    path,extra = root/'validation.json',root/'validation'
    spec,report = locked(path,sha,models)
    parent = verify(prior,report['parent'])
    groups,proof = verified(extra,spec)
    table = profiles(groups,extra,parent['table'])
    result = dict(protocol=sha,groups=proof,validation_only=True,release_authorized=False,
                  no_choice=0,models={})  # verified refuses missing or hold-only groups
    for key in spec['models']:
        model = decode((models/(key+'.pkml')).read_bytes())
        control = model[0] if key=='linear' else decode((prior/(key+'_stable.pkml')).read_bytes())[0]
        cases,controls = [],[]
        for g in groups:
            profile = table[g.seed,g.day]
            if key!='linear':
                check(control,model[0],g.x,report['models'][key]['head']['domain'])
            r = measure(g,model,profile)
            controls.append(measure(g,(control,*model[1:]),profile))
            r.update(moves=np.flatnonzero(g.x[:,159]==Q).tolist(),
                     progress=g.x[0,80:84].tolist(),completion90=(g.y[:,OUTPUT]*Q).tolist(),
                     predicted90=infer(model[0],g.x)[:,OUTPUT].tolist(),
                     parent90=infer(control,g.x)[:,OUTPUT].tolist())
            cases.append(r)
        result['models'][key] = dict(cases=cases,summary=summary(cases,True),
            control_summary=summary(controls,True),completion=completion_metrics(cases))
    if (locked(path,sha,models)!=(spec,report) or lineage(extra)!=proof
            or verify(prior,report['parent'])!=parent):
        raise ValueError('validation evidence changed')
    return result


if __name__=='__main__':
    root,sha,models,prior = sys.argv[1:]
    atomic(Path(root)/'validation_report.json',evaluate(Path(root),sha,Path(models),Path(prior)))