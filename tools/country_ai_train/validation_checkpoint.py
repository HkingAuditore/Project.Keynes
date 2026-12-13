"""Seal registered PKSV checkpoints after a budget stop. Never score partial worlds."""
import argparse
import json
from pathlib import Path
import shutil
from collect import (atomic,check_origin,check_reference,check_window,digest,parse_trace,
                     registered_tasks,sample_log,target_slot)
from continuity import read,proof,verify_capture
from coverage_audit import pinned
from verify_land_network import inventory


def layout(names):
    fixed={'.ai-experiment','manual_3.pksv','snapshot.json','reference.json','save.log'}
    if not fixed<=names: raise ValueError('missing snapshot evidence')
    count=0
    while count<16 and {f'arm{count}.json',f'arm{count}.log'}<=names:
        fixed.update((f'arm{count}.json',f'arm{count}.log'))
        count+=1
    tail=names-fixed
    if not tail or tail=={'group.json'}: return count,None
    if count<16 and tail=={f'arm{count}.log'}: return count,f'arm{count}.log'
    raise ValueError('unexpected files, gaps or incomplete published group')


def inspect(folder,seed,day,build):
    names={f.name for f in folder.iterdir()}
    if ('.ai-experiment' not in names or any(not f.is_file() or f.is_symlink() for f in folder.iterdir())):
        raise ValueError('not a live validation directory')
    if 'snapshot.json' not in names:
        if not names<={'.ai-experiment','manual_3.pksv','save.log'}:
            raise ValueError('unbound arm evidence')
        return 0,False,sorted(names-{'.ai-experiment'})
    n,partial=layout(names)
    meta=json.loads((folder/'snapshot.json').read_bytes())
    if meta!=dict(seed=seed,day=day,schema=5,hash=digest(folder/'manual_3.pksv'),build=build):
        raise ValueError('snapshot identity mismatch')
    window=sample_log(folder/'save.log',folder/'reference.json')
    continuous=read(folder/'save.log',day)
    def check(rows):
        if ([r['day'] for r in rows]!=[day,day+30,day+90] or any(r['slot']!=target_slot(day) or
                r['handle']!=window[0]['handle'] or r['commands_rejected'] for r in rows)):
            raise ValueError('invalid endpoint')
    check(window)
    if any(row['trace'] for row in window): raise ValueError('not a RULES reference')
    packet=None
    for i in range(n):
        log=folder/f'arm{i}.log'
        rows=sample_log(log,folder/f'arm{i}.json')
        check(rows)
        base,pick,actions=parse_trace(rows[0]['trace'])
        if pick!=i or (packet is not None and packet!=(base,actions)):
            raise ValueError('different branch packet')
        packet=base,actions
        check_origin(window[0],rows[0])
        check_reference(window[0],rows[0],i==base)
        if i==base:
            proof(continuous,read(log,day),day)
            check_window(window,rows)
    complete='group.json' in names
    if complete:
        group=json.loads((folder/'group.json').read_bytes())
        verify_capture(folder,group)
        if n!=len(group['arms']) or group['split']!='validation': raise ValueError('incorrect group size or split')
    elif packet and n>=len(packet[1]): raise ValueError('unpublished complete arm set')
    return n,complete,[partial] if partial else []


def seal(source,protocol,sha,log):
    spec=json.loads(pinned(protocol,sha))
    jobs=registered_tasks(protocol,sha,spec['build'])
    names={f'{s}-{d}' for s,d in jobs}
    text=log.read_text(encoding='utf8',errors='replace')
    last=text.strip().splitlines()[-1] if text.strip() else ''
    if not (last.startswith('subprocess.TimeoutExpired:') or last.startswith('TimeoutError:')):
        raise ValueError('requires a recorded budget stop, not a failed simulation')
    files=inventory(source)
    if not files or any(not p.is_dir() or p.is_symlink() or p.name not in names for p in source.iterdir()):
        raise ValueError('unregistered or empty capture')
    counts={};complete=[];interrupted=[]
    for s,d in jobs:
        key=f'{s}-{d}'
        folder=source/key
        if not folder.exists(): continue
        n,done,tail=inspect(folder,s,d,spec['build'])
        counts[key]=n
        if done: complete.append(key)
        for file in tail:
            if file.endswith('.log'):
                content=(folder/file).read_text(encoding='utf8',errors='replace')
                if any(x in content for x in ('SCRIPT ERROR:','[FAIL]',', 0 failures')):
                    raise ValueError('cannot treat completed or failed process as truncated')
            interrupted.append(key+'/'+file)
    if inventory(source)!=files or len(complete)==len(names): raise ValueError('changed or already complete')
    return dict(protocol=sha,stop_log=digest(log),files=files,arms=counts,complete=complete,
                interrupted=interrupted,remaining=sorted(names-set(complete)),release_authorized=False)


def copy_verified(source,dest,spec):
    if dest.exists() or dest.resolve().is_relative_to(source.resolve()) or inventory(source)!=spec['files']:
        raise ValueError('fresh destination and unchanged archive required')
    keep={k:v for k,v in spec['files'].items() if k not in spec['interrupted']}
    dest.mkdir(exist_ok=False)
    for key in keep:
        target=dest/key
        target.parent.mkdir(exist_ok=True)
        shutil.copyfile(source/key,target)
    if inventory(dest)!=keep or inventory(source)!=spec['files']: raise ValueError('copy changed')


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for key in ('source','protocol','sha','log','manifest'):
        cli.add_argument(key,type=str.lower if key=='sha' else Path)
    cli.add_argument('--stage',nargs=2,metavar=('MANIFEST_SHA','FRESH_FOLDER'))
    args=cli.parse_args()
    record=seal(args.source,args.protocol,args.sha,args.log)
    if args.stage:
        sha,folder=args.stage
        if record!=json.loads(pinned(args.manifest,sha.lower())): raise ValueError('changed checkpoint')
        copy_verified(args.source,Path(folder),record)
    else:
        if args.manifest.exists() or args.manifest.resolve().is_relative_to(args.source.resolve()):
            cli.error('new checkpoint manifest outside archive required')
        atomic(args.manifest,record)
        print(digest(args.manifest))
