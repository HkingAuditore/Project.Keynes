"""Matched-world diagnostics. Endpoint warnings are not continuous famine measurements."""
import argparse
import json
from annual import observation
from blind import paired_interval
from collect import atomic,digest,split,target_slot
from stress_reference import reference
from stress_eval import reference_args
from train import lineage


def endpoints(group):
    s,d=group['seed'],group['day']
    arms=group['arms']
    if (split(s)!='train' or len(arms)!=2 or group['baseline']!=0 or any(len(a)!=3 for a in arms)
            or [a[0]['food_subsidy_bp'] for a in arms]!=[-3000,0]):
        raise ValueError('not the expected food withdrawal')
    data={}
    for j,horizon in enumerate((0,30,90)):
        pair=[a[j] for a in arms]
        if any(p['day']!=d+horizon or p['slot']!=target_slot(d) or p['handle']!=arms[0][0]['handle']
               or p['food_subsidy_bp'] not in (0,-3000) for p in pair):
            raise ValueError('misaligned endpoint')
        left,right=map(observation,pair)
        if not j:
            if left!=right:
                raise ValueError('different intervention origin')
            continue
        def warnings(p):
            return dict(severe_hunger=p['hungry_share_q16']>=16384,zero_territory=p['territory']==0,
                        empty_treasury=p['cash']<=0)
        data[str(horizon)]=dict(hold=warnings(left),withdraw=warnings(right),
            same_rate=pair[0]['food_subsidy_bp']==pair[1]['food_subsidy_bp'],
            population_change=right['population']-left['population'],
            hunger_pp=(right['hungry_share_q16']-left['hungry_share_q16'])*100/65536,
            satisfaction_pp=(right['satisfaction_q16']-left['satisfaction_q16'])*100/65536,
            cash_change=right['cash']-left['cash'])
    return data


def aggregate(rows):
    if not rows or len(rows)%2:
        raise ValueError('unpaired worlds')
    pairs=list(zip(rows[::2],rows[1::2]))
    if (len(set(r['seed'] for r in rows))!=len(pairs) or any(
            a['seed']!=b['seed'] or a['slot']!=b['slot'] or a['hunger']<=b['hunger']
            or (a['pressure'],b['pressure'])!=('higher','lower') for a,b in pairs)):
        raise ValueError('not one high/low pair per country')
    models={}
    for key in rows[0]['models']:
        def benefit(r):
            return r['gain'] if r['models'][key]['gain']>0 else 0.
        gains=[(benefit(a)+benefit(b))/2 for a,b in pairs]
        # Diagnostic only: never discard a world in the main estimate.
        omit={str(a['seed']):(sum(gains)-value)/(len(gains)-1)
              for (a,_),value in zip(pairs,gains) if len(gains)>1}
        models[key]=dict(**paired_interval(gains),omit_one_world=omit)
    result={}
    for h in ('30','90'):
        observations=[r['endpoints'][h] for r in rows]
        changes={}
        for k in ('severe_hunger','zero_territory','empty_treasury'):
            changes[k]=dict(new=sum(r['withdraw'][k] and not r['hold'][k] for r in observations),
                            resolved=sum(r['hold'][k] and not r['withdraw'][k] for r in observations),
                            both=sum(r['hold'][k] and r['withdraw'][k] for r in observations))
        result[h]=dict(same_rate=sum(r['same_rate'] for r in observations),warnings=changes,
                       less_population=sum(r['population_change']<0 for r in observations),
                       more_hunger=sum(r['hunger_pp']>0 for r in observations),
                       worse_satisfaction=sum(r['satisfaction_pp']<0 for r in observations),
                       more_cash=sum(r['cash_change']>0 for r in observations))
    return dict(endpoint_counts=result,offline_world_gain_q12=models,
                higher_minus_lower_q12=paired_interval([a['gain']-b['gain'] for a,b in pairs]))


def safety(args):
    report=reference(args)
    for r in report['rows']:
        path=args.branches/f"{r['seed']}-{r['day']}"/'group.json'
        if report['groups'][path.parent.name]!=digest(path):
            raise ValueError('different group')
        g=json.loads(path.read_text())
        if (g['seed'],g['day'])!=(r['seed'],r['day']):
            raise ValueError('wrong intervention identity')
        r['endpoints']=endpoints(g)
    if report['groups']!=lineage(args.branches):
        raise ValueError('changed groups')
    return dict(**report,summary=aggregate(report['rows']))


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    reference_args(cli)
    args=cli.parse_args()
    atomic(args.branches/'stress_safety.json',safety(args))