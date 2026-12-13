"""Validate the frozen predictions before reading any new intervention labels."""
import argparse
import json
from pathlib import Path
import numpy as np
from collect import atomic,digest
from market_tails import decompose
from stress_model import check,predict,score
from stress_plan import live
from train import lineage


def compare(rows,name,limit):
    if not rows or not np.isfinite(limit) or limit<=0:
        raise ValueError('empty observations or invalid material loss threshold')
    a,b,w,v=np.array([[r['gain'],r['models'][name]['gain'],r['welfare'],r['models'][name]['welfare']]
                      for r in rows]).T
    if not np.isfinite([a,b,w,v]).all():
        raise ValueError('non-finite score')
    # Always switching and always holding have no outcome prediction.
    active=b>0
    adverse=w<=-limit
    warned=v<=-limit
    def decision(mask):
        gains=np.where(mask,a,0.)
        return dict(changes=int(mask.sum()),worse=int((mask&(a<0)).sum()),
                    material_losses=int((mask&adverse).sum()),worst=float(gains.min()),
                    regret=float((np.maximum(0,a)-gains).mean()),mean_gain=float(gains.mean()))
    return dict(n=len(rows),mae=float(abs(a-b).mean()),rank=float((.5+.5*np.sign(a)*np.sign(b)).mean()),
                welfare_mae=float(abs(w-v).mean()),material=int(adverse.sum()),flagged=int(warned.sum()),
                missed=int((adverse&~warned).sum()),false_alarms=int((~adverse&warned).sum()),
                selected=decision(active),veto=decision(active&~warned),
                hold=decision(np.zeros_like(active)),withdraw=decision(np.ones_like(active)))


def evaluate(args):
    if digest(args.output)!=args.expected or json.loads(args.output.read_text())!=predict(args):
        raise ValueError('changed withdrawal forecast')
    forecast=json.loads(args.output.read_text())
    if forecast['protocol']!=args.sha or digest(args.output)!=args.expected:
        raise ValueError('forecast not bound to plan')
    groups,inputs=live(args,args.branches)
    selected=json.loads(args.plan.read_text())['selected']
    rows=[]
    for g,p,f in zip(groups,selected,forecast['rows'],strict=True):
        check(g.x)
        if (any((g.seed,g.day)!=(r['seed'],r['day']) for r in (p,f)) or g.x[0,4]!=p['hunger']
                or np.isinf(g.y).any() or not (np.isnan(g.y)==np.isin(np.arange(32),[10,26])).all()):
            raise ValueError('changed action, observations or ordering')
        rows.append(dict(**decompose(g),pressure=p['pressure'],hunger=p['hunger'],slot=p['slot'],
                         models={k:score(v) for k,v in f['forecasts'].items()}))
    scores={}
    for scope in ('all','higher','lower'):
        subset=[r for r in rows if scope=='all' or r['pressure']==scope]
        scores[scope]={key:compare(subset,key,forecast['welfare_loss_q12']) for key in rows[0]['models']}
    if digest(args.output)!=args.expected or digest(args.plan)!=args.sha or lineage(args.branches)!=inputs:
        raise ValueError('changed inputs during scoring')
    return dict(training_only=True,release_authorized=False,protocol=args.sha,forecasts=args.expected,
                groups=inputs,rows=rows,scores=scores,material_welfare_loss_q12=forecast['welfare_loss_q12'])


def experiment_args(cli):
    cli.add_argument('scan',type=Path)
    cli.add_argument('roots',nargs=2,type=Path)
    cli.add_argument('plan',type=Path)
    cli.add_argument('sha')
    cli.add_argument('output',type=Path)
    cli.add_argument('expected')
    cli.add_argument('branches',type=Path)


def reference_args(cli):
    experiment_args(cli)
    cli.add_argument('original',type=Path)
    cli.add_argument('models',type=Path)
    cli.add_argument('report_sha')


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    experiment_args(cli)
    args=cli.parse_args()
    atomic(args.branches/'stress.json',evaluate(args))