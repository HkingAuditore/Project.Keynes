"""Pre-register matched fiscal interventions from continuous training worlds."""
import json
import sys
from pathlib import Path
from collect import atomic, digest
from joint_windows import instruments
from packet_vectors import trajectory_inputs


def matched(packet):
    singles = instruments(packet)
    if not singles:
        return None
    actions = packet['actions']
    joint = actions[0].copy()
    joint[0],joint[124],joint[128] = 6,0,-82
    if actions.count(joint)>1:
        raise ValueError('duplicate joint policy')
    if joint in actions:
        return dict(hold=0,**singles,joint=actions.index(joint))


def records(scan,seed):
    log = scan.parent/str(seed)/'survey.log'
    return [json.loads(l[10:]) for l in log.read_text(encoding='utf8',errors='replace').splitlines()
            if l.startswith('AI_SURVEY=')]


def design(scan,models):
    data = json.loads(scan.read_bytes())
    _,proof = trajectory_inputs(scan)
    choices = {}
    for p in data['packets']:
        ids = matched(p)
        if ids and p['day']+90<=data['days']:
            choices.setdefault(p['seed'],[]).append(dict(seed=p['seed'],day=p['day'],
                                      arms=len(p['actions']),indices=ids,hunger=p['actions'][0][8]))
    # Spread initial hunger without inspecting future outcomes or forecasts.
    selected = []
    for target in (90,230,120,200,150,170):
        options = [p for rows in choices.values() for p in rows]
        if not options:
            break
        pick = min(options,key=lambda p:(abs(p['hunger']-target),p['seed'],p['day']))
        selected.append(pick)
        del choices[pick['seed']]
    if len(selected)<3:
        raise ValueError('insufficient matched worlds')
    cost = sum(1+p['arms'] for p in selected)
    return dict(strategy='fiscal_factorial_v1',build=data['build'],revision=data['revision'],
                survey_sha256=proof['survey_sha256'],logs=proof['logs'],selected=selected,
                models={k:digest(models/(k+'.pkml')) for k in ('linear','tiny','small')},
                planned_processes=cost,process_budget=cost,release_authorized=False)


if __name__=='__main__':
    scan,models,path = map(Path,sys.argv[1:])
    if path.exists():
        raise ValueError('existing registration')
    atomic(path,design(scan,models))
    print(digest(path))