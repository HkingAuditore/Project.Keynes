"""Offline supervised policy impact training. No runtime Python dependencies."""
import argparse
from typing import NamedTuple
import json
from pathlib import Path
import struct
import numpy as np
from research_views import check_series
from channels import action_routes, channel_masks, initialize_food, initialize_moves, restricted_head, summarize_routes
from feature_spec import Q, SCHEMA, validate_packet, cross_world_coverage
from collect import atomic, digest, parse_trace, split, check_reference, target_slot, check_window
from continuity import check_capture_set, check_proof

DIMS = {'tiny': (160, 64, 32, 32), 'small': (160, 128, 128, 64, 32)}


def outcomes(row, pop):
    # Same denominators across treatments. A missing production aggregate is
    # masked, never interpreted as an observation that production was zero.
    return np.array([row['population']/pop, row['hungry_share_q16']/65536,
                     row['satisfaction_q16']/65536, row['essentials_q16']/65536,
                     row['cash']/(pop*1e6), row['cash_delta_ema']/(pop*1e4),
                     row['tax_paid']/(pop*1e4), row['subsidy']/(pop*1e4),
                     row['household_income']/(pop*1e5), row['expense']/(pop*1e5), np.nan,
                     row['progress']/1e7 if row['progress'] >= 0 else np.nan,
                     row['completed'] if row['completed'] >= 0 else np.nan,
                     row['completed_milestones'], row['territory'],
                     row['colonize_started']-row['colonize_failures']], dtype=float)


class Group(NamedTuple):
    x: np.ndarray
    y: np.ndarray
    seed: int
    day: int
    baseline: int
    kinds: tuple
    targets: tuple = ()


def paired_groups(directory):
    check_capture_set(directory)
    parts = {key: [] for key in ['train','validation','test']}
    revisions, seen = set(), set()
    for path in sorted(directory.glob('*/group.json')):
        g = json.loads(path.read_text())
        seed, day = g['seed'], g['day']
        if g['schema'] != 5 or g['split'] != split(seed) or (seed,day) in seen:
            raise ValueError(f'incompatible or duplicate group: {path}')
        seen.add((seed,day))
        revisions.add(g['build'])
        if len(g['actions']) != len(g['arms']) or len(g['arms']) < 2:
            raise ValueError('missing paired arms')
        check_proof(g.get('continuity'),day)
        if not 0<=g['baseline']<len(g['arms']) or not g.get('window') or g['window'][0]!=g.get('reference'):
            raise ValueError('missing continuous reference window')
        check_window(g['window'],g['arms'][g['baseline']])
        slot = target_slot(day)
        pop = max(1,g['arms'][0][0]['population'])
        origin = g['arms'][0][0]
        rows = []
        for i, arm in enumerate(g['arms']):
            if ([r['day'] for r in arm] != [day, day+30, day+90]
                    or any(r['slot'] != slot or r['handle'] != origin['handle'] or r['commands_rejected'] for r in arm)
                    or parse_trace(arm[0]['trace']) != (g['baseline'], i, g['actions'])):
                raise ValueError('inconsistent branch')
            check_reference(g.get('reference'),arm[0],i==g['baseline'])
            rows.append(np.concatenate([outcomes(r,pop) for r in arm[1:]]))
        y = np.array(rows)-rows[0]
        x = np.array([a[4:] for a in g['actions']],dtype=np.int64)
        targets = tuple(tuple(a[:3]) for a in g['actions'])
        validate_packet(x, targets)
        if ':rv1:' in g['build'] or 'research_views' in g:
            views=g.get('research_views',[])
            if ':rv1:' not in g['build'] or len(views)!=len(rows):
                raise ValueError('missing or unexpected research history')
            for i,series in enumerate(views):
                check_series(series,day,origin['handle'],targets[i][1],x[i,159])
        parts[g['split']].append(Group(x,y,seed,day,g['baseline'],tuple(a[0] for a in g['actions']),targets))
    if len(revisions)!=1:
        raise ValueError('need paired groups of one build')
    return parts


def dataset(directory):
    parts = paired_groups(directory)
    if not all(parts.values()):
        raise ValueError('need complete independent train/validation/test worlds of one build')
    return parts


