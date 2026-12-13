"""Prospective validation only: first eligible MOVE, never a future completion date."""
import json
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import sys
import time
import numpy as np
from collect import (atomic,check_seeds,digest,parse_survey,revision,run,target_slot)
from feature_spec import validate_packet,Q
from lane_head import validate_inputs


DOMAIN = 2
THRESHOLD = (9*Q+9)//10


def eligible(actions,baseline):
    x = np.array([r[4:] for r in actions],dtype=np.int64)
    validate_packet(x,[r[:3] for r in actions])
    validate_inputs(x)
    if baseline or x[0,80+DOMAIN]<THRESHOLD:
        return False
    return any(r[0]==4 and r[163]==Q and r[133+DOMAIN]==Q and r[148]==1024*(DOMAIN+1)
               for r in actions)


def first(seed,days,records):
    check_seeds([seed],2,set())
    schedule = [(1,s) for s in (1,2,3)]+[(d,target_slot(d)) for d in range(2,days+1) if d%5 in (2,3,4)]
    if days<5 or [(r['day'],r['slot']) for r in records]!=schedule:
        raise ValueError('incomplete prospective timeline')
    for row in records:
        if row['commands_rejected'] or row['handle']!=records[row['slot']-1]['handle']:
            raise ValueError('invalid country history')
        if row['day']==1 or not row['population']:
            if row['trace']:
                raise ValueError('unexpected empty-state packet')
            continue
        base,actions = parse_survey(row['trace'])
        if eligible(actions,base):
            return dict(seed=seed,day=row['day'],baseline=base,actions=actions)
    return None


def tool_hashes():
    return {k:digest(Path(__file__).with_name(k+'.py')) for k in ('progress_panel','collect','feature_spec',
        'lane_head','lane_validation','lane_train','train','late_train','continuity','scoring','food_context')}


def registration(models,project,build,seeds,days):
    path = models/'report.json'
    report = json.loads(path.read_bytes())
    check_seeds(seeds,2,{int(k.split('-')[0]) for k in report['groups']})
    weights = {k:digest(models/(k+'.pkml')) for k in ('linear','tiny','small')}
    if (type(days)!=int or days<5 or report['release_authorized'] is not False
            or any(report['models'][k]['sha']!=v for k,v in weights.items())
            or any(report['models'][k]['head']['domain']!=DOMAIN for k in ('tiny','small'))):
        raise ValueError('invalid frozen research models or horizon')
    return dict(build=revision(project,build),native=build,seeds=seeds,days=days,domain=DOMAIN,
                threshold=THRESHOLD,models=weights,report=digest(path),training_revision=report['revision'],
                tools=tool_hashes(),release_authorized=False,diagnostic_only=True)


def lock(root,sha,models,project):
    path = root/'protocol.json'
    spec = json.loads(path.read_bytes())
    if digest(path)!=sha or spec!=registration(models,project,spec['native'],spec['seeds'],spec['days']):
        raise ValueError('changed pre-registration')
    return spec


def read(folder,seed,days):
    raw = (folder/'survey.log').read_text(encoding='utf8',errors='replace')
    if 'SCRIPT ERROR:' in raw or ', 0 failures' not in raw or 'SOAK_FAMILY day=' in raw:
        raise ValueError('invalid control run')
    records = [json.loads(line[10:]) for line in raw.splitlines() if line.startswith('AI_SURVEY=')]
    return first(seed,days,records)


def scan(root,spec,godot,project):
    def observe(seed):
        folder = (root/'scan'/str(seed)).resolve()
        folder.mkdir(parents=True,exist_ok=False)
        (folder/'.ai-experiment').touch()
        env = {k:v for k,v in os.environ.items() if not k.startswith(('PK_AI_','PK_COUNTRY_AI_'))}
        env.update(PK_SAVE_DIR=folder.as_posix(),PK_COUNTRY_AI_MODE='ACTIVE',PK_AI_SURVEY='1',
                   PK_AI_SEED=str(seed),PK_AI_DAY=str(spec['days']),PK_AI_POLICY='RULES')
        with (folder/'survey.log').open('wb') as f:
            subprocess.run([godot,'--headless','--path',str(project),'--script',
                           'res://tests/game/country_ai_branch.gd'],env=env,stdout=f,
                           stderr=subprocess.STDOUT,check=True,timeout=180)
        packet = read(folder,seed,spec['days'])
        print(seed, None if packet is None else (packet['day'],len(packet['actions'])),flush=True)
    with ThreadPoolExecutor(3) as pool:
        list(pool.map(observe,spec['seeds']))


def selection(root,spec):
    logs,selected,missing = {},[],[]
    for seed in spec['seeds']:
        folder = root/'scan'/str(seed)
        logs[str(seed)] = digest(folder/'survey.log')
        packet = read(folder,seed,spec['days'])
        if packet is None:
            missing.append(seed)
        else:
            selected.append(packet)
    return dict(logs=logs,selected=selected,missing=missing,protocol=digest(root/'protocol.json'))


def capture(root,spec,godot,project,seconds):
    from types import SimpleNamespace
    if not 0<seconds<=1080:
        raise ValueError('invalid capture budget')
    deadline = time.monotonic()+seconds
    plan = selection(root,spec)
    if plan!=json.loads((root/'selection.json').read_bytes()):
        raise ValueError('changed prospective packet')
    args = SimpleNamespace(godot=godot,project=project,build=spec['native'],base_revision=spec['build'],
                           research=False,out=root/'validation')
    with ThreadPoolExecutor(3) as pool:
        jobs = [pool.submit(run,args,r['seed'],r['day'],deadline,r) for r in plan['selected']]
        for job in jobs:
            job.result()


if __name__=='__main__':
    action,directory,frozen,game,godot,token,*args = sys.argv[1:]
    root,models,project = map(Path,(directory,frozen,game))
    if action=='register':
        spec = registration(models,project,token,list(map(int,args[1:])),int(args[0]))
        root.mkdir(parents=True,exist_ok=False)
        atomic(root/'protocol.json',spec)
        print(digest(root/'protocol.json'))
    elif action=='scan':
        spec = lock(root,token,models,project)
        scan(root,spec,godot,project)
        atomic(root/'selection.json',selection(root,lock(root,token,models,project)))
    elif action=='capture':
        capture(root,lock(root,token,models,project),godot,project,int(args[0]))
    else:
        raise ValueError('unknown stage')