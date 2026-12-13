"""Land-only ranking, distinct from the live decision among whole packages."""
import json
import sys
from pathlib import Path
import numpy as np
from collect import atomic,digest,planned_jobs
from completion_data import verify_rows
from feature_spec import NAMES,Q
from food_context import decode,infer
from land_effects import window
from land_windows import report
from late_train import measure,profiles
from stable_train import verify
from train import lineage,paired_groups,utility


def rank(group,scores):
    detail = window(group)
    if not detail or len(scores)!=len(group.x) or not np.isfinite(scores).all():
        raise ValueError('expected one score per arm and real land observations')
    # Never count a target carried over by a subsidy, tax or research variant.
    ids = [r['action'] for r in detail['rows'] if r['same_package'] and r['cell']>=0]
    if len(ids)<2:
        raise ValueError('need at least two comparable targets')
    actual = utility(group.y[ids]*Q)
    pairs = []
    for i,a in enumerate(ids):
        for j in range(i):
            b = ids[j]
            sign = int(np.sign(actual[i]-actual[j]))
            if sign:
                pairs.append((1+sign*int(np.sign(scores[a]-scores[b])))/2)
    choice = min(ids,key=lambda i:(-scores[i],*group.targets[i]))
    return dict(targets=[dict(arm=i,cell=group.targets[i][2],reinforce=bool(group.x[i,139]),
                              score=scores[i],utility_q12=float(y)) for i,y in zip(ids,actual)],
                pairs=len(pairs),accuracy=float(np.mean(pairs)) if pairs else None,
                choice=choice,regret_q12=float(actual.max()-actual[ids.index(choice)]))


def load(root,sha):
    path,scan,extra = root/'plan.json',root/'survey.json',root/'branches'
    spec = json.loads(path.read_bytes())
    if digest(path)!=sha or report(scan,spec['process_budget'])!=spec:
        raise ValueError('changed training survey or selection')
    jobs = planned_jobs(path,scan,spec['build'])
    wanted = {f'{s}-{d}' for s,d in jobs}
    proof = lineage(extra)
    if (not jobs or set(proof)!=wanted or {f.name for f in extra.iterdir() if f.is_dir()}!=wanted
            or any(not (extra/k/'.ai-experiment').is_file() for k in wanted)):
        raise ValueError('incomplete land branch capture')
    parts = paired_groups(extra)
    groups = parts['train']
    if parts['validation'] or parts['test'] or {(g.seed,g.day) for g in groups}!=jobs.keys():
        raise ValueError('land training split mismatch')
    revision = json.loads(scan.read_bytes())['revision']
    logs = {}
    for g in groups:
        file = root/str(g.seed)/'survey.log'
        logs[str(g.seed)] = digest(file)
        rows = [json.loads(l[10:]) for l in file.read_text(encoding='utf8',errors='replace').splitlines()
                if l.startswith('AI_SURVEY=')]
        group = json.loads((extra/f'{g.seed}-{g.day}'/'group.json').read_bytes())
        if group['build']!=revision:
            raise ValueError('unmatched control driver')
        verify_rows(group,jobs[g.seed,g.day],[r for r in rows if r['day'] in (g.day,g.day+30,g.day+90)])
    return groups,dict(plan=sha,logs=logs,groups=proof,revision=revision)


def evaluate(root,sha,models,training_sha,prior):
    groups,proof = load(root,sha)
    manifest = models/'report.json'
    if digest(manifest)!=training_sha:
        raise ValueError('wrong frozen model family')
    run = json.loads(manifest.read_bytes())
    parent = verify(prior,run['parent'])
    table = profiles(groups,root/'branches',parent['table'])
    result = dict(**proof,report=training_sha,training_only=True,release_authorized=False,cases=[])
    for g in groups:
        case = dict(seed=g.seed,day=g.day,observed=window(g),models={})
        for key in ('linear','tiny','small'):
            path = models/(key+'.pkml')
            if digest(path)!=run['models'][key]['sha']:
                raise ValueError('frozen weights changed')
            model = decode(path.read_bytes())
            full = measure(g,model,table[g.seed,g.day])
            pred = infer(model[0],g.x)
            targets = rank(g,full['scores'])
            for t in targets['targets']:
                t['predicted_land_q12'] = pred[t['arm'],[14,15,30,31]].tolist()
            full['unsupported_features'] = [NAMES[i] for i in full['outside']]
            case['models'][key] = dict(full=full,land=targets)
        result['cases'].append(case)
    if (load(root,sha)[1]!=proof or digest(manifest)!=training_sha or verify(prior,run['parent'])!=parent
            or any(digest(models/(k+'.pkml'))!=v['sha'] for k,v in run['models'].items())):
        raise ValueError('changed land evidence')
    return result


if __name__=='__main__':
    path,sha,models,training,prior = sys.argv[1:]
    atomic(Path(path)/'rank.json',evaluate(Path(path),sha.lower(),Path(models),training.lower(),Path(prior)))