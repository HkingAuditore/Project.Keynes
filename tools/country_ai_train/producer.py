"""Replay training-only RULES trajectories to audit first technology-point production."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import subprocess
from collect import ROOT, atomic, digest, revision, target_slot
from survey import packets

PROBE=Path('tests/game/country_ai_building_probe.gd')
FIELDS=('units','pending_units','suspended_units','jobs_filled','jobs_required','output_per_day')


def observed(row):
    counts={key:0 for key in FIELDS}
    names=set()
    for item in row['rows']:
        if not item['id'] or item['id'] in names:
            raise ValueError('duplicate or empty producer')
        names.add(item['id'])
        for key in FIELDS:
            value=item[key]
            if type(value)!=int or value<0:
                raise ValueError('invalid production quantity')
            counts[key]+=value
        if (not (item['units'] or item['pending_units']) or item['suspended_units']>item['units']
                or (item['ready'] is not None)!=(item['pending_units']>0)
                or (item['ready'] is not None and (type(item['ready'])!=int or item['ready']<0))):
            raise ValueError('invalid construction')
    return counts


def analyze(seed,days,history,data):
    scan=packets(seed,days,history)
    handles=[r['handle'] for r in history[:3]]
    if (len(set(handles))!=3 or any(type(h)!=int or h<=0 for h in handles)
            or [(r['day'],r['handle']) for r in data]!=[(d,h) for d in range(2,days+1) for h in handles]):
        raise ValueError('incomplete or misordered production timeline')
    series={h:{} for h in handles}
    previous=0
    for day in range(2,days+1):
        start=3*(day-2)
        frame=data[start:start+3]
        generation=frame[0]['generation']
        seen=set()
        for row in frame:
            cells=row['cells']
            period=row['period']
            anchor=row['investment_start']
            if (any(type(row[k])!=int for k in ('day','handle','generation','period','investment_start','economy_day'))
                    or row['economy_day']!=day or generation<=previous or generation!=row['generation']
                    or not 0<=day-anchor<period or period!=frame[0]['period'] or anchor!=frame[0]['investment_start']
                    or not cells or any(type(c)!=int or c<0 for c in cells)
                    or len(set(cells))!=len(cells) or seen.intersection(cells)):
                raise ValueError('invalid committed country or cadence')
            seen.update(cells)
            # Ordinary review phase only, not proof of eligibility or a future
            # investment. Employment catch-up can trigger independent reviews.
            series[row['handle']][day]=dict(**observed(row),
                lead=min((cell-(day+1-anchor))%period for cell in cells))
        previous=generation
    countries=[]
    for slot,s in enumerate(series.values(),1):
        def first(key):
            return next((d for d,v in s.items() if v[key]),None)
        active=first('units')
        countries.append(dict(slot=slot,first_pending=first('pending_units'),first_active=active,
                              first_output=first('output_per_day'),
                              ordinary_phase=s[active-1]['lead']==0 if active and active>2 else None))
    choices=[]
    for packet in scan:
        d=packet['day']
        if d<=2 or d+10>days or not any(a[0]==4 for a in packet['actions']):
            continue
        slot=target_slot(d)
        first=countries[slot-1]['first_output']
        if first is not None and first<d:
            continue
        prior=series[handles[slot-1]][d-1]
        choices.append(dict(day=d,slot=slot,lead=prior['lead'],pending=prior['pending_units'],active=prior['units'],
                            move=any(a[0]==4 and a[-1]==4096 for a in packet['actions']),
                            first_output_days=first-d if first is not None and first<=d+10 else None))
    return dict(seed=seed,publications=len(data),countries=countries,choices=choices)


def summarize(results):
    summary={}
    for name,lo,hi in [('due',0,9),('later',10,float('inf'))]:
        rows=[row for r in results for row in r['choices'] if lo<=row['lead']<=hi]
        count=sum(r['first_output_days'] is not None for r in rows)
        summary[name]=dict(first_output=count,no_output=len(rows)-count,pending=sum(r['pending']>0 for r in rows))
    return summary


def read_log(path,prefix='AI_BUILD='):
    raw=path.read_bytes()
    text=raw.decode('utf8',errors='replace')
    if 'SCRIPT ERROR:' in text or 'ERROR:' in text or ', 0 failures' not in text:
        raise ValueError(f'failed observation: {path}')
    def records(prefix):
        return [json.loads(line[len(prefix):]) for line in text.splitlines() if line.startswith(prefix)]
    return records('AI_SURVEY='),records(prefix),hashlib.sha256(raw).hexdigest()


def replay_logs(args,driver,prefix,analyzer):
    raw=args.scan.read_bytes()
    data=json.loads(raw)
    seeds=data['seeds']
    if (not seeds or seeds!=sorted(set(seeds)) or any(type(s)!=int or s<=0 for s in seeds)
            or type(data['days'])!=int or data['days']<13):
        raise ValueError('invalid training timeline')
    source=ROOT/'Project/project-keynes'/driver
    identity=dict(revision=data['revision'],probe=digest(source))
    originals={}
    all_packets=[]
    for seed in seeds:
        history,_,sha=read_log(args.scan.parent/str(seed)/'survey.log')
        all_packets.extend(packets(seed,data['days'],history))
        originals[seed]=(history,sha)
    if all_packets!=data['packets']:
        raise ValueError('survey differs from original logs')
    def replay(seed):
        folder=(args.out/str(seed)).resolve()
        folder.mkdir()
        (folder/'.ai-experiment').touch()
        env={k:v for k,v in os.environ.items() if not k.startswith(('PK_AI_','PK_COUNTRY_AI_'))}
        env.update(PK_SAVE_DIR=folder.as_posix(),PK_COUNTRY_AI_MODE='ACTIVE',PK_AI_POLICY='RULES',
                   PK_AI_SURVEY='1',PK_AI_DAY=str(data['days']),PK_AI_SEED=str(seed),PK_AI_BUILD_FROM='2',
                   PK_AI_BUILD_HANDLES=','.join(str(r['handle']) for r in originals[seed][0][:3]))
        cmd=[args.godot,'--headless','--path',str(args.project),'--script','res://'+driver.as_posix()]
        with (folder/'probe.log').open('wb') as f:
            subprocess.run(cmd,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=180,check=True)
    manifest=args.out/'revision.json'
    if args.godot:
        def current():
            return dict(revision=revision(args.project,data['build']),probe=digest(args.project/driver))
        if current()!=identity:
            raise ValueError('project or probe differs from registration')
        args.out.mkdir(parents=True,exist_ok=False)
        with ThreadPoolExecutor(args.workers) as pool:
            list(pool.map(replay,seeds))
        if current()!=identity:
            raise ValueError('changed project or probe')
        atomic(manifest,identity)
    if json.loads(manifest.read_text())!=identity:
        raise ValueError('different probe or build')
    results=[]
    for seed in seeds:
        rows,samples,sha=read_log(args.out/str(seed)/'probe.log',prefix)
        if rows!=originals[seed][0]:
            raise ValueError('producer subscription changed RULES history')
        results.append(dict(**analyzer(seed,data['days'],rows,samples),probe_sha256=sha,rules_sha256=originals[seed][1]))
    return dict(**identity,survey_sha256=hashlib.sha256(raw).hexdigest(),training_only=True,release_authorized=False,
                results=results)


def run(args):
    result=replay_logs(args,PROBE,'AI_BUILD=',analyze)
    result['summary']=summarize(result['results'])
    return result


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('scan',type=Path)
    cli.add_argument('out',type=Path)
    cli.add_argument('--project',type=Path,default=ROOT/'Project/project-keynes')
    cli.add_argument('--godot',help='run new probes; omit to verify existing logs only')
    cli.add_argument('--workers',type=int,default=1)
    args=cli.parse_args()
    atomic(args.out/'producer.json',run(args))