def batch(groups):
    x = np.concatenate([g[0] for g in groups])/Q
    y = np.concatenate([g[1] for g in groups])
    return x, np.nan_to_num(y), np.isfinite(y)


def forward(layers,x):
    values = [x]
    for i,(w,b) in enumerate(layers):
        out = values[-1]@w + b
        values.append(np.maximum(out,0) if i+1 < len(layers) else out)
    return values


def masked_ridge(x,y,mask):
    weights = np.zeros((x.shape[1],y.shape[1]))
    for i in range(y.shape[1]):
        z = x[mask[:,i]]
        if len(z):
            weights[:,i] = np.linalg.solve(z.T@z+.01*np.eye(x.shape[1]),z.T@y[mask[:,i],i])
    return weights


def robust_head(x, y, mask):
    # Warm start with the same Huber knee as fine tuning. A single discrete
    # event must not dictate the initial direction of an entire output.
    weights = np.zeros((x.shape[1], y.shape[1]))
    penalty = np.eye(x.shape[1])
    for j in range(y.shape[1]):
        z, target = x[mask[:, j]], y[mask[:, j], j]
        if not len(target) or not target.any():
            continue
        for _ in range(5):
            err = np.abs(z @ weights[:, j] - target)
            weighted = z.T * (.1 / np.maximum(.1, err))
            weights[:, j] = np.linalg.solve(weighted @ z + penalty, weighted @ target)
    return weights


def rule_indices(groups):
    # Index into batch(groups), never into a shuffled minibatch. RULES can be
    # the hold arm, or a different action for each date of the same world.
    ref = []
    for group in groups:
        if not 0 <= group.baseline < len(group.x):
            raise ValueError('missing rule baseline')
        ref.extend([len(ref)+group.baseline]*len(group.x))
    return np.asarray(ref,dtype=np.int64)


def paired_gradient(err, rule_err, mask, rule_mask):
    # Equal parts absolute (vs hold) and incremental (vs RULES) masked Huber.
    # Derivative of the incremental loss reaches BOTH network evaluations.
    pair = np.clip(err-rule_err,-.1,.1)*(mask & rule_mask)
    scale = .5/len(err)
    return (np.clip(err,-.1,.1)*mask + pair)*scale, -pair*scale


def paired_error(err, mask, ref):
    absolute = np.abs(err)[mask].mean()
    if ref is None:
        return absolute
    overlap = mask & mask[ref]
    overlap[ref==np.arange(len(ref))] = False
    if not overlap.any():
        return absolute
    return .5*(absolute + np.abs(err-err[ref])[overlap].mean())


def packet_batches(ref, rng, limit=128):
    # Every baseline identifies its own contiguous decision window. Shuffle
    # windows, not rows: the all-pairs term must never compare two worlds.
    if ref.ndim != 1 or not len(ref) or ref.dtype.kind not in 'iu':
        raise ValueError('expected integer rule references')
    chunks = np.split(np.arange(len(ref)),np.flatnonzero(ref[1:] != ref[:-1])+1)
    if any(not 2 <= len(ids) <= min(16,limit) or ref[ids[0]] not in ids for ids in chunks):
        raise ValueError('invalid packet boundaries or rule index')
    batch = []
    for k in rng.permutation(len(chunks)):
        if len(batch)+len(chunks[k]) > limit:
            yield np.asarray(batch)
            batch = []
        batch.extend(chunks[k])
    yield np.asarray(batch)


def packet_gradient(err, valid, ref):
    # One mean absolute Huber term + one mean pairwise Huber term per
    # window. Reference indices are global and only define membership.
    result = np.zeros_like(err)
    windows = np.split(np.arange(len(err)),np.flatnonzero(ref[1:] != ref[:-1])+1)
    for ids in windows:
        a,b = np.triu_indices(len(ids),1)
        m = valid[ids]
        e = np.where(m,err[ids],0.)
        grad = np.clip(e,-.1,.1)/len(ids)
        delta = np.clip(e[a]-e[b],-.1,.1)*(m[a]&m[b])/len(a)
        np.add.at(grad,a,delta)
        np.add.at(grad,b,-delta)
        result[ids] = grad * (.5/len(windows))
    return result


class HoldRelative(tuple):
    """PKML 2 layers. Score a complete packet relative to its first (hold) row."""


