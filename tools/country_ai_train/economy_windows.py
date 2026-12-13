"""Precommit mixed-policy windows from verified training-only RULES surveys."""
import argparse
import hashlib
import json
from pathlib import Path
import numpy as np
from collect import atomic, digest, planned_jobs, split, target_slot
from coverage_extension import recheck_windows
from feature_spec import validate_packet
from late_train import profiles
from train import paired_groups, lineage
from packet_vectors import trajectory_inputs


def choose(seeds, days, packets):
    if (len(seeds)<4 or seeds != sorted(set(seeds)) or
            any(type(s) is not int or s<=0 or split(s)!='train' for s in seeds)):
        raise ValueError('need at least four ordered training worlds')
    options = {s:[] for s in seeds}
    seen = set()
    for p in packets:
        s,day,actions = p['seed'],p['day'],p['actions']
        if s not in options or (s,day) in seen:
            raise ValueError('unexpected or duplicate survey window')
        seen.add((s,day))
        if not 365 < day <= days-90 or not {2,3,4}.issubset({a[0] for a in actions}):
            continue
        options[s].append(dict(seed=s,day=day,slot=target_slot(day),arms=len(actions),
                               hunger=actions[0][8],baseline=p['baseline']))
    selected = []
    for i,s in enumerate(seeds):
        if not options[s]:
            raise ValueError('missing complete tax, food and research window')
        # Alternate high and low observed hunger. Only pre-command inputs may
        # influence this choice; same stress level prefers the earliest day.
        sign = -1 if i%2==0 else 1
        selected.append(dict(min(options[s], key=lambda r:(sign*r['hunger'],r['day'])),
                             stratum='high' if sign<0 else 'low'))
    return selected


def register(scan):
    _, proof = trajectory_inputs(scan)
    data = json.loads(scan.read_bytes())
    if digest(scan)!=proof['survey_sha256'] or not data['revision'].startswith(data['build']+':'):
        raise ValueError('source changed or revision mismatch')
    selected = choose(data['seeds'],data['days'],data['packets'])
    cost = sum(1+p['arms'] for p in selected)
    return dict(**proof, build=data['build'], revision=data['revision'], selected=selected,
                training_only=True, release_authorized=False, planned_processes=cost, process_budget=cost)


def validate(groups):
    if not groups or len({(g.seed,g.day) for g in groups}) != len(groups):
        raise ValueError('missing or repeated economy windows')
    for g in groups:
        validate_packet(g.x,g.targets)
        if (split(g.seed) != 'train' or g.day <= 365 or not {2,3,4}.issubset(g.kinds)
                or tuple(a[0] for a in g.targets) != g.kinds or g.kinds[0] != 0
                or g.y.shape != (len(g.x),32) or np.isinf(g.y).any()
                or not np.isfinite(g.y[:,[0,1,16,17]]).all() or np.nan_to_num(g.y[0]).any()):
            raise ValueError('invalid mixed-policy observations')
    return {g.seed for g in groups}


def load(root, sha, table):
    scan, plan, folder = root/'survey.json', root/'plan.json', root/'branches'
    raw = plan.read_bytes()
    if hashlib.sha256(raw).hexdigest()!=sha:
        raise ValueError('unexpected economy plan')
    spec = json.loads(raw)
    if register(scan)!=spec:
        raise ValueError('economy plan no longer matches survey')
    return verified_groups(scan,plan,folder,sha,spec,table)


def verified_groups(scan,plan,folder,sha,spec,table):
    jobs = planned_jobs(plan,scan,spec['build'])
    names = {f'{s}-{d}' for s,d in jobs}
    before = lineage(folder)
    if (not jobs or set(before)!=names or {p.name for p in folder.iterdir() if p.is_dir()}!=names
            or any(not (folder/k/'.ai-experiment').is_file() or
                   json.loads((folder/k/'group.json').read_bytes())['build']!=spec['revision'] for k in names)):
        raise ValueError('incomplete or mixed economy capture')
    parts = paired_groups(folder)
    groups = parts['train']
    if parts['validation'] or parts['test'] or {(g.seed,g.day) for g in groups}!=jobs.keys():
        raise ValueError('unexpected split or windows')
    validate(groups)
    recheck_windows(scan,folder,jobs)
    weights = profiles(groups,folder,table)
    if digest(plan)!=sha or digest(scan)!=spec['survey_sha256'] or before!=lineage(folder):
        raise ValueError('capture changed during verification')
    return groups, weights, before


if __name__ == '__main__':
    cli = argparse.ArgumentParser()
    cli.add_argument('scan',type=Path)
    cli.add_argument('plan',type=Path)
    args = cli.parse_args()
    if args.plan.exists():
        cli.error('new protocol required')
    atomic(args.plan, register(args.scan))
    print(digest(args.plan))
