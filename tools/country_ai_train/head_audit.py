"""Verify a queue guard against older same-seed RULES surveys and actual matched interventions."""
import argparse
import json
from pathlib import Path
from collect import ROOT, atomic, digest
from producer import read_log,replay_logs
from survey import packets

DRIVER=Path('tests/game/country_ai_head_probe.gd')


def match(sample,day,handle,x):
    if (sample['day']!=day-1 or sample['handle']!=handle or len(sample['heads'])!=4 or not x[117]):
        raise ValueError('wrong queue day, handle or missing observation')
    zero=[]
    for domain,head in enumerate(sample['heads']):
        if head is None:
            if x[71+domain] or x[80+domain]:
                raise ValueError('missing head')
            continue
        if (any(type(head[k])!=int or head[k]<0 for k in ('cost','progress','weight','length','head'))
                or not 1<=head['length']<=8 or head['length']*512!=x[71+domain]
                or head['weight']>10000 or head['weight']*4096//10000!=x[75+domain]
                or min(32767,head['progress']*4096//max(1,head['cost']))!=x[80+domain]):
            raise ValueError('invalid queue or mismatch with decision features')
        if not head['cost']:
            zero.append(domain)
    return zero


def analyze(seed,days,history,samples):
    scan=packets(seed,days,history)
    if len(samples)!=len(history)-3:
        raise ValueError('missing preceding-day queue snapshots')
    by_day={p['day']:p['actions'][0][4:] for p in scan}
    observed={}
    for row,sample in zip(history[3:],samples):
        day=row['day']
        if day in by_day:
            observed[day]=match(sample,day,row['handle'],by_day[day])
    return dict(seed=seed,zero_heads=observed)


def compare(before,after,zero):
    # Restricted to surveys where every zero-cost head affected by priority
    # is eligible. Reject other cases rather than infer prerequisites from cost.
    def priority(a):
        return a[0]==4 and a[-1] in (2048,4096)
    def protected(a):
        return priority(a) and a[148]//1024-1 in zero
    removed=[i for i,a in enumerate(before) if protected(a)]
    kept=[a for a in before if not protected(a)]
    added=[a for a in after if a not in kept]
    if (len({tuple(a) for a in after})!=len(after) or any(protected(a) for a in after) or [a for a in after if a in kept]!=kept
            or len(added)>len(removed) or any(not priority(a) for a in added)):
        raise ValueError('unexplained change outside queue guard')
    return removed,len(added)


def check_change(args,heads):
    old,new=[json.loads(p.read_text()) for p in (args.scan,args.after)]
    if (old['seeds']!=new['seeds'] or old['days']!=new['days'] or old['build']==new['build']
            or any(not s['revision'].startswith(s['build']+':') for s in (old,new))
            or old['revision'][64:]!=new['revision'][64:]):
        raise ValueError('unmatched binaries, content or timeline')
    changed=[]
    checked=[]
    for result in heads['results']:
        seed=result['seed']
        a,_,sha=read_log(args.scan.parent/str(seed)/'survey.log')
        b,_,_=read_log(args.after.parent/str(seed)/'survey.log')
        if sha!=result['rules_sha256'] or [dict(r,trace='') for r in a]!=[dict(r,trace='') for r in b]:
            raise ValueError('drift in original decision history')
        current=packets(seed,new['days'],b)
        checked.extend(current)
        for left,right in zip(packets(seed,old['days'],a),current,strict=True):
            day=left['day']
            if left['baseline']!=right['baseline'] or right['day']!=day:
                raise ValueError('baseline drift')
            removed,added=compare(left['actions'],right['actions'],result['zero_heads'][day])
            if removed:
                changed.append(dict(seed=seed,day=day,removed=removed,added=added))
    if checked!=new['packets'] or not changed:
        raise ValueError('missing evidence or changed guarded packet')
    return dict(packets=len(checked),guarded_sha256=digest(args.after),changed=changed,
                removed=sum(len(r['removed']) for r in changed),added=sum(r['added'] for r in changed))


def audit(args):
    heads=replay_logs(args,DRIVER,'AI_HEAD=',analyze)
    if args.after:
        heads['comparison']=check_change(args,heads)
    return heads


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('scan',type=Path)
    cli.add_argument('out',type=Path)
    cli.add_argument('--project',type=Path,default=ROOT/'Project/project-keynes')
    cli.add_argument('--godot',help='collect new prior-day heads; omit to check existing logs only')
    cli.add_argument('--workers',type=int,default=1)
    cli.add_argument('--after',type=Path,help='compare new same-input RULES scan with pre-guard scan')
    args=cli.parse_args()
    atomic(args.out/'audit.json',audit(args))