class AccumulatorRelative(HoldRelative):
    """PKML 3: cancel the hold accumulator before final rounding and clipping."""


def hold_rows(ref):
    # RULES indices identify packet boundaries even if adjacent windows have
    # the exact same state. The hold action is always first, not always RULES.
    if ref.ndim!=1 or not len(ref) or ref.dtype.kind not in 'iu':
        raise ValueError('expected rule references')
    starts = np.r_[0,np.flatnonzero(ref[1:]!=ref[:-1])+1]
    sizes = np.diff(np.r_[starts,len(ref)])
    if ((sizes<2)|(sizes>16)|(ref[starts]<starts)|(ref[starts]>starts+1)).any():
        raise ValueError('invalid hold packet boundaries')
    return np.repeat(starts,sizes)


def contrast_gradient(values, y, mask, hold):
    # A hold label is zero by definition. Gradients from all its alternatives
    # reach that same row. Clip only the signed difference at Q12 limits.
    diff = values-values[hold]
    delta = np.clip(diff,-8,32767/Q)
    valid = mask & mask[hold] & (diff==delta)
    grad = np.where(valid,np.clip(delta-y,-.1,.1),0.)/len(y)
    result = grad.copy()
    np.add.at(result,hold,-grad)
    return result


def fit(dims, train, val, *, train_ref=None, val_ref=None, robust=False, all_pairs=False, contrast=False, factored=False, move_paths=False, food_paths=False,
        regret=False, selection_loss=None):
    if (regret or selection_loss is not None) and not contrast:
        raise ValueError('decision loss requires complete hold-relative packets')
    if food_paths and not factored:
        raise ValueError('food paths require separated channels')
    if move_paths and not factored:
        raise ValueError('MOVE paths require separated channels')
    if factored and not contrast:
        raise ValueError('factored path requires a hold-relative objective')
    if contrast:
        if (all_pairs or train_ref is None or val_ref is None or len(train_ref)!=len(train[0]) or
                len(val_ref)!=len(val[0])):
            raise ValueError('contrast requires complete training and validation packets')
        anchor = hold_rows(train_ref)
        if not np.array_equal(train[0][:,:120],train[0][anchor,:120]):
            raise ValueError('mixed training states')
    if all_pairs and (train_ref is None or val_ref is None or len(train_ref)!=len(train[0])):
        raise ValueError('all-pairs training requires packet references')
    rng = np.random.default_rng(721)
    x,y,mask = train
    vx,vy,vm = val
    layers = [(rng.normal(0,(2/a)**.5,(a,b)),np.zeros(b)) for a,b in zip(dims,dims[1:])]
    # Reserve a trainable signed path for small changes in fiscal instruments.
    # Q12 encodes one tax point as ~41; direct ReLU pairs prevent it being
    # drowned out by O(4096) state features at initialization.
    for j,(w,_) in enumerate(layers[:-1]):
        w[:,:8]=0
        for i,feature in enumerate((120,122,123,124)):
            if j==0:
                gain = min(2 if i==0 else 8, 6 / (2**(len(layers)-2)*max(1e-6,abs(x[:,feature]).max())))
                w[feature,2*i:2*i+2] = (gain,-gain)
            else:
                w[2*i,2*i]=2
                w[2*i+1,2*i+1]=2
    if factored:
        routes,_ = action_routes(x,y,mask,anchor)
        allowed = channel_masks(dims,routes)
        for (w,_),keep in zip(layers[:-1],allowed[:-1]):
            w[~keep]=0
        if move_paths:
            initialize_moves(layers,allowed)
        if food_paths:
            initialize_food(layers,allowed)
    # Warm start the output head; no training observation means zero weight.
    initialize = robust_head if robust else masked_ridge
    hidden = forward(layers,x)[-2]
    if contrast:
        hidden = hidden-hidden[anchor]
        mask = mask & mask[anchor]
    layers[-1][0][:] = (restricted_head(hidden,y,mask,allowed[-1],initialize) if factored
                        else initialize(hidden,y,mask))
    moments = [[np.zeros_like(p),np.zeros_like(p)] for layer in layers for p in layer]
    def validation_error():
        q = quantize(layers)
        if contrast:
            q = HoldRelative(q)
        predicted = infer(q,vx*Q,val_ref)
        error = paired_error(predicted/Q-vy,vm,val_ref)
        # Keep paired prediction error as the deterministic secondary criterion.
        return error if selection_loss is None else (selection_loss(predicted), error)

    best = validation_error()
    saved = [(w.copy(),b.copy()) for w,b in layers]
    stale, step = 0,0
    for _ in range(120):
        if all_pairs or contrast:
            batches = packet_batches(train_ref,rng)
        else:
            order = rng.permutation(len(x))
            batches = (order[start:start+128] for start in range(0,len(x),128))
        for ids in batches:
            step += 1
            if contrast:
                values = forward(layers,x[ids])
                # packet_batches preserves the original order within a window.
                local = np.maximum.accumulate(np.where(anchor[ids]==ids,np.arange(len(ids)),0))
                grad = contrast_gradient(values[-1],y[ids],mask[ids],local)
                if regret:
                    from decision_loss import regret_gradient
                    grad += regret_gradient(values[-1],y[ids],mask[ids],local)
            elif all_pairs:
                values = forward(layers,x[ids])
                grad = packet_gradient(values[-1]-y[ids],mask[ids],train_ref[ids])
            elif train_ref is None:
                values = forward(layers,x[ids])
                grad = np.clip(values[-1]-y[ids],-.1,.1)*mask[ids]/len(ids)
            else:
                refs = train_ref[ids]
                both = np.concatenate((ids,refs))
                values = forward(layers,x[both])
                err, rule_err = np.split(values[-1]-y[both],2)
                grad = np.concatenate(paired_gradient(err,rule_err,mask[ids],mask[refs]))
            for j in reversed(range(len(layers))):
                w,b = layers[j]
                dw,db = values[j].T@grad, grad.sum(axis=0)
                if factored:
                    dw[~allowed[j]]=0
                grad = (grad@w.T)*(values[j]>0)
                rate = .0001 if j==len(layers)-1 else .002
                for param,d,(m,v) in zip((w,b),(dw,db),moments[2*j:2*j+2]):
                    m *= .9
                    m += .1*d
                    v *= .999
                    v += .001*d*d
                    param -= rate*(m/(1-.9**step))/(np.sqrt(v/(1-.999**step))+1e-8)
        # Choose the actual deployed integer path, not an fp64 approximation.
        err = validation_error()
        if err < best:
            best, stale = err,0
            saved = [(w.copy(),b.copy()) for w,b in layers]
        else:
            stale += 1
            if stale >= 12:
                break
    # No learned prior on unobserved labels.
    for p in saved[-1]:
        p[...,~mask.any(axis=0)] = 0
    return saved


