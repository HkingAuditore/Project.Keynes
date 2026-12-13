"""Conditional validation only. Lock worlds and first-match rule before observation."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
import time
import numpy as np
from collect import atomic,check_seeds,digest,parse_survey,revision,run,target_slot
from factorial import matched
from feature_spec import validate_packet
from rank_panel import lock,score
from train import lineage,paired_groups


def register(folder,sha,seeds,days):
    spec = lock(folder,sha)
    check_seeds(seeds,days,set(spec['seeds'])|{int(k.split('-')[0]) for k in spec['groups']})
    if len(seeds)<3 or days<5:
        raise ValueError('insufficient validation horizon')
    return dict(build=spec['build'],parent=sha,seeds=seeds,days=days,release_authorized=False,
                selection='first exact four-arm packet per world; first three eligible seeds in ascending order',
                sources={k:digest(Path(__file__).with_name(k+'.py')) for k in ('rank_matched','rank_panel','joint_windows')})


def first(seed,days,rows):
    schedule = [(1,i) for i in (1,2,3)]+[(d,target_slot(d)) for d in range(2,days+1) if d%5 in (2,3,4)]
    if [(r['day'],r['slot']) for r in rows]!=schedule:
        raise ValueError('incomplete validation timeline')
    picked = None
    for r in rows:
        if r['commands_rejected'] or r['handle']!=rows[r['slot']-1]['handle']:
            raise ValueError('invalid validation trajectory')
        if r['day']==1 or not r['population']:
            if r['trace']:
                raise ValueError('unexpected empty-world decision')
            continue
        base,actions = parse_survey(r['trace'])
        validate_packet(np.array([a[4:] for a in actions]),[a[:3] for a in actions])
        packet = dict(seed=seed,day=r['day'],actions=actions,baseline=base)
        if picked is None and matched(packet):
            picked = packet
    return picked


def observe(args,seed):
    path = (args.root/'scan'/str(seed)).resolve()
    path.mkdir(parents=True)
    (path/'.ai-experiment').touch(exist_ok=False)
    env = {k:v for k,v in os.environ.items() if not k.startswith(('PK_AI_','PK_COUNTRY_AI_'))}
    env.update(PK_SAVE_DIR=path.as_posix(),PK_COUNTRY_AI_MODE='ACTIVE',PK_AI_SURVEY='1',
               PK_AI_SEED=str(seed),PK_AI_DAY=str(args.days),PK_AI_POLICY='RULES')
    with (path/'survey.log').open('xb') as f:
        subprocess.run([args.godot,'--headless','--path',str(args.project),'--script',
                        'res://tests/game/country_ai_branch.gd'],env=env,check=True,timeout=180,
                       stdout=f,stderr=subprocess.STDOUT)


def selection(root,protocol):
    spec = json.loads(protocol.read_bytes())
    logs,choices = {},[]
    for seed in spec['seeds']:
        path = root/'scan'/str(seed)/'survey.log'
        logs[str(seed)] = digest(path)
        data = path.read_text(encoding='utf8',errors='replace')
        if 'SCRIPT ERROR:' in data or ', 0 failures' not in data:
            raise ValueError('invalid validation run')
        rows = [json.loads(l[10:]) for l in data.splitlines() if l.startswith('AI_SURVEY=')]
        packet = first(seed,spec['days'],rows)
        if packet:
            choices.append(packet)
    if len(choices)<3:
        raise ValueError('too few matches; do not substitute worlds')
    return dict(protocol=digest(protocol),eligible=[p['seed'] for p in choices],logs=logs,
                selected=choices[:3],release_authorized=False)


def verify(args,protocol):
    if not args.sha or digest(protocol)!=args.sha:
        raise ValueError('validation protocol drift')
    spec = register(args.folder,args.parent,args.seeds,args.days)
    if json.loads(protocol.read_bytes())!=spec:
        raise ValueError('changed registration')
    return spec


def main(args):
    protocol = args.root/'protocol.json'
    plan = args.root/'selection.json'
    if args.stage=='register':
        spec = register(args.folder,args.parent,args.seeds,args.days)
        args.root.mkdir()
        atomic(protocol,spec)
        print(digest(protocol))
        return
    spec = verify(args,protocol)
    extra = args.root/'branches'
    if args.stage!='audit':
        args.base_revision = revision(args.project,args.build)
        if spec['build']!=args.base_revision:
            raise ValueError('incorrect simulator')
    if args.stage=='scan':
        with ThreadPoolExecutor(3) as pool:
            list(pool.map(lambda s:observe(args,s),args.seeds))
        if revision(args.project,args.build)!=args.base_revision or verify(args,protocol)!=spec:
            raise ValueError('changed simulator or inputs')
        atomic(plan,selection(args.root,protocol))
        print(digest(plan))
        return
    if not args.plan or digest(plan)!=args.plan or json.loads(plan.read_bytes())!=selection(args.root,protocol):
        raise ValueError('modified validation sample')
    selected = json.loads(plan.read_bytes())['selected']
    if args.stage=='collect':
        args.research,args.out = False,extra
        deadline = time.monotonic()+args.seconds
        with ThreadPoolExecutor(3) as pool:
            jobs = [pool.submit(run,args,p['seed'],p['day'],deadline,p) for p in selected]
            for job in jobs:
                job.result()
        return
    before = lineage(extra)
    expected = {f"{p['seed']}-{p['day']}":p for p in selected}
    if set(before)!=set(expected) or {p.name for p in extra.iterdir() if p.is_dir()}!=set(expected):
        raise ValueError('missing or unexpected panel')
    for key,p in expected.items():
        raw = json.loads((extra/key/'group.json').read_bytes())
        if (not (extra/key/'.ai-experiment').is_file() or raw['build']!=spec['build']
                or any(raw[k]!=v for k,v in p.items())):
            raise ValueError('wrong live group')
    parts = paired_groups(extra)
    if parts['train'] or parts['test'] or len(parts['validation'])!=3:
        raise ValueError('unexpected conditional validation split')
    result = score(parts['validation'],args.folder,lock(args.folder,args.parent),extra)
    if verify(args,protocol)!=spec or lineage(extra)!=before or digest(plan)!=args.plan:
        raise ValueError('inputs changed during audit')
    atomic(args.root/'report.json',dict(forced_scores=result,added=before,conditional_validation_only=True,
                                       protocol=args.sha,plan=args.plan,release_authorized=False))


if __name__=='__main__':
    cli = argparse.ArgumentParser()
    cli.add_argument('stage',choices=('register','scan','collect','audit'))
    cli.add_argument('root',type=Path)
    cli.add_argument('folder',type=Path)
    cli.add_argument('parent')
    cli.add_argument('days',type=int)
    cli.add_argument('seeds',type=int,nargs='+')
    cli.add_argument('--project',type=Path)
    for field in ('godot','build','sha','plan'):
        cli.add_argument('--'+field)
    cli.add_argument('--seconds',type=int,default=1080,choices=range(1,1081),metavar='SECONDS')
    main(cli.parse_args())