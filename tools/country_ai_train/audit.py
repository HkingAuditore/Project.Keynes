"""Match actual game traces against frozen counterfactual groups and PKML bytes."""
import argparse
import csv
import json
from pathlib import Path
import struct
import numpy as np
from benchmark import check_trace, check_origins, check_run, read_trial
from collect import atomic, digest, target_slot
from scoring import preferences, weights
from content_identity import source_bound
from train import AccumulatorRelative, HoldRelative, DIMS, dataset, lineage, paired_groups, encode, infer, utility


def decode(blob):
    # Only accept canonical training exports. Re-encoding checks little-endian
    # payload length, file hash, format and schema without trusting header sizes.
    if not 668<=len(blob)<=65536:
        raise ValueError('invalid PKML length')
    version,=struct.unpack_from('<I',blob,4)
    if version not in (1,2,3):
        raise ValueError('invalid PKML version')
    count,margin=struct.unpack_from('<II',blob,12)
    dims={1:(160,32),3:DIMS['tiny'],4:DIMS['small']}.get(count)
    bounds=np.frombuffer(blob,dtype='<i2',count=320,offset=20).reshape(2,160)
    if not dims or margin>65535 or (bounds[0]>bounds[1]).any():
        raise ValueError('invalid PKML metadata')
    layers=[]
    offset=660
    for a,b in zip(dims,dims[1:]):
        end=offset+12+b*(4+a)
        if end>len(blob)-8:
            raise ValueError('truncated layer')
        n,m,shift=struct.unpack_from('<III',blob,offset)
        if (n,m)!=(a,b) or not 1<=shift<=24:
            raise ValueError('invalid layer')
        bias=np.frombuffer(blob,dtype='<i4',count=b,offset=offset+12)
        w=np.frombuffer(blob,dtype='i1',count=a*b,offset=offset+12+4*b).reshape(b,a)
        layers.append((w,bias,shift))
        offset=end
    if version==3:
        layers=AccumulatorRelative(layers)
    elif version==2:
        layers=HoldRelative(layers)
    if encode(layers,bounds,margin)!=blob:
        raise ValueError('noncanonical or corrupt PKML')
    return layers,bounds,margin


def verify_predictions(x, baseline, targets, row, profile, mode, model):
    layers,bounds,margin=model
    reason=check_trace(row['trace'],mode,profile,margin,relative=isinstance(layers,HoldRelative))
    header,*blocks=row['trace'].split(';')
    base,pick,best=map(int,header.split()[:3])
    candidates=[list(map(int,b.split())) for b in blocks]
    if base!=baseline or [tuple(r[:3]) for r in candidates]!=list(targets):
        raise ValueError('candidate packet mismatch')
    expected=infer(layers,x)
    if not np.array_equal(expected,[r[4:] for r in candidates]):
        raise ValueError('integer predictions differ from branch features')
    outside=np.flatnonzero(((x<bounds[0])|(x>bounds[1])).any(0)).tolist()
    if bool(outside)!=(reason=='unsupported'):
        raise ValueError('support decision mismatch')
    return dict(reason=reason,baseline=base,best=best,selected=pick,margin=margin,outside=outside,
                scores=[r[3] for r in candidates], verified_outputs=int(expected.size))


def verify(group,row,profile,mode,model):
    checked=verify_predictions(group.x,group.baseline,group.targets,row,profile,mode,model)
    base,pick,best=checked['baseline'],checked['selected'],checked['best']
    actual=utility(group.y)
    scores=checked['scores']
    a,b=np.triu_indices(len(scores),1)
    delta=np.sign(actual[a]-actual[b])
    pred=np.sign(np.array(scores)[a]-np.array(scores)[b])
    pairs=delta!=0
    return dict(day=group.day,slot=target_slot(group.day),**checked,informative_pairs=int(pairs.sum()),
                tied_pairs=int((pairs & (pred==0)).sum()),
                pair_accuracy=float(np.mean((delta*pred)[pairs]*.5+.5)) if pairs.any() else None,
                best_regret=float(actual.max()-actual[best]),
                selected_regret=float(actual.max()-actual[pick]),
                gain_vs_rules=float(actual[pick]-actual[base]))