def select_mlp(dims, t, v, train_ref, val_ref, *, robust=False, all_pairs=False, contrast=False, factored=False, food_paths=False, move_paths=False):
    # Deterministic fits with identical initialization; selection sees only
    # validation worlds. On a tie keep the original hold-relative learner.
    vx,vy,mask = v
    candidates = {}
    errors = {}
    paired = dict(train_ref=train_ref,val_ref=val_ref)
    factored = factored or move_paths or food_paths
    methods = [('hold', {}), ('paired', paired)]
    if all_pairs:
        methods.append(('all_pairs',dict(paired,all_pairs=True)))
    if contrast or factored:
        methods.append(('contrast',dict(paired,contrast=True)))
    if factored:
        methods.append(('factored',dict(paired,contrast=True,factored=True)))
    if move_paths:
        methods.append(('move_paths',dict(paired,contrast=True,factored=True,move_paths=True)))
    if food_paths:
        methods.append(('food_paths',dict(paired,contrast=True,factored=True,food_paths=True)))
    for name, kwargs in methods:
        q = quantize(fit(dims,t,v,robust=robust,**kwargs))
        if kwargs.get('contrast'):
            q = HoldRelative(q)
        delta = infer(q,vx*Q,val_ref)/Q-vy
        errors[name] = float(paired_error(delta,mask,val_ref))
        candidates[name] = q
    selected = min(errors,key=errors.get)
    return candidates[selected],dict(selected=selected,validation_losses=errors)


