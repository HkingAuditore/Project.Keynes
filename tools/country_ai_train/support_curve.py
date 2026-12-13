"""How many decision packets can other training worlds cover, even at unlimited budget?"""
import argparse
from pathlib import Path
import numpy as np
from collect import atomic, digest
from coverage_extension import choose, verified_survey
from sample_plan import coverage, limits


def curve(items, days, bounds, budgets, *, exchange=False):
    seeds = sorted({p['seed'] for p in items})
    if (len(seeds)<(3 if exchange else 2) or not budgets or budgets != sorted(set(budgets)) or
            any(type(b) is not int or b<3 for b in budgets) or bounds.shape != (2,160) or
            not (bounds[0]<=bounds[1]).all()):
        raise ValueError('need multiple training worlds, valid bounds and increasing budgets')
    lo,hi = limits(items)
    index = {(p['seed'],p['day']):i for i,p in enumerate(items)}
    cost = np.array([1+len(p['actions']) for p in items])
    valid = (cost>2) & np.array([p['day']+90<=days for p in items])
    world = np.array([p['seed'] for p in items])
    uncovered = ((lo<bounds[0])|(hi>bounds[1])).any(axis=1)
    folds = []
    for seed in seeds:
        probe = valid & (world==seed)
        train = valid & (world!=seed)
        if not probe.any() or not train.any():
            raise ValueError('no complete choice window for a training world')
        def measure(ids):
            box = bounds if not len(ids) else (np.minimum(bounds[0],lo[ids].min(0)),
                                              np.maximum(bounds[1],hi[ids].max(0)))
            return coverage(lo[probe],hi[probe],box)
        pool = np.flatnonzero(train)
        points = []
        for budget in budgets:
            selected = []
            if (train & uncovered & (cost<=budget)).any():
                selected = choose([items[i] for i in pool],days,bounds,budget,exchange=exchange)['selected']
            ids = [index[p['seed'],p['day']] for p in selected]
            points.append(dict(budget=budget,spent=int(cost[ids].sum()),selected=selected,
                               projected=measure(ids)))
        folds.append(dict(probe=seed,before=measure([]),ceiling=measure(pool),points=points))
    return dict(training_only=True,projected_only=True,release_authorized=False,folds=folds,
                strategy='exchange1' if exchange else 'greedy')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('survey','original','models','out'):
        parser.add_argument(name,type=Path)
    parser.add_argument('--budgets',type=int,nargs='+',required=True)
    parser.add_argument('--exchange',action='store_true',help='exclude probe world from all exchange decisions')
    args = parser.parse_args()
    def hashes():
        return dict(survey=digest(args.survey),model=digest(args.models/'tiny.pkml'),
                    report=digest(args.models/'report.json'))
    initial = hashes()
    data,bounds = verified_survey(args.survey,args.original,args.models)
    result = curve(data['packets'],data['days'],bounds,args.budgets,exchange=args.exchange)
    if hashes()!=initial:
        raise ValueError('changed inputs during support projection')
    atomic(args.out,dict(input_sha256=initial,**result))