def rows(folder):
    files=list(folder.glob('country_ai_record_*.csv'))
    if len(files)!=1:
        raise ValueError('expected one recording')
    with files[0].open(encoding='utf-8-sig') as f:
        return list(csv.DictReader(f))


def check_lineage(groups, models):
    manifest = json.loads((models/'report.json').read_text())
    hashes = lineage(groups)
    if not hashes or manifest.get('input_sha256') != hashes:
        raise ValueError('training groups changed or missing training lineage')
    for name in ('linear','tiny','small'):
        if manifest.get(name,{}).get('sha256') != digest(models/(name+'.pkml')):
            raise ValueError('training model changed')


def audit(groups, models, benchmark, *, training_probe=False):
    # A training-world diagnostic never qualifies as a split evaluation.
    parts=paired_groups(groups) if training_probe else dataset(groups)
    if training_probe and (parts['test'] or parts['validation'] or not parts['train']):
        raise ValueError('training probe requires exclusively training worlds')
    report=json.loads((benchmark/'paired.json').read_text())
    seeds=[trial['seed'] for trial in report['trials']]
    if len(set(seeds))!=len(seeds) or set(map(str,seeds))!={p.name for p in benchmark.iterdir() if p.is_dir() and p.name.isdecimal()}:
        raise ValueError('duplicate or unfinished paired trials')
    if training_probe and set(seeds)!={g.seed for g in parts['train']}:
        raise ValueError('training probe requires exact paired seed coverage')
    if not training_probe:
        check_lineage(groups, models)
    bound = {source_bound(json.loads(p.read_text())['build'], report)
             for p in groups.glob('*/group.json')}
    if len(bound) != 1:
        raise ValueError('ambiguous paired source identity')
    results=[]
    for trial in report['trials']:
        seed=trial['seed']
        root=benchmark/str(seed)
        log=(root/'rules'/'stdout.log').read_text(encoding='utf8',errors='replace')
        check_run(log,'rules',report['days'],seed)
        table=preferences(log)
        if table!=trial['preferences']:
            raise ValueError('rules catalog changed')
        _,rules=read_trial(root/'rules',report['days'],'RULES',table)
        check_origins(groups,seed,rules)
        for name in ('shadow','linear','tiny','small'):
            path=models/('tiny.pkml' if name=='shadow' else name+'.pkml')
            if trial[name]['model']!=digest(path):
                raise ValueError('paired model changed')
            model=decode(path.read_bytes())
            log=(root/name/'stdout.log').read_text(encoding='utf8',errors='replace')
            check_run(log,name,report['days'],seed)
            if preferences(log)!=table:
                raise ValueError('paired catalog changed')
            mode='SHADOW' if name=='shadow' else 'HYBRID'
            summary,records=read_trial(root/name,report['days'],mode,table,model[2],relative=isinstance(model[0],HoldRelative))
            if summary['traces']!=trial[name]['traces'] or (not summary['traces'].get('hybrid') and records!=rules):
                raise ValueError('paired decision history changed')
            history=rows(root/name)
            first_change=min((int(r['day']) for r in history if r['trace'].split(';')[0].endswith(' hybrid')),default=None)
            for split,items in parts.items():
                for g in items:
                    if g.seed!=seed:
                        continue
                    if first_change is not None and first_change<g.day:
                        results.append(dict(seed=seed,split=split,model=name,day=g.day,reason='prior_change'))
                        continue
                    matches=[r for r in history if int(r['day'])==g.day and int(r['slot'])==target_slot(g.day)]
                    if len(matches)!=1:
                        raise ValueError('missing or duplicate policy record')
                    row=matches[0]
                    profile=weights(table,row['personality'],row['agenda'])
                    results.append(dict(seed=seed,split=split,model=name,**verify(g,row,profile,mode,model)))
    if not any(r.get('verified_outputs') for r in results):
        raise ValueError('no matched experiments')
    return dict(release_authorized=False,training_probe=training_probe,source_bound=bound.pop(),results=results)


if __name__=='__main__':
    p=argparse.ArgumentParser()
    for field in ('groups','models','benchmark'):
        p.add_argument(field,type=Path)
    p.add_argument('--training-probe',action='store_true')
    args=p.parse_args()
    path='training_probe.json' if args.training_probe else 'audit.json'
    atomic(args.benchmark/path,audit(args.groups,args.models,args.benchmark,training_probe=args.training_probe))