def quantize(layers):
    result = []
    for w,b in layers:
        shift = int(np.clip(np.floor(np.log2(127/max(1e-9,abs(w).max()))),1,24))
        scale = 1 << shift
        qw = np.rint(w.T*scale)
        qb = np.rint(b*scale*Q)
        if not np.isfinite(qw).all() or not np.isfinite(qb).all() or abs(qw).max()>127 or abs(qb).max()>2147483647:
            raise ValueError('unsafe quantization')
        result.append((qw.astype('i1'),qb.astype('<i4'),shift))
    return result


def raw_infer(q,x,*,anchor=None):
    x = np.asarray(x,dtype=np.int64)
    for j,(w,b,s) in enumerate(q):
        acc = x@w.T + b
        if anchor is not None and j+1==len(q):
            acc=acc-acc[anchor]
        x = np.sign(acc)*((abs(acc)+(1<<(s-1)))>>s)
        x = np.clip(x,-32768 if j+1==len(q) else 0,32767)
    return x


def infer(q,x,ref=None):
    if not isinstance(q,HoldRelative):
        return raw_infer(q,x)
    x = np.asarray(x)
    if x.ndim!=2 or x.shape[1]!=160 or not len(x) or (ref is None and len(x)>16):
        raise ValueError('invalid contrast packet')
    hold = np.zeros(len(x),dtype=int) if ref is None else hold_rows(ref)
    if len(hold)!=len(x) or not np.array_equal(x[:,:120],x[hold,:120]):
        raise ValueError('mixed contrast packet states')
    if isinstance(q,AccumulatorRelative):
        return raw_infer(q,x,anchor=hold)
    values = raw_infer(q,x)
    return np.clip(values-values[hold],-32768,32767)


def vector_rows(q, packets):
    # v2 also carries explicit boundaries and the packet-level policy outputs.
    # Never infer a hold position by comparing adjacent state vectors.
    if not isinstance(q,HoldRelative):
        x = np.vstack(packets)
        return np.column_stack((x,raw_infer(q,x)))
    rows = []
    for x in packets:
        start = np.zeros(len(x),dtype=int)
        start[0] = 1
        rows.append(np.column_stack((x,raw_infer(q,x),start,infer(q,x))))
    return np.vstack(rows)


def calibration_margin(residual):
    # Bound differences of two candidates, including personality reweighting.
    if (residual.ndim != 2 or residual.shape[1] != 32 or not len(residual)
            or not np.isfinite(residual).all() or (residual < 0).any()):
        raise ValueError('invalid validation residuals')
    return min(65535, int(np.ceil(2*Q*np.quantile(residual.max(1), .95))))


def encode(q,x,margin):
    version=3 if isinstance(q,AccumulatorRelative) else 2 if isinstance(q,HoldRelative) else 1
    if version==3 and len(q) not in (3,4):
        raise ValueError('accumulator-relative model requires hidden layers')
    data = bytearray(struct.pack('<4s4I',b'PKML',version,SCHEMA,len(q),margin))
    for limit in [x.min(axis=0), x.max(axis=0)]:
        data.extend(limit.astype('<i2').tobytes())
    for w,b,s in q:
        data.extend(struct.pack('<3I',w.shape[1],w.shape[0],s))
        data.extend(b.tobytes()+w.tobytes())
    h = 14695981039346656037
    for byte in data:
        h = ((h^byte)*1099511628211) & ((1<<64)-1)
    data.extend(struct.pack('<Q',h))
    if len(data)>65536:
        raise ValueError('model exceeds budget')
    return data


def utility(y):
    # Outcome rankings compare common measurements only. Average within
    # each axis over available components; a missing column is not zero.
    # Keep the relative weights of measured axes and horizons.
    values = np.asarray(y,dtype=float).reshape(-1,32)
    if np.isinf(values).any():
        raise ValueError('non-finite utility observation')
    common = np.isfinite(values).all(axis=0)
    axes = ((0,1),(2,3),(4,5),(8,9,10),(11,12,13),(14,15))
    score = np.zeros(len(values))
    total = 0
    for offset,time in ((0,4),(16,6)):
        for cols,weight in zip(axes,(25,20,15,15,15,10)):
            ids = [offset+j for j in cols if common[offset+j]]
            if ids:
                signs = [-1 if i%16==1 else 1 for i in ids]
                score += (values[:,ids]*signs).mean(1)*time*weight
                total += time*weight
    if not total:
        raise ValueError('no common policy observations')
    return score/total


