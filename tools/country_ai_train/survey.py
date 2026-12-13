"""Locate expensive counterfactuals using unlabeled RULES observations, training seeds only."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
import numpy as np
from collect import atomic, parse_survey, revision, split, target_slot
from feature_spec import SCHEMA, validate_packet


def packets(seed,days,records):
    if split(seed)!='train' or days<5:
        raise ValueError('survey requires a training seed and at least five days')
    expected=[(1,i) for i in (1,2,3)]+[(d,target_slot(d)) for d in range(2,days+1) if d%5 in (2,3,4)]
    if [(r['day'],r['slot']) for r in records]!=expected:
        raise ValueError('missing, duplicate or unscheduled survey record')
    result=[]
    for row in records:
        if row['commands_rejected'] or row['handle']!=records[row['slot']-1]['handle']:
            raise ValueError('rejected command or changed handle')
        if row['day']==1 or not row['population']:
            if row['trace']:
                raise ValueError('unexpected survey at startup or missing population')
            continue
        baseline,actions=parse_survey(row['trace'])
        x=np.array([r[4:] for r in actions],dtype=np.int64)
        validate_packet(x,[r[:3] for r in actions])
        result.append(dict(feature_schema=SCHEMA,seed=seed,day=row['day'],baseline=baseline,actions=actions))
    if not result:
        raise ValueError('no usable decisions')
    return result


def observe(args,seed):
    if split(seed)!='train':
        raise ValueError('non-training seed')
    folder=(args.out/str(seed)).resolve()
    folder.mkdir(parents=True,exist_ok=False)
    (folder/'.ai-experiment').touch()
    env={k:v for k,v in os.environ.items() if not k.startswith(('PK_AI_','PK_COUNTRY_AI_'))}
    env.update(PK_SAVE_DIR=folder.as_posix(),PK_COUNTRY_AI_MODE='ACTIVE',PK_AI_SURVEY='1',
               PK_AI_SEED=str(seed),PK_AI_DAY=str(args.days),PK_AI_POLICY='RULES')
    cmd=[args.godot,'--headless','--path',str(args.project),'--script','res://tests/game/country_ai_branch.gd']
    log=folder/'survey.log'
    with log.open('wb') as f:
        subprocess.run(cmd,env=env,check=True,timeout=180,stdout=f,stderr=subprocess.STDOUT)
    text=log.read_text(encoding='utf8',errors='replace')
    if 'SCRIPT ERROR:' in text or ', 0 failures' not in text:
        raise ValueError(f'invalid survey: {log}')
    records=[json.loads(l[10:]) for l in text.splitlines() if l.startswith('AI_SURVEY=')]
    data=packets(seed,args.days,records)
    print(seed,len(data),'decisions',flush=True)
    return data


def main():
    p=argparse.ArgumentParser()
    p.add_argument('--godot',required=True)
    p.add_argument('--project',type=Path,required=True)
    p.add_argument('--build',required=True)
    p.add_argument('--days',type=int,default=364)
    p.add_argument('--workers',type=int,default=1)
    p.add_argument('--seeds',type=int,nargs='+',required=True)
    p.add_argument('--out',type=Path,required=True)
    args=p.parse_args()
    if len(set(args.seeds))!=len(args.seeds) or any(split(s)!='train' for s in args.seeds) or args.days<5:
        p.error('unique training seeds and at least five days required')
    args.out.mkdir(parents=True,exist_ok=False)
    identity = revision(args.project, args.build)
    with ThreadPoolExecutor(args.workers) as pool:
        data=[item for group in pool.map(lambda s:observe(args,s),sorted(args.seeds)) for item in group]
    if revision(args.project, args.build) != identity:
        raise ValueError('project changed during survey')
    atomic(args.out/'survey.json',dict(build=args.build, revision=identity, days=args.days,
                                       seeds=sorted(args.seeds), packets=data))


if __name__=='__main__':
    main()
