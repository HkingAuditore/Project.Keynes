"""Paired one-decision diagnostics, never an annual policy release test."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from balanced_validation import score_panel
from coverage_audit import pinned
from fiscal_freeze import check_fiscal,register
from verify_land_network import inventory


def distribution(values):
    if not values: return None
    v=np.asarray(values,dtype=float)
    if not np.isfinite(v).all(): raise ValueError('non-finite gains')
    # One paired decision per seed; no arm or day is an independent replicate.
    rng=np.random.default_rng(721)
    resampled=rng.choice(v,size=(10000,len(v))).mean(1)
    return dict(worlds=len(v),wins=int((v>0).sum()),losses=int((v<0).sum()),ties=int((v==0).sum()),
                worst_gain=float(v.min()),best_gain=float(v.max()),mean_gain=float(v.mean()),
                bootstrap95=np.quantile(resampled,[.025,.975]).tolist() if len(v)>1 else None)


def compare(before,after,*,rules=False):
    if not before or len({r['full']['seed'] for r in before})!=len(before):
        raise ValueError('one decision per registered world')
    gains=[];supported=[];changes=[]
    for a,b in zip(before,after,strict=True):
        x,y=a['full'],b['full']
        if (a['targets']!=b['targets'] or len(x['actual'])!=len(a['targets'])
                or any(x[k]!=y[k] for k in ('seed','day','outside','baseline','actual'))):
            raise ValueError('different decisions or observations')
        for row in (x,y):
            actual=row['actual'];pick=row['forced'];ref=row['baseline']
            if (not 0<=pick<len(actual) or not 0<=ref<len(actual) or not np.isfinite(actual).all()
                    or actual[pick]-actual[ref]!=row['forced_gain']):
                raise ValueError('invalid forced policy result')
        prior=x['baseline'] if rules else x['forced']
        gain=y['actual'][y['forced']]-x['actual'][prior]
        gains.append(gain)
        if not y['outside']: supported.append(gain)
        if prior!=y['forced']:
            changes.append(dict(seed=x['seed'],before=prior,after=y['forced'],gain=gain))
    return dict(all=distribution(gains),supported=distribution(supported),changes=changes)


def paired(models):
    output={}
    for size in ('tiny','small'):
        rows=models[size+'_both']['cases']
        output[size]={key:compare(models[key]['cases'],rows) for key in (size,size+'_tight','linear')}
        output[size]['rules']=compare(rows,rows,rules=True)
    output['small']['tiny_both']=compare(models['tiny_both']['cases'],models['small_both']['cases'])
    return output


def evaluate(root,extension,catalog,previous,training,frozen,sha,capture,out):
    spec=json.loads(pinned(frozen/'protocol.json',sha))
    check_fiscal(spec)
    snapshot=inventory(frozen)
    with TemporaryDirectory() as tmp:
        fresh=Path(tmp)/'frozen'
        if (register(root,extension,catalog,previous,spec['previous'],training,spec['training_report'],
                     spec['seeds'],fresh)!=sha or inventory(fresh)!=snapshot):
            raise ValueError('different final fit or validation protocol')
    return score_panel(frozen,sha,capture,out,spec,snapshot,paired=paired)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for key in ('root','extension','catalog','previous','training','frozen','sha','capture','out'):
        cli.add_argument(key,type=str.lower if key=='sha' else Path)
    print(evaluate(**vars(cli.parse_args())))
