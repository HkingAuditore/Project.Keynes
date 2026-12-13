"""Locate the binding decision gate on frozen training inputs; never estimate outcomes."""
import argparse
from collections import Counter
import json
from pathlib import Path
import numpy as np
from audit import audit, check_lineage, decode, rows, verify_predictions
from collect import atomic, digest
from compare_completion import check_extension
from content_identity import source_bound
from producer import read_log
from scoring import AGENDA, policy_score, preferences, weights
from survey import packets
from train import dataset, infer, lineage, utility
from feature_spec import Q


NAMES=('linear','tiny','small')


def decision(packet,row,table,model,live=None):
    actions=packet['actions']
    x=np.asarray([a[4:] for a in actions],dtype=np.int64)
    targets=[tuple(a[:3]) for a in actions]
    if (not x[0,116] or not x[0,117] or row['day']!=packet['day']
            or not x[0,103+AGENDA.index(row['agenda'])]):
        raise ValueError('requires observed research state and matching agenda')
    profile=weights(table,row['personality'],row['agenda'])
    layers,bounds,margin=model
    base=packet['baseline']
    scores=[policy_score(y,profile) for y in infer(layers,x)]
    best=min(range(len(actions)),key=lambda i:(-scores[i],*targets[i]))
    supported=bool(((x>=bounds[0]) & (x<=bounds[1])).all())
    gap=scores[best]-scores[base]
    reason='unsupported' if not supported else 'hybrid' if gap>margin else 'margin'
    if live is not None:
        if {k:str(v) for k,v in row.items() if k!='trace'}!={k:v for k,v in live.items() if k!='trace'}:
            raise ValueError('RULES trajectory drift')
        checked=verify_predictions(x,base,targets,live,profile,'HYBRID',model)
        if (checked['scores']!=scores or checked['best']!=best or checked['reason']!=reason):
            raise ValueError('projection differs from live decision')
    return dict(seed=packet['seed'],day=packet['day'],reason=reason,gap=gap,
                action=targets[best],baseline=targets[base],choices=len(actions))


def summarize(cases):
    valid=[p for p in cases if p['reason']!='unsupported']
    peak=max(valid,key=lambda p:p['gap'],default=None)
    return dict(total=len(cases),supported=len(valid),positive=sum(p['gap']>0 for p in valid),
                above_margin=sum(p['reason']=='hybrid' for p in valid),peak=peak,
                positive_by_kind=dict(Counter(p['action'][0] for p in valid if p['gap']>0)))


def observed_scale(groups,margin,layers):
    # Compare magnitudes only. This is the standard masked offline objective,
    # not a claim about unobserved production or personality-weighted returns.
    from collect import split
    if not groups or any(split(g.seed)!='train' for g in groups):
        raise ValueError('only training outcomes can diagnose opportunity scale')
    best=[]
    observed=[]
    estimated=[]
    for g in groups:
        score=utility(g.y)*Q
        # Use identical common masks and Q12 units on both sides, before
        # personality adjustments or integer rounding of the final score.
        prediction=infer(layers,g.x).astype(float)
        prediction[~np.isfinite(g.y)]=np.nan
        predicted=utility(prediction)
        others=np.arange(len(score))!=g.baseline
        observed.extend(score[others]-score[g.baseline])
        estimated.extend(predicted[others]-predicted[g.baseline])
        arm=int(np.argmax(score))
        best.append(dict(seed=g.seed,day=g.day,kind=g.kinds[arm],
                         gain=float(score[arm]-score[g.baseline]),
                         excluded=np.flatnonzero(~np.isfinite(g.y).all(0)).tolist()))
    return dict(metric='common_observed_axes_v2_q12',windows=len(best),
                positive=sum(p['gain']>0 for p in best),above_margin=sum(p['gain']>margin for p in best),
                alternatives=len(observed),observed_std=float(np.std(observed)),
                predicted_std=float(np.std(estimated)),max_predicted_gain=float(max(estimated)),
                peak=max(best,key=lambda p:p['gain']))