def metrics(groups,predict):
    errors,regrets,accuracy,details = [],[],[],[]
    for group in groups:
        x,y,seed,day = group[:4]
        prediction = predict(x)
        if prediction.shape != y.shape or not np.isfinite(prediction).all():
            raise ValueError('invalid policy prediction')
        common = np.isfinite(y).all(axis=0)
        true,score = utility(y),utility(np.where(common,prediction,np.nan))
        pick = int(score.argmax())
        errors.append(float(np.nanmean(abs(prediction-y))))
        regrets.append(float(true.max()-true[pick]))
        a,b = np.triu_indices(len(y),1)
        test = np.sign(true[a]-true[b])
        pred = np.sign(score[a]-score[b])
        if (test!=0).any():
            accuracy.append(float(np.mean((test*pred)[test!=0]*.5+.5)))
        details.append(dict(seed=seed,day=day,selected=pick,baseline=group.baseline,
                            excluded_outputs=np.flatnonzero(~common).tolist(),
                            observed=true.tolist(),predicted=score.tolist()))
    return dict(mae=float(np.mean(errors)),regret=float(np.mean(regrets)),
                pair_accuracy=float(np.mean(accuracy)) if accuracy else None,groups=details)


def effects_vs_rules(groups):
    # Alternatives inherit other modules from the rule package. Compare them
    # to that package too, not just to the all-modules no-change control.
    counts = {}
    for group in groups:
        for i,kind in enumerate(group.kinds):
            if i==group.baseline:
                continue
            delta = group.y[i]-group.y[group.baseline]
            row = counts.setdefault(str(kind),dict(arms=0,observed=[0]*32,changed=[0]*32))
            row['arms'] += 1
            for j,v in enumerate(delta):
                if np.isfinite(v):
                    row['observed'][j] += 1
                    row['changed'][j] += int(v!=0)
    return counts


def observed_errors(groups, q):
    # Outcome units match outcomes(); null is unknown, not a zero residual.
    result = []
    for g in groups:
        pred = infer(q,g.x)/Q
        for i,kind in enumerate(g.kinds):
            error = pred[i]-g.y[i]
            result.append(dict(seed=g.seed, day=g.day, slot=target_slot(g.day), action=i, kind=kind,
                               predicted=pred[i].tolist(),
                               actual=[float(v) if np.isfinite(v) else None for v in g.y[i]],
                               error=[float(v) if np.isfinite(v) else None for v in error]))
    return result


def lineage(directory):
    return {path.parent.name:digest(path) for path in sorted(directory.glob('*/group.json'))}


