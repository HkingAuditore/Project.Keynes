"""Out-of-world ranking diagnostics. Only training seeds enter these folds."""
import argparse
from pathlib import Path
import numpy as np
from collect import atomic, split
from feature_spec import Q
from scoring import policy_score
from train import (HoldRelative, DIMS, batch, calibration_margin, dataset, infer, lineage, masked_ridge, metrics,
                   quantize, rule_indices, select_mlp, utility)


def folds(groups, *, exhaustive=False):
    seeds = sorted({g.seed for g in groups})
    if (len(seeds) < 3 or any(split(s) != 'train' for s in seeds)
            or len({(g.seed, g.day) for g in groups}) != len(groups)):
        raise ValueError('require unique windows from at least three training worlds')
    for i, seed in enumerate(seeds):
        stops = [s for s in seeds if s != seed] if exhaustive else [seeds[(i+1) % len(seeds)]]
        for stop in stops:
            yield ([g for g in groups if g.seed not in (seed, stop)],
                   [g for g in groups if g.seed == stop], [g for g in groups if g.seed == seed])


def summarize(items):
    result = {}
    for key in items[0]:
        valid = [item[key] for item in items if item[key] is not None]
        result[key] = float(np.mean(valid)) if valid else None
    return result


def pure_moves(group):
    # Match hold on food, budget, taxes, research weights and territory.
    # The queue encoding includes the target domain, so compare no target IDs.
    x=group.x
    return ((np.asarray(group.kinds)==4) & (x[:,159]==Q) & (x[:,137]==512)
            & (x[:,120:129]==x[0,120:129]).all(1) & (x[:,138:143]==x[0,138:143]).all(1))


def move_errors(actual,estimated):
    result={}
    for j,days in enumerate((30,90)):
        y=np.asarray(actual)[:,j]
        pred=np.asarray(estimated)[:,j]
        events=np.isfinite(y) & (y!=0)
        unchanged=y==0
        errors=abs(y-pred)
        prefix=f'move{days}_'
        for key,mask,value in [('event_mae',events,errors),('unchanged_mae',unchanged,errors),
                               ('direction',events,(pred*y>0)&(abs(pred)>=.5)),
                               ('false_positive',unchanged,abs(pred)>=.5)]:
            result[prefix+key]=float(value[mask].mean()) if mask.any() else None
    return result


def evaluate(probe, predict):
    stats = metrics(probe, predict)
    del stats['groups']
    actual, estimated = [], []
    holds, alternatives = [], []
    land, land_estimates = [], []
    moves, move_estimates = [], []
    for g in probe:
        # Measure 90-day completion effects on alternatives to hold only.
        actual.extend(g.y[1:, 28])
        pred = predict(g.x)
        estimated.extend(pred[1:, 28])
        take=pure_moves(g)
        # Compare both predictions to hold, even for non-relative models.
        moves.append((g.y[take]-g.y[0])[:,[12,28]])
        move_estimates.append((pred[take]-pred[0])[:,[12,28]])
        columns = [14,15,30,31]
        land.extend(g.y[1:,columns].ravel())
        land_estimates.extend(pred[1:,columns].ravel())
        holds.append(float(np.nanmean(abs(pred[0]-g.y[0]))))
        alternatives.append(float(np.nanmean(abs(pred[1:]-g.y[1:]))))
    stats.update(hold_mae=float(np.mean(holds)),alternative_mae=float(np.mean(alternatives)))
    stats.update(move_errors(np.concatenate(moves),np.concatenate(move_estimates)))
    y = np.asarray(actual)
    errors = abs(y - estimated)
    for label, mask in [('event', y != 0), ('unchanged', y == 0)]:
        mask &= np.isfinite(y)
        stats[label+'_mae'] = float(errors[mask].mean()) if mask.any() else None
    truth = np.asarray(land)
    for label, mask in [('land_event',truth!=0),('land_unchanged',truth==0)]:
        mask &= np.isfinite(truth)
        stats[label+'_mae'] = float(abs(truth-land_estimates)[mask].mean()) if mask.any() else None
    return stats


def gated(probe, q, bounds, stop, ref=None):
    # Default weights only: these are not the runtime personality biases.
    vx, vy, mask = stop
    err = abs(infer(q, vx*Q, ref)/Q - vy)*mask
    margin = calibration_margin(err)
    lo, hi = bounds
    switched = wins = losses = 0
    gains = []
    for g in probe:
        if not ((g.x >= lo) & (g.x <= hi)).all():
            gains.append(0.)
            continue
        scores = [policy_score(row, (25, 20, 15, 15, 15, 10)) for row in infer(q, g.x)]
        best = min(range(len(scores)), key=lambda i: (-scores[i], *g.targets[i]))
        if scores[best] - scores[g.baseline] <= margin:
            gains.append(0.)
            continue
        switched += 1
        values = utility(g.y)
        gain = float(values[best] - values[g.baseline])
        gains.append(gain)
        wins += gain > 0
        losses += gain < 0
    return dict(margin=margin, switched=switched, wins=wins, losses=losses,
                realized_gain=float(np.mean(gains)))