def project(scan,groups,models,reference,reference_models,paired,calibration):
    # Check the evaluator on a full, already measured RULES-equivalent run.
    # No test outcomes, survey forecasts or post-switch states are labels.
    def identity():
        paths=[scan,calibration,paired/'paired.json',models/'report.json',reference_models/'report.json']
        return [digest(p) for p in paths]
    initial=identity()
    audit(reference,reference_models,paired)
    report=json.loads((paired/'paired.json').read_text())
    trial,=report['trials']
    seed=trial['seed']
    table=preferences((paired/str(seed)/'rules/stdout.log').read_text(encoding='utf8',errors='replace'))
    native={}
    for name in NAMES:
        if not trial[name]['same_as_rules'] or trial[name]['switched']:
            raise ValueError('calibration needs an unchanged trajectory')
        history=[r for r in rows(paired/str(seed)/name) if int(r['day'])>1]
        native[name]={int(r['day']):r for r in history}
        if len(history)!=len(native[name]) or len(history)!=trial[name]['evaluated']:
            raise ValueError('duplicate or incomplete native decision series')
    def observations(source,only=None):
        data=json.loads(source.read_text())
        if not source_bound(data['revision'],report) or data['seeds']!=sorted(set(data['seeds'])):
            raise ValueError('unbound or duplicated survey')
        result=[]
        for s in data['seeds']:
            if only is not None and s!=only:
                continue
            records,_,_=read_log(source.parent/str(s)/'survey.log')
            history={r['day']:r for r in records}
            result.extend((p,history[p['day']]) for p in packets(s,data['days'],records))
        if not result or [p for p,_ in result]!=[p for p in data['packets'] if only is None or p['seed']==only]:
            raise ValueError('changed survey')
        return data['revision'],result
    revision,control=observations(calibration,seed)
    current,inputs=observations(scan)
    if current!=revision or any(json.loads(p.read_text())['build']!=revision
                                for root in (reference,groups) for p in root.glob('*/group.json')):
        raise ValueError('different experiment revision')
    check_lineage(groups,models)
    parts=dataset(groups)
    if groups.resolve()!=reference.resolve():
        manifest=json.loads((groups/'extension.json').read_text())
        check_extension(lineage(reference),lineage(groups),manifest,dataset(reference),parts)
    used={(g.seed,g.day) for g in parts['train']}
    probe=[(p,r) for p,r in inputs if (p['seed'],p['day']) not in used and len(p['actions'])>1]
    if not probe:
        raise ValueError('no unseen packets')
    results={}
    for name in NAMES:
        control_model=decode((reference_models/(name+'.pkml')).read_bytes())
        for packet,row in control:
            if packet['day']<=report['days']+5:
                decision(packet,row,table,control_model,native[name].pop(packet['day']))
        if native[name]:
            raise ValueError('unchecked calibration decisions')
        model=decode((models/(name+'.pkml')).read_bytes())
        previous=[decision(p,r,table,control_model) for p,r in probe]
        cases=[decision(p,r,table,model) for p,r in probe]
        if any(a['reason']!='unsupported' and b['reason']=='unsupported' for a,b in zip(previous,cases)):
            raise ValueError('support shrank after extension')
        results[name]=dict(model=digest(models/(name+'.pkml')),margin=model[2],
                           reference=dict(margin=control_model[2],**summarize(previous)),
                           observed_training=observed_scale(parts['train'],model[2],model[0]),**summarize(cases))
    check_lineage(groups,models)
    check_lineage(reference,reference_models)
    if initial!=identity():
        raise ValueError('changed inputs during gate projection')
    return dict(training_only=True,projected_only=True,release_authorized=False,models=results,
                calibrated_packets=len(history),calibration_sha256=digest(calibration),
                calibrated_seed=seed,paired=digest(paired/'paired.json'),survey=digest(scan))


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for key in ('scan','groups','models','reference','reference_models','paired','calibration','output'):
        cli.add_argument(key,type=Path)
    args=vars(cli.parse_args())
    out=args.pop('output')
    atomic(out,project(**args))