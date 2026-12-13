"""Training-only sampling around population changes, never serving future observations to AI."""
import json
from pathlib import Path
import sys
from collect import atomic,digest,split
from factorial import matched,records
from joint_windows import instruments
from packet_vectors import trajectory_inputs
from rank_panel import lock


def window(p,rows,days):
    seed,day = p['seed'],p['day']
    if split(seed)!='train':
        raise ValueError('expected training world')
    ids = instruments(p)
    if ids is None or day+90>days:
        return None
    times = list(range(day,day+91,5))
    if any(t not in rows for t in times):
        raise ValueError('missing population observation')
    reference = rows[day]
    if any(rows[t]['handle']!=reference['handle'] or rows[t]['slot']!=reference['slot'] for t in times):
        raise ValueError('different country in timeline')
    counts = [rows[t]['population'] for t in times]
    if any(type(n)!=int or n<0 for n in counts):
        raise ValueError('invalid population')
    if min(counts)==0:
        return None
    turnover = sum(abs(x-y) for x,y in zip(counts,counts[1:]))
    return dict(seed=seed,day=day,arms=len(p['actions']),indices=matched(p) or dict(hold=0,**ids),
                hunger=p['actions'][0][8],load=p['actions'][0][9],rules_population=counts,
                turnover=turnover,growth=counts[-1]-counts[0])


def select(options):
    selected = []
    # Each world contributes exactly one full packet. Broad stress cases
    # retain research, taxes, hold etc. even without a joint action.
    joint_worlds = {w['seed'] for w in options if 'joint' in w['indices']}
    joint_count = min(6,len(joint_worlds))
    if joint_count<3:
        raise ValueError('need three matched training worlds')
    roles = (['joint_growth','joint_pressure']*3)[:joint_count]+['stress']*(9-joint_count)
    for role in roles:
        eligible = [p for p in options if all(t['seed']!=p['seed'] for t in selected)
                    and ('joint' in p['indices'])==(role!='stress')]
        if not eligible:
            raise ValueError('not enough distinct training worlds per stratum')
        def key(p):
            priority = {'joint_growth':p['growth'],'joint_pressure':p['load'],
                        'stress':p['turnover']}[role]
            return -priority,-p['turnover'],-p['hunger'],p['seed'],p['day']
        selected.append(dict(min(eligible,key=key),role=role))
    return selected


def design(scan,folder,expected):
    parent = lock(folder,expected)
    _,source = trajectory_inputs(scan)
    data = json.loads(scan.read_bytes())
    if data['revision']!=parent['build'] or set(data['seeds']) & {int(k.split('-')[0]) for k in parent['groups']}:
        raise ValueError('different simulation or repeated parent world')
    rows = {seed:{r['day']:r for r in records(scan,seed) if r['day']>1} for seed in data['seeds']}
    options = [w for p in data['packets'] if (w:=window(p,rows[p['seed']],data['days']))]
    selected = select(options)
    return dict(strategy='population_v1',build=data['build'],revision=data['revision'],parent=expected,
                survey_sha256=source['survey_sha256'],logs=source['logs'],eligible=len(options),
                selected=selected,planned_processes=sum(w['arms']+1 for w in selected),process_budget=153,
                tools={n:digest(Path(__file__).with_name(n+'.py')) for n in
                       ('population_plan','survey','packet_vectors','collect','continuity','joint_windows')},
                training_only=True,release_authorized=False)


if __name__=='__main__':
    scan,folder,expected,out = sys.argv[1:]
    if Path(out).exists():
        raise ValueError('new plan path required')
    atomic(Path(out),design(Path(scan),Path(folder),expected))
    print(digest(Path(out)))