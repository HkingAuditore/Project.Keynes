"""Reconstruct a pre-registered validation panel from live counterfactuals."""
from pathlib import Path
import json
import sys
import numpy as np
from collect import atomic,digest
from feature_spec import NAMES,Q
from food_context import decode,infer
from lane_head import OUTPUT,check
from lane_train import completion_metrics
from late_train import profiles,measure,summary
from progress_panel import lock,selection,DOMAIN
from stable_train import verify
from train import lineage,paired_groups


def verify_reference(packet,group,records,days):
    if any(group[k]!=packet[k] for k in ('seed','day','baseline','actions')):
        raise ValueError('restored candidate list differs from first eligible observation')
    day = packet['day']
    expected = [d for d in (day,day+30,day+90) if d<=days]
    rows = [r for r in records if r['day'] in expected]
    if ([r['day'] for r in rows]!=expected or len(group['window'])!=3 or
            any(dict(r,trace='')!=group['window'][i] for i,r in enumerate(rows))):
        raise ValueError('uninterrupted RULES history drift')
    return expected

def evidence(root,spec):
    plan = selection(root,spec)
    if plan!=json.loads((root/'selection.json').read_bytes()):
        raise ValueError('changed first-hit selection')
    extra = root/'validation'
    wanted = {f"{r['seed']}-{r['day']}":r for r in plan['selected']}
    proof = lineage(extra)
    if (not wanted or set(wanted)!=set(proof) or set(wanted)!={d.name for d in extra.iterdir() if d.is_dir()}
            or any(not (extra/k/'.ai-experiment').is_file() for k in wanted)):
        raise ValueError('expected every registered live window')
    parts = paired_groups(extra)
    groups = parts['validation']
    if parts['train'] or parts['test'] or len(groups)!=len(wanted):
        raise ValueError('invalid validation split')
    references = {}
    for key,packet in wanted.items():
        group = json.loads((extra/key/'group.json').read_bytes())
        if group['build']!=spec['build']:
            raise ValueError('different capture revision')
        text = (root/'scan'/str(packet['seed'])/'survey.log').read_text(encoding='utf8',errors='replace')
        rows = [json.loads(l[10:]) for l in text.splitlines() if l.startswith('AI_SURVEY=')]
        if any(r['commands_rejected'] for r in rows):
            raise ValueError('rejected control command')
        references[key] = verify_reference(packet,group,rows,spec['days'])
    return groups,dict(groups=proof,selected_days=references,missing=plan['missing'],
                       logs=plan['logs'],protocol=plan['protocol'],selection=digest(root/'selection.json'))


def evaluate(root,sha,models,project,prior):
    spec = lock(root,sha,models,project)
    training = json.loads((models/'report.json').read_bytes())
    parent = verify(prior,training['parent'])
    groups,proof = evidence(root,spec)
    table = profiles(groups,root/'validation',parent['table'])
    result = dict(validation_only=True,release_authorized=False,**proof,models={},
                  audit_sha=digest(Path(__file__)),model_hashes=spec['models'])
    for name in spec['models']:
        model = decode((models/(name+'.pkml')).read_bytes())
        before = model[0] if name=='linear' else decode((prior/(name+'_stable.pkml')).read_bytes())[0]
        cases,controls = [],[]
        for g in groups:
            if name!='linear':
                check(before,model[0],g.x,DOMAIN)
            profile = table[g.seed,g.day]
            r = measure(g,model,profile)
            controls.append(measure(g,(before,*model[1:]),profile))
            moves = np.flatnonzero(g.x[:,159]==Q)
            if not np.isfinite(g.y[:,[12,OUTPUT]]).all():
                raise ValueError('missing completion outcomes')
            r.update(moves=moves.tolist(),progress=g.x[0,80:84].tolist(),
                     move_domains=(g.x[moves,144]//1024-1).tolist(),
                     completion30=(g.y[:,12]*Q).tolist(),completion90=(g.y[:,OUTPUT]*Q).tolist(),
                     predicted90=infer(model[0],g.x)[:,OUTPUT].tolist(),
                     parent90=infer(before,g.x)[:,OUTPUT].tolist(),
                     unsupported_features=[NAMES[i] for i in r['outside']])
            cases.append(r)
        result['models'][name] = dict(cases=cases,controls=controls,summary=summary(cases,True),
            control_summary=summary(controls,True),completion=completion_metrics(cases))
    if (lock(root,sha,models,project)!=spec or verify(prior,training['parent'])!=parent
            or evidence(root,spec)[1]!=proof):
        raise ValueError('changed evidence during evaluation')
    return result


if __name__=='__main__':
    root,sha,models,project,prior = sys.argv[1:]
    atomic(Path(root)/'evaluation.json',evaluate(Path(root),sha,Path(models),Path(project),Path(prior)))
