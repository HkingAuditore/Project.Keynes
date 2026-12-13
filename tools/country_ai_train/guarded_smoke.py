"""Read-only audit of two guarded runs and one RULES control on the editor test world."""
import argparse
from collections import Counter
import csv
import json
from pathlib import Path
import numpy as np
from benchmark import check_run, commit_intervals, compare_cost, throughput
from collect import digest
from scoring import policy_score, preferences, weights


TAX = ('tax_income_bp','tax_consumption_bp','tax_business_bp')


def check_guard(trace,profile):
    head,*blocks=trace.split(';')
    base,pick,best,threshold,reason=head.split()
    base,pick,best,threshold=map(int,(base,pick,best,threshold))
    if base or threshold:
        raise ValueError('guard requires empty baseline and veto scoring')
    if reason in ('startup','missing','guard_closed','guard_busy'):
        if blocks or pick or best: raise ValueError('inactive guard changed action')
        return reason
    rows=[list(map(int,b.split())) for b in blocks]
    if (not 1<=len(rows)<=16 or rows[0]!=[0,-1,-1]+[0]*33 or
            any(len(a)!=36 or not 0<=a[0]<=6 or a[3]!=policy_score(a[4:],profile) for a in rows) or
            best!=min(range(len(rows)),key=lambda i:(-rows[i][3],*rows[i][:3]))):
        raise ValueError('bad candidate scores')
    if reason not in ('unsupported','guard_veto','guarded') or pick!=(best if reason=='guarded' else 0):
        raise ValueError('unauthorized choice')
    if reason=='guarded':
        a=rows[best];y=a[4:]
        if (a[0]!=2 or a[3]<=0 or any(y[i]<0 or y[i+1]>0 or min(y[i+2:i+4])<0 or
                                      min(y[i+4:i+6])<=0 for i in (0,16))):
            raise ValueError('unsafe tax intervention')
    return reason


def verify_step(before,after):
    delta=sorted(int(after[k])-int(before[k]) for k in TAX)
    if (before['handle']!=after['handle'] or int(before['day'])>=int(after['day']) or
            delta[:2]!=[0,0] or not 1<=delta[2]<=100 or int(before['cash_delta_ema'])>=0 or
            int(before['essentials_q16'])<58982 or int(before['food_subsidy_bp'])!=0):
        raise ValueError('unconfirmed or out-of-scope tax change')
    return delta[2]


def read(folder,guarded):
    log=(folder/'stdout.log').read_text(encoding='utf8',errors='replace')
    check_run(log,'guarded' if guarded else 'rules',555,1100014)
    if (not throughput(log,555)['checkpoint_ok'] or
            ('[country_ai] policy=GUARDED mode=ACTIVE model=Tiny sha256=65512c58' in log)!=guarded):
        raise ValueError('unexpected policy or throughput')
    profile=preferences(log)
    with (folder/'perf.csv').open(encoding='utf-8-sig') as f:
        times=commit_intervals(log,csv.DictReader(f),555)
    file,=folder.glob('country_ai_record_*.csv')
    with file.open(encoding='utf-8-sig') as f: rows=list(csv.DictReader(f))
    counts=Counter();pending={};changes=[]
    for row in rows:
        handle=row['handle']
        if int(row['slot']) not in (1,2,3) or int(row['commands_rejected']):
            raise ValueError('unexpected country or rejected command')
        if handle in pending:
            prev=pending.pop(handle)
            changes.append(dict(day=int(prev['day']),slot=int(prev['slot']),delta_bp=verify_step(prev,row)))
        trace=row.pop('trace')
        if guarded:
            reason=check_guard(trace,weights(profile,row['personality'],row['agenda']))
            counts[reason]+=1
            if reason=='guarded': pending[handle]=row
        elif trace: raise ValueError('inference in rules control')
    if pending or (guarded and not changes): raise ValueError('missing observable intervention')
    return dict(recording=digest(file),records=len(rows),counts=dict(counts),changes=changes,
                mean_ms=float(np.mean(times)),p95_ms=float(np.percentile(times,95))),rows,profile


def audit(first,rules,second):
    if len({d.resolve() for d in (first,rules,second)})!=3: raise ValueError('separate runs required')
    a,x,p=read(first,True);b,y,q=read(rules,False);c,z,r=read(second,True)
    keys=lambda rows:[(t['day'],t['slot'],t['handle']) for t in rows]
    if (a['recording']!=c['recording'] or x!=z or p!=q or p!=r or keys(x)!=keys(y) or
            len(set(keys(x)))!=len(x) or not x): raise ValueError('different histories or inputs')
    i=next((i for i,row in enumerate(x) if row!=y[i]),None)
    if i is None or (int(x[i]['day']),int(x[i]['slot']))!=(a['changes'][0]['day'],a['changes'][0]['slot']):
        raise ValueError('drift before first intervention or no divergence')
    return dict(first=a,rules=b,second=c,first_cost=compare_cost(b,a),second_cost=compare_cost(b,c),
                release_authorized=False)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for name in ('first','rules','second'): cli.add_argument(name,type=Path)
    print(json.dumps(audit(**vars(cli.parse_args())),indent=2))
