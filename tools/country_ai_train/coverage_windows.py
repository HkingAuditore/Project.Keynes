"""Training-only selection of additional complete cross-world policy branches."""
import argparse
import json
from pathlib import Path
import numpy as np
from collect import atomic, digest, split, target_slot
import economy_windows


def choose(anchors, days, packets, budget):
    seeds = [r['seed'] for r in anchors]
    if (len(seeds)<4 or seeds!=sorted(set(seeds)) or any(split(s)!='train' for s in seeds)
            or type(budget) is not int or budget<=0):
        raise ValueError('invalid training anchors or branch budget')
    keys = [(r['seed'],r['day']) for r in anchors]
    pool = {}
    seen = set()
    for r in packets:
        key = r['seed'],r['day']
        if key in seen or key[0] not in seeds:
            raise ValueError('duplicate or unexpected survey input')
        seen.add(key)
        if 365<key[1]<=days-90 and {2,3,4}.issubset(a[0] for a in r['actions']):
            pool[key] = r['actions']
    if not set(keys)<=pool.keys():
        raise ValueError('missing original decisions')
    order = keys + sorted(pool.keys()-set(keys))
    sides = []
    for key in order:
        x = np.asarray([a[4:] for a in pool[key]],dtype=np.int64)
        sides.append(np.r_[-x.min(0),x.max(0)])
    n = len(keys)
    sides = np.stack(sides)
    world = np.array([s for s,_ in order])
    allowed = (world[:,None]!=world[:n]) & (world[:,None]!=np.roll(world[:n],-1))
    # Min/max can only be witnessed by rows used to fit this fold. In
    # particular exclude every date of the rotating early-stopping world.
    initial = np.where(allowed[:n,:,None],sides[:n,None,:],-32769).max(0)
    target,col = np.nonzero(initial<sides[:n])
    if not len(col):
        raise ValueError('already covered')
    hits = allowed[:,target] & (sides[:,col]>=sides[target,col])
    costs = np.array([1+len(pool[k]) for k in order])
    def missing(ids):
        return ~hits[ids].any(0)
    def quality(ids):
        absent = missing(ids)
        return n-len(set(target[absent])), -int(absent.sum()), -int(costs[ids].sum())
    def extend(ids):
        left = budget - costs[ids].sum()
        best, score = ids, quality(ids)
        for i in range(n,len(order)):
            if costs[i]>left or i in ids:
                continue
            trial = sorted([*ids,i])
            value = quality(trial)
            if value>score:
                best, score = trial, value
        return best
    ids = []
    while (more:=extend(ids))!=ids:
        ids = more
    if not ids:
        raise ValueError('no useful complete window fits')
    # Deterministic single swaps; strict improvements only.
    for _ in range(2*len(ids)):
        best = max([ids]+[extend([j for j in ids if j!=i]) for i in ids],key=quality)
        if best==ids:
            break
        ids = best
    selected = [dict(seed=order[i][0],day=order[i][1],slot=target_slot(order[i][1]),
                     arms=int(costs[i]-1)) for i in ids]
    return dict(selected=selected,process_budget=budget,planned_processes=-quality(ids)[2],
                supported_before=quality([])[0],supported_after=quality(ids)[0],
                missing_sides_before=len(col),missing_sides_after=-quality(ids)[1],
                remaining_worlds=sorted({seeds[i] for i in target[missing(ids)]}))


def register(root, sha, budget):
    scan, plan = root/'survey.json',root/'plan.json'
    base = economy_windows.register(scan)
    if digest(plan)!=sha or json.loads(plan.read_bytes())!=base:
        raise ValueError('different anchor plan')
    data = json.loads(scan.read_bytes())
    if digest(scan)!=base['survey_sha256']:
        raise ValueError('changed survey')
    jobs = choose(base['selected'],data['days'],data['packets'],budget)
    return dict(**jobs, anchor_sha=sha, build=base['build'], revision=base['revision'],
                survey_sha256=base['survey_sha256'], training_only=True, release_authorized=False)


def augment(groups, extra, held):
    from land_network import partition
    training, stopping, excluded = partition(groups,held)
    if not economy_windows.validate(extra) <= {g.seed for g in groups}:
        raise ValueError('extra windows outside original worlds')
    if {(g.seed,g.day) for g in groups} & {(g.seed,g.day) for g in extra}:
        raise ValueError('repeated anchor window')
    allowed = {g.seed for g in training}
    expanded = training + [g for g in extra if g.seed in allowed]
    return sorted(expanded,key=lambda g:(g.seed,g.day)), stopping, excluded


def load(root, extension, sha, table):
    plan = extension/'plan.json'
    spec = json.loads(plan.read_bytes())
    if digest(plan)!=sha or register(root,spec['anchor_sha'],spec['process_budget'])!=spec:
        raise ValueError('changed coverage selection or base survey')
    groups, profiles, anchors = economy_windows.load(root,spec['anchor_sha'],table)
    extra, _, additions = economy_windows.verified_groups(root/'survey.json',plan,extension/'branches',sha,spec,table)
    if anchors.keys() & additions.keys():
        raise ValueError('duplicate capture')
    return groups, profiles, dict(original=anchors,added=additions), extra


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('root',type=Path)
    cli.add_argument('sha',type=str.lower)
    cli.add_argument('budget',type=int)
    cli.add_argument('out',type=Path)
    args=cli.parse_args()
    if args.out.exists():
        cli.error('fresh plan required')
    atomic(args.out,register(args.root,args.sha,args.budget))
    print(digest(args.out))
