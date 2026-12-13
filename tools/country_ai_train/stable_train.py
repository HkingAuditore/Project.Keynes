"""Lock a matched-support control and a robust readout before fixed-day validation."""
import json
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from collect import atomic,check_seeds,digest
from food_context import decode,pack
from late_audit import read_lock,export,evaluate
from late_data import envelope,load
from late_train import catalog,measure,profiles,summary
from stable_head import stable


EXPORT = ['linear_parent','tiny_stable','small_stable']
NAMES = {'linear_parent'} | {n+'_'+s for n in ('tiny','small') for s in ('control','stable','economic')}


def verify(folder,sha):
    p = folder/'protocol.json'
    if digest(p)!=sha:
        raise ValueError('validation plan changed')
    spec = json.loads(p.read_bytes())
    if (spec['export']!=EXPORT or spec['release_authorized'] is not False or set(spec['models'])!=NAMES
            or any(digest(folder/(k+'.pkml'))!=v['sha'] for k,v in spec['models'].items()) or digest(p)!=sha):
        raise ValueError('stable model identity mismatch')
    return spec


def register(late,direction,parent_sha,out,seeds,day):
    old = read_lock(late/'locked',parent_sha)
    check_seeds(seeds,day,set(old['seeds']))
    if out.exists() or len(seeds)<19:
        raise ValueError('new directory and at least 19 independent validation worlds required')
    groups,proof = load(late,direction/'models',old['plan'])
    if (proof!=json.loads((late/'evidence.json').read_bytes()) or digest(late/'evidence.json')!=old['evidence']
            or proof['revision']!=old['build'] or proof['groups']!=old['original'] or catalog(direction,old['build'])!=old['table']):
        raise ValueError('different training lineage')
    table = profiles(groups,late/'branches',old['table'])
    spec = dict(parent=parent_sha,build=old['build'],seeds=seeds,day=day,models={},table=old['table'],
                export=EXPORT,release_authorized=False,training=old['evidence'],tools={k:digest(Path(__file__).with_name(k+'.py'))
                    for k in ('stable_head','stable_train','late_audit','late_train','late_head','late_data','food_context',
                              'collect','rank_panel','scoring','train','paired_calibration','audit')})
    with TemporaryDirectory(dir=out.parent) as tmp:
        folder = Path(tmp)/'locked'
        folder.mkdir()
        for key in sorted(NAMES):
            name,variant = key.split('_')
            source = late/'locked'/(name+'_parent.pkml')
            q,b,m = decode(source.read_bytes())
            path = folder/(key+'.pkml')
            cases = []
            if variant in ('stable','control'):
                for seed in sorted({g.seed for g in groups}):
                    subset = [g for g in groups if g.seed!=seed]
                    model = stable(q,subset)[0] if variant=='stable' else q
                    folded = decode(pack(model,envelope(b,groups,seed),m))
                    cases.extend(measure(g,folded,table[g.seed,g.day]) for g in groups if g.seed==seed)
                final = stable(q,groups)[0] if variant=='stable' else q
                path.write_bytes(pack(final,envelope(b,groups),m))
            else:
                path.write_bytes((late/'locked'/path.name).read_bytes())
            net,box,margin = decode(path.read_bytes())
            if (margin!=m or path.stat().st_size!=source.stat().st_size or
                    not np.array_equal(box,b if name=='linear' else envelope(b,groups))):
                raise ValueError('size, threshold or support drift')
            spec['models'][key] = dict(sha=digest(path),bytes=path.stat().st_size,margin=m,
                                       folds=cases,summary=summary(cases) if cases else None)
        if read_lock(late/'locked',parent_sha)!=old or load(late,direction/'models',old['plan'])[1]!=proof:
            raise ValueError('training inputs changed')
        atomic(folder/'protocol.json',spec)
        folder.rename(out)
    return digest(out/'protocol.json')


if __name__=='__main__':
    action,root,late,direction,sha,*args = sys.argv[1:]
    root,late,direction = map(Path,(root,late,direction))
    if action=='register':
        print(register(late,direction,sha,root/'locked',list(map(int,args[1:])),int(args[0])))
    else:
        spec = verify(root/'locked',sha)
        with TemporaryDirectory(dir=root) as tmp:
            if register(late,direction,spec['parent'],Path(tmp)/'locked',spec['seeds'],spec['day'])!=sha:
                raise ValueError('independent rebuild differs')
        if action=='export':
            export(root,spec,sha,scan=late/'scan/survey.json',verify=verify)
        elif action=='evaluate':
            evaluate(root,spec,sha,verify=verify)
        else:
            raise ValueError('unknown operation')