def run(directory, *, exhaustive=False, all_pairs=False, contrast=False, factored=False, move_paths=False, food_paths=False):
    factored = factored or move_paths or food_paths
    initial = lineage(directory)
    groups = dataset(directory)['train']
    paths = training_paths(directory)
    if len(paths) != len(groups):
        raise ValueError('training path mismatch')
    results = []
    for train, stop, probe in folds(groups, exhaustive=exhaustive):
        t, v = batch(train), batch(stop)
        lo, hi = t[0].min(0)*Q, t[0].max(0)*Q
        supported = sum(int(((g.x >= lo) & (g.x <= hi)).all()) for g in probe)
        scores = {'zero': evaluate(probe, lambda x: np.zeros((len(x), 32)))}
        linear = quantize([(masked_ridge(*t), np.zeros(32))])
        scores['linear'] = evaluate(probe, lambda x: infer(linear, x)/Q)
        gates = {'linear': gated(probe, linear, (lo, hi), v)}
        selected = {}
        for name, dims in DIMS.items():
            variants = [('', {}), ('_robust', dict(robust=True))]
            if all_pairs:
                variants.append(('_all_pairs',dict(all_pairs=True)))
            if contrast or factored:
                variants.append(('_contrast',dict(contrast=True,all_pairs=all_pairs)))
                variants.append(('_robust_contrast',dict(contrast=True,robust=True)))
            if factored:
                variants.append(('_robust_factored',dict(robust=True,factored=True)))
            if move_paths:
                variants.append(('_robust_move_paths',dict(robust=True,move_paths=True)))
            if food_paths:
                variants.append(('_robust_food_paths',dict(robust=True,food_paths=True,move_paths=move_paths)))
            for suffix, kwargs in variants:
                q, choice = select_mlp(dims, t, v, rule_indices(train), rule_indices(stop), **kwargs)
                label = name + suffix
                scores[label] = evaluate(probe, lambda x: infer(q, x)/Q)
                selected[label] = choice['selected']
                gates[label] = gated(probe, q, (lo, hi), v, rule_indices(stop))
                # This ablation is diagnostic only. Translation alone should not
                # improve unrounded rankings unless the output range saturates.
                if contrast and not suffix:
                    centered = HoldRelative(q)
                    scores[name+'_centered_only'] = evaluate(probe,lambda x: infer(centered,x)/Q)
        regret = [utility(g.y).max()-utility(g.y)[g.baseline] for g in probe]
        results.append(dict(probe=probe[0].seed, stop=stop[0].seed, train=sorted({g.seed for g in train}),
                            groups=len(probe), supported=supported, scores=scores, gates=gates, selected=selected,
                            rules_regret=float(np.mean(regret))))
    if lineage(directory) != initial:
        raise ValueError('training data changed during cross-validation')
    # Average the stop choices within each probe first; never overweight a
    # world just because it has more arms or more informative stop runs.
    means = {}
    for key in results[0]['scores']:
        means[key] = summarize([summarize([r['scores'][key] for r in results if r['probe'] == s])
                                for s in sorted({r['probe'] for r in results})])
    totals = {k: {field: sum(r['gates'][k][field] for r in results)
                  for field in ('switched', 'wins', 'losses')} for k in results[0]['gates']}
    return dict(training_only=True, release_authorized=False, forced_ranking=True,
                unique_groups=len(groups), evaluations=sum(r['groups'] for r in results),
                supported=sum(r['supported'] for r in results), gated_counts=totals,
                exhaustive=exhaustive, gated_default_weights=True,
                train_sha256={k:v for k,v in initial.items() if k in paths},
                folds=results, rules_regret=float(np.mean([r['rules_regret'] for r in results])),
                world_mean=means)


def training_paths(directory):
    import json
    return {p.parent.name for p in directory.glob('*/group.json')
            if split(json.loads(p.read_text(encoding='utf8'))['seed']) == 'train'}


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('directory', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--exhaustive', action='store_true')
    parser.add_argument('--all-pairs',action='store_true')
    parser.add_argument('--contrast',action='store_true')
    parser.add_argument('--factored',action='store_true')
    parser.add_argument('--move-paths',action='store_true')
    parser.add_argument('--food-paths',action='store_true')
    args = parser.parse_args()
    atomic(args.out, run(args.directory, exhaustive=args.exhaustive,all_pairs=args.all_pairs,contrast=args.contrast,factored=args.factored,move_paths=args.move_paths,food_paths=args.food_paths))