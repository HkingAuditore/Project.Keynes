"""Explain PKML validation thresholds. This report never changes weights or margins."""
import argparse
from pathlib import Path
import numpy as np
from audit import check_lineage, decode
from collect import atomic, split
from feature_spec import Q
from train import dataset, infer

OUTPUTS = ('population hunger satisfaction essentials treasury cash_ema tax_paid subsidy '
           'income expense production research_progress completed milestones territory expeditions').split()
AXES = 'survival living fiscal economy research land'.split()


def axes(y, integer):
    v = y.reshape(-1,2,16)
    z = np.stack([(v[:,:,0]-v[:,:,1])/2,v[:,:,2:4].mean(2),v[:,:,4:6].mean(2),
                  v[:,:,8:11].mean(2),v[:,:,11:14].mean(2),v[:,:,14:16].mean(2)],axis=2)
    if integer:
        z = np.trunc(z)
    return (4*z[:,0]+6*z[:,1])/10


def unseen_effects(train,validation):
    if (not train or not validation or any(split(g.seed)!='train' for g in train)
            or any(split(g.seed)!='validation' for g in validation)):
        raise ValueError('effect coverage requires separate training and validation worlds')
    y=np.concatenate([g.y for g in train])
    observed=np.isfinite(y)
    unseen=~(observed & (y!=0)).any(0)
    result=[]
    for g in validation:
        for arm,index in zip(*np.nonzero(unseen & np.isfinite(g.y) & (g.y!=0))):
            result.append(dict(seed=g.seed,day=g.day,arm=int(arm),kind=g.kinds[arm],
                               horizon=(30,90)[index//16],label=OUTPUTS[index%16],
                               effect=float(g.y[arm,index]),train_observed=int(observed[:,index].sum())))
    return result


def explain(groups, q, margin):
    if not groups or any(split(g.seed)!='validation' for g in groups):
        raise ValueError('only validation worlds may explain risk')
    cases, residuals = [], []
    for g in groups:
        pred = infer(q,g.x)
        valid = np.isfinite(g.y)
        errors = np.where(valid,abs(pred-g.y*Q),0)
        residuals.extend(errors.max(1))
        arm, label = np.unravel_index(errors.argmax(),errors.shape)
        # An axis with a missing outcome is unknown, not a measured zero.
        # Bound the other axes before the final personality-weighted average.
        delta = axes(pred,True)-axes(g.y*Q,False)
        differential = abs(delta-delta[g.baseline]).max(axis=0)
        cases.append(dict(seed=g.seed,day=g.day,worst_arm=int(arm),kind=g.kinds[arm],
                          horizon=(30,90)[label//16],label=OUTPUTS[label%16],
                          residual_q12=float(errors[arm,label]),
                          paired_axis_errors_q12={name:float(v) if np.isfinite(v) else None
                                                 for name,v in zip(AXES,differential)}))
    expected = min(65535,int(np.ceil(2*np.quantile(residuals,.95))))
    if margin!=expected:
        raise ValueError('stored risk does not match validation residuals')
    return dict(margin=margin,worlds=len({g.seed for g in groups}),cases=cases)


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('groups',type=Path)
    p.add_argument('models',type=Path)
    p.add_argument('out',type=Path)
    args=p.parse_args()
    check_lineage(args.groups,args.models)
    parts=dataset(args.groups)
    val=parts['validation']
    result={'unseen_validation_effects':unseen_effects(parts['train'],val)}
    for name in ('linear','tiny','small'):
        q,_,margin=decode((args.models/(name+'.pkml')).read_bytes())
        result[name]=explain(val,q,margin)
    atomic(args.out,result)
