"""Replay frozen PKSV treatments; verify aggregate traces and inspect actual queue heads."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from collect import ROOT, atomic, digest, target_slot, revision
from train import paired_groups


from research_views import check_series, compare_views


def replay(args, group, arm, expected):
    day,slot = group.day,target_slot(group.day)
    handle=expected[0]['handle']
    env={k:v for k,v in os.environ.items() if not k.startswith(('PK_AI_','PK_COUNTRY_AI_'))}
    cmd=[args.godot,'--headless','--path',str(args.project),'--script',
         'res://tests/game/country_ai_research_probe.gd']
    with tempfile.TemporaryDirectory(dir=args.out) as tmp:
        folder=Path(tmp).resolve()
        (folder/'.ai-experiment').touch()
        save=folder/'manual_3.pksv'
        shutil.copyfile(args.folder/'manual_3.pksv',save)
        if digest(save)!=args.save_hash:
            raise ValueError('save fingerprint mismatch')
        env.update(PK_SAVE_DIR=folder.as_posix(),PK_AI_DAY=str(day),PK_AI_SEED=str(group.seed),
                   PK_AI_SLOT=str(slot),PK_AI_BRANCH_DAY=str(day),PK_AI_BRANCH_SLOT=str(slot),
                   PK_AI_BRANCH_ACTION=str(arm),PK_COUNTRY_AI_MODE='ACTIVE',PK_AI_PROBE_HANDLE=str(handle))
        log=args.out/f'arm{arm}.log'
        with log.open('wb') as f:
            subprocess.run(cmd,env=env,stdout=f,stderr=subprocess.STDOUT,check=True,timeout=120)
        text=log.read_text(encoding='utf8',errors='replace')
        if 'SCRIPT ERROR:' in text or ', 0 failures' not in text or digest(save)!=args.save_hash:
            raise ValueError('invalid research replay')
    def samples(prefix):
        return [json.loads(l[len(prefix):]) for l in text.splitlines() if l.startswith(prefix)]
    if samples('AI_SAMPLE=')!=expected:
        raise ValueError('replay differs from frozen intervention')
    views=samples('AI_RESEARCH=')
    return check_series(views,day,handle,group.targets[arm][1],group.x[arm,159])


def main(args):
    raw=json.loads((args.folder/'group.json').read_text())
    driver=args.project/'tests/game'
    identity=revision(args.project,args.build)
    if 'research_views' in raw:
        identity += ':rv1:'+digest(driver/'country_ai_research_probe.gd')
    if raw['build']!=identity:
        raise ValueError('changed driver or build')
    parts=paired_groups(args.folder.parent)
    group=next(g for g in parts[raw['split']] if (g.seed,g.day)==(raw['seed'],raw['day']))
    args.save_hash=raw['hash']
    args.out.mkdir(parents=True,exist_ok=False)
    baseline=replay(args,group,group.baseline,raw['arms'][group.baseline])
    atomic(args.out/'rules.json',baseline)
    comparisons=[]
    for arm,kind in enumerate(group.kinds):
        if kind!=4:
            continue
        views=replay(args,group,arm,raw['arms'][arm])
        atomic(args.out/f'arm{arm}.json',views)
        target=group.targets[arm][1]
        for a,b in zip(baseline,views):
            comparisons.append(dict(arm=arm,**compare_views(a,b,target)))
    if not comparisons:
        raise ValueError('no research alternatives')
    atomic(args.out/'comparison.json',dict(seed=group.seed,day=group.day,hash=args.save_hash,results=comparisons))


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('folder',type=Path)
    p.add_argument('out',type=Path)
    p.add_argument('--project',type=Path,default=ROOT/'Project/project-keynes')
    p.add_argument('--godot',required=True)
    p.add_argument('--build',required=True)
    main(p.parse_args())
