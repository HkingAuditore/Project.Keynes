"""Compare a real cold-loaded rule branch to the uninterrupted committed timeline."""
import argparse
import hashlib
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import shutil
import subprocess
from collect import atomic, digest, parse_trace, sample_log, split, target_slot

TRADE=('trade_topology_hash','trade_topology_generation','trade_plan_phase','trade_scan_cursor',
       'trade_scan_total','trade_route_cursor','trade_completed_scans','trade_ready_candidates',
       'trade_active_key_count','trade_route_search_active','trade_escrow_cash','trade_transit_goods',
       'owner_working_capital_reserved','approximation_cooldown_epochs_left',
       'investment_sparse_runtime_disabled')
DOMAINS={'CLIMATE','COUNTRY','ECONOMY','EFFECT','EVENTS','IDEOLOGY','MODIFIER','TRIGGER_INPUT'}


def read(log,day):
    text=log.read_text(encoding='utf8',errors='replace')
    if 'SCRIPT ERROR:' in text or ', 0 failures' not in text:
        raise ValueError(f'failed replay {log}')
    def rows(tag):
        items=[json.loads(l[len(tag):]) for l in text.splitlines() if l.startswith(tag)]
        if [r['day'] for r in items]!=list(range(day,day+91)):
            raise ValueError('missing or reordered replay day')
        return items
    result=[]
    for record,stats in zip(rows('AI_CONTINUITY='),rows('AI_TRADE=')):
        domains=record['domains']
        if (set(domains)!=DOMAINS or any(not v['hash'] or not v['scope'] or v['state_day']!=record['day']
                                       for v in domains.values()) or not record['economy'] or not record['ai']):
            raise ValueError('invalid committed hashes')
        if not isinstance(stats['trade'].get('investment_sparse_runtime_disabled'), bool):
            raise ValueError('invalid investment fallback observation')
        if any(stats['trade'].get(k) is None for k in TRADE):
            raise ValueError('missing trade planner observation')
        # command_hash counts the current process only, not the continuation.
        result.append(dict(day=record['day'],ai=record['ai'],whole_economy=record['economy'],
                           **domains,**{k:stats['trade'][k] for k in TRADE}))
    return result


def proof(before,after,day):
    expected=list(range(day,day+91))
    def hashes(rows):
        if [r['day'] for r in rows]!=expected:
            raise ValueError('incomplete daily evidence')
        return [hashlib.sha256(json.dumps(r,sort_keys=True,separators=(',',':'),allow_nan=False).encode()).hexdigest()
                for r in rows]
    original,restored=hashes(before),hashes(after)
    for a,b in zip(before,after):
        if a!=b:
            keys=sorted(k for k in a.keys()|b.keys() if a.get(k)!=b.get(k))
            raise ValueError(f"RULES diverged day {a['day']}: {keys}")
    return dict(start=day,continuous=original,restored=restored)


def check_proof(evidence,day):
    if not isinstance(evidence,dict) or evidence.get('start')!=day:
        raise ValueError('missing replay evidence')
    hashes=evidence.get('continuous')
    if (not isinstance(hashes,list) or len(hashes)!=91 or hashes!=evidence.get('restored')
            or any(not isinstance(v,str) or len(v)!=64 or set(v)-set('0123456789abcdef') for v in hashes)
            or len(set(hashes))!=91):
        raise ValueError('corrupt replay evidence')


def verify_capture(folder, group):
    """A resumed experiment must still agree with the immutable observations."""
    meta = json.loads((folder/'snapshot.json').read_text())
    keys = ('seed', 'day', 'schema', 'build', 'hash')
    if (meta != {key: group[key] for key in keys} or meta['schema'] != 5
            or digest(folder/'manual_3.pksv') != meta['hash']):
        raise ValueError(f'capture identity mismatch: {folder}')
    day = meta['day']
    reference = sample_log(folder/'save.log', folder/'reference.json')
    if group['window'] != reference or group['reference'] != reference[0]:
        raise ValueError(f'continuous observations changed: {folder}')
    base = group['baseline']
    if not 0 <= base < len(group['arms']) or len(group['arms']) != len(group['actions']):
        raise ValueError('missing captured baseline or arm')
    for i, arm in enumerate(group['arms']):
        log = folder/f'arm{i}.log'
        if (arm != sample_log(log, folder/f'arm{i}.json')
                or parse_trace(arm[0]['trace']) != (base, i, group['actions'])):
            raise ValueError(f'captured intervention changed: {log}')
    restored = read(folder/f'arm{base}.log', day)
    if proof(read(folder/'save.log', day), restored, day) != group['continuity']:
        raise ValueError(f'capture replay evidence changed: {folder}')


def check_capture_set(directory):
    # Data frozen by completion_data has group JSON only. Live capture roots
    # must not silently lose failed checkpoints just because glob skips them.
    markers = list(directory.glob('*/.ai-experiment'))
    if not markers:
        if any(directory.glob('*/snapshot.json')):
            raise ValueError('missing capture markers')
        return
    folders = {p.parent for p in markers}
    for pattern in ('*/snapshot.json', '*/group.json', '*/no_choice.json'):
        if any(path.parent not in folders for path in directory.glob(pattern)):
            raise ValueError('mixed frozen and live captures')
    for folder in sorted(folders):
        paired, hold = folder/'group.json', folder/'no_choice.json'
        if paired.exists() == hold.exists():
            raise ValueError(f'incomplete or ambiguous experiment: {folder}')
        group = json.loads((paired if paired.exists() else hold).read_text())
        if (len(group['actions']) == 1) != hold.exists():
            raise ValueError('misclassified no-choice experiment')
        verify_capture(folder, group)