def train(directory,out, *, robust=False, all_pairs=False, contrast=False, factored=False, move_paths=False, food_paths=False):
    factored = factored or move_paths or food_paths
    contrast = contrast or factored
    inputs = lineage(directory)
    parts = dataset(directory)
    if lineage(directory)!=inputs:
        raise ValueError('group set changed while loading')
    out.mkdir(exist_ok=True,parents=True)
    t,v = batch(parts['train']),batch(parts['validation'])
    x,y,mask = t
    test = parts['test']
    report = {'eligible':False,'samples':{k:sum(len(g[0]) for g in gs) for k,gs in parts.items()},
              'seeds':{k:sorted({g[2] for g in gs}) for k,gs in parts.items()}}
    report['input_sha256'] = inputs
    report['schema'] = SCHEMA
    report['ranking_metric'] = 'common_observed_axes_v2'
    report['all_pairs_challenger'] = all_pairs
    if contrast:
        report['contrast_challenger'] = True
    if robust:
        report['mlp_initialization'] = 'huber_ridge_v1'
    if move_paths:
        report['move_paths_challenger'] = True
    if food_paths:
        report['food_paths_challenger'] = True
    report['selection'] = {}
    report['training_coverage'] = cross_world_coverage(parts['train'])
    report['effects_vs_rules'] = {key:effects_vs_rules(groups) for key,groups in parts.items()}
    report['action_counts'] = {key: {} for key in parts}
    for split_name, groups in parts.items():
        counts = report['action_counts'][split_name]
        for group in groups:
            for kind in group.kinds:
                counts[str(kind)] = counts.get(str(kind),0)+1
    # A complete horizon with no effect is evidence, but not evidence that
    # different choices can be ranked. Count informative groups per output.
    report['label_coverage'] = {}
    for key, groups in parts.items():
        observed, varying = np.zeros(32,dtype=int), np.zeros(32,dtype=int)
        for g in groups:
            finite = np.isfinite(g.y)
            observed += finite.sum(0)
            varying += (finite & (g.y!=0)).any(0)
        report['label_coverage'][key] = dict(observed_rows=observed.tolist(),
                                              nonzero_effect_groups=varying.tolist())
    report['rules_regret'] = float(np.mean([
        utility(g.y).max()-utility(g.y)[g.baseline] for g in test]))
    report['validation_zero_mae'] = float(np.abs(v[1])[v[2]].mean())
    report['zero'] = metrics(test,lambda a:np.zeros((len(a),32)))
    ridge = masked_ridge(x,y,mask)
    np.save(out/'linear.npy',ridge)
    report['linear_float'] = metrics(test,lambda a:a/Q@ridge)
    raw = (x*Q).astype(np.int64)
    low, high = raw.min(0), raw.max(0)
    unsupported = []
    for group in test:
        features, _, seed, day = group[:4]
        indices = np.flatnonzero(((features < low) | (features > high)).any(0))
        if len(indices):
            unsupported.append(dict(seed=seed,day=day,indices=indices.tolist()))
    report['unsupported_test_groups'] = unsupported
    train_ref = rule_indices(parts['train'])
    val_ref = rule_indices(parts['validation'])
    if factored:
        report['channel_prior'] = summarize_routes(*action_routes(x,y,mask,hold_rows(train_ref)))
    for name in ('linear', *DIMS):
        if name == 'linear':
            q = quantize([(ridge, np.zeros(32))])
        else:
            q, report['selection'][name] = select_mlp(DIMS[name],t,v,train_ref,val_ref,robust=robust,all_pairs=all_pairs,contrast=contrast,factored=factored,move_paths=move_paths,food_paths=food_paths)
        vx,vy,vm = v
        validation_delta = infer(q,vx*Q,val_ref)/Q-vy
        residual = abs(validation_delta)*vm
        margin = calibration_margin(residual)
        blob = encode(q,raw,margin)
        (out/(name+'.pkml')).write_bytes(blob)
        example = parts['train'][0].x if isinstance(q,HoldRelative) else raw[:3]
        golden = [example,np.full((1,160),-32768),np.full((1,160),32767)]
        np.savetxt(out/(name+'.vectors'),vector_rows(q,golden),fmt='%d')
        atomic(out/(name+'.errors.json'),observed_errors(test,q))
        report[name] = metrics(test,lambda a:infer(q,a)/Q)
        if contrast:
            report[name]['pkml_version'] = 2 if isinstance(q,HoldRelative) else 1
        report[name].update(bytes=len(blob),margin=margin,sha256=digest(out/(name+'.pkml')),
            validation_mae=float(residual[vm].mean()),
            validation_paired_objective=float(paired_error(validation_delta,vm,val_ref)),
            supported_test_groups=len(test)-len(unsupported))
    atomic(out/'report.json',report)
    return report


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('data',type=Path)
    p.add_argument('out',type=Path)
    p.add_argument('--robust-head', action='store_true', help='experimental Huber ridge MLP initialization')
    p.add_argument('--all-pairs', action='store_true', help='include all within-packet differences in a third supervised fit')
    p.add_argument('--contrast',action='store_true',help='include PKML 2 hold-relative packet training')
    p.add_argument('--factored',action='store_true',help='include separated action channels and the dense contrast control')
    p.add_argument('--move-paths',action='store_true',help='include four trainable domain-by-MOVE paths')
    p.add_argument('--food-paths',action='store_true',help='include a state-dependent subsidy challenger')
    args=p.parse_args()
    print(json.dumps(train(args.data,args.out,robust=args.robust_head,all_pairs=args.all_pairs,contrast=args.contrast,factored=args.factored,move_paths=args.move_paths,food_paths=args.food_paths),indent=2))