def compare(root,day):
    a,b=[read(root/name/'run.log',day) for name in ('continuous','resume')]
    first={}
    for x,y in zip(a,b):
        for key in x:
            if x[key]!=y[key] and key not in first:
                first[key]=dict(day=x['day'],continuous=x[key],restored=y[key])
    atomic(root/'comparison.json',dict(start=day,days=len(a),first_differences=first,ok=not first))
    if first:
        raise ValueError(f'cold replay divergence from day {min(d["day"] for d in first.values())}: {list(first)}')


def check_packet(seed, day, records, samples):
    from survey import packets
    expected = packets(seed, day+90, records)
    matches = [p for p in expected if p['day'] == day]
    if len(samples) != 3:
        raise ValueError('missing restored intervention endpoints')
    baseline, selected, actions = parse_trace(samples[0]['trace'])
    if (len(matches) != 1 or baseline != selected or baseline != matches[0]['baseline']
            or actions != matches[0]['actions']):
        raise ValueError('cold restore changed candidate features, targets or ordering')
    endpoints = [dict(r, trace='') for r in records if r['day'] in (day, day+30, day+90)]
    if endpoints != [dict(r, trace='') for r in samples]:
        raise ValueError('cold restore changed observed outcomes')
    return dict(seed=seed, day=day, baseline=baseline, candidates=len(actions), features=len(actions)*160)


def replay(args):
    day=args.day
    if args.verify_packet and split(args.seed) != 'train':
        raise ValueError('candidate surveys require a training world')
    slot=target_slot(day)
    root=args.out.resolve()
    root.mkdir(parents=True,exist_ok=False)
    def run(mode):
        folder=root/mode
        folder.mkdir()
        (folder/'.ai-experiment').touch()
        env={k:v for k,v in os.environ.items() if not k.startswith(('PK_AI_','PK_COUNTRY_AI_'))}
        env.update(PK_SAVE_DIR=folder.as_posix(),PK_AI_SLOT=str(slot),PK_AI_SEED=str(args.seed),
                   PK_COUNTRY_AI_MODE='ACTIVE',PK_AI_POLICY='RULES',PK_GOLDEN_DOMAINS='1',
                   PK_AI_DAY=str(day+90 if mode=='continuous' else day),PK_AI_COMPARE_FROM=str(day))
        if mode=='continuous' and args.verify_packet:
            env['PK_AI_SURVEY']='1'
        if mode=='resume':
            src=root/'save'/'manual_3.pksv'
            shutil.copyfile(src,folder/src.name)
            env.update(PK_AI_BRANCH_DAY=str(day),PK_AI_BRANCH_SLOT=str(slot),PK_AI_BRANCH_ACTION=str(args.baseline))
        script='country_ai_branch' if mode=='save' else 'country_ai_continuity'
        cmd=[args.godot,'--headless','--path',str(args.project),'--script',f'res://tests/game/{script}.gd']
        log=folder/'run.log'
        with log.open('wb') as f:
            subprocess.run(cmd,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=180,check=True)
        text=log.read_text(encoding='utf8',errors='replace')
        if 'SCRIPT ERROR:' in text or ', 0 failures' not in text:
            raise ValueError(f'invalid run: {log}')
        if mode=='resume':
            samples=[json.loads(l[10:]) for l in text.splitlines() if l.startswith('AI_SAMPLE=')]
            if (digest(src)!=digest(folder/src.name) or [r['day'] for r in samples]!=[day,day+30,day+90]
                    or parse_trace(samples[0]['trace'])[:2]!=(args.baseline,args.baseline)):
                raise ValueError('not a restored RULES branch')
    with ThreadPoolExecutor(2) as pool:
        continuous=pool.submit(run,'continuous')
        run('save')
        run('resume')
        continuous.result()
    verify_replay(root, day, args.seed, args.verify_packet)


def verify_replay(root, day, seed, verify_packet):
    packet_error = None
    if verify_packet:
        lines=(root/'continuous/run.log').read_text(encoding='utf8',errors='replace').splitlines()
        records=[json.loads(l[10:]) for l in lines if l.startswith('AI_SURVEY=')]
        samples=sample_log(root/'resume/run.log')
        try:
            evidence = check_packet(seed,day,records,samples)
        except ValueError as exc:
            packet_error = exc
            evidence = dict(seed=seed, day=day, error=str(exc))
        atomic(root/'packet.json',dict(evidence,ok=packet_error is None))
    # Always report the first differing domain even if an endpoint also drifted.
    compare(root,day)
    if packet_error is not None:
        raise packet_error


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--godot',required=True)
    p.add_argument('--project',type=Path,required=True)
    p.add_argument('--seed',type=int,required=True)
    p.add_argument('--day',type=int,required=True)
    p.add_argument('--baseline',type=int,choices=(0,1),required=True)
    p.add_argument('--out',type=Path,required=True)
    p.add_argument('--verify-packet',action='store_true')
    replay(p.parse_args())
