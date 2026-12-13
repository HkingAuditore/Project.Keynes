"""Whole-world validation of event-sampled food interactions on frozen PKML4 parents."""
import json
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from collect import atomic,check_seeds,digest
from event_data import load
from event_head import fit
from food_context import decode,infer,pack
from late_audit import evaluate,export
from late_data import envelope
from late_train import measure,profiles,summary
from packet_vectors import trajectory_inputs
from stable_train import verify as parent_lock


EXPORT = ['linear_parent','tiny_event','small_event']
KEYS = {'linear_parent','tiny_control','tiny_event','small_control','small_event'}


def verify(folder,sha):
    p = folder/'protocol.json'
    if digest(p)!=sha:
        raise ValueError('registration changed')
    spec = json.loads(p.read_bytes())
    if (spec['release_authorized'] is not False or spec['export']!=EXPORT or set(spec['models'])!=KEYS
            or any(digest(folder/(k+'.pkml'))!=v['sha'] for k,v in spec['models'].items()) or digest(p)!=sha):
        raise ValueError('different registered models')
    return spec


def check_unchanged(parent,net,packets):
    unchanged = activated = 0
    for x in packets:
        same = x[:,120]>=x[0,120]
        if not np.array_equal(infer(parent,x)[same],infer(net,x)[same]):
            raise ValueError('unrelated or withdrawal response changed')
        unchanged += int(same.sum())
        activated += int((~same).sum())
    return dict(unchanged=unchanged,activation=activated)


def train(root,prior,sha,parent_sha,out,day,seeds):
    if out.exists():
        raise ValueError('fresh model directory required')
    parent = parent_lock(prior/'locked',parent_sha)
    groups,proof = load(root,sha)
    if proof['revision']!=parent['build'] or proof!=json.loads((root/'evidence.json').read_bytes()):
        raise ValueError('wrong simulation or evidence')
    worlds = sorted({g.seed for g in groups})
    previous = {r['seed'] for r in parent['models']['tiny_stable']['folds']}
    if not previous or set(worlds)&previous:
        raise ValueError('overlapping parent worlds')
    check_seeds(seeds,day,set(parent['seeds'])|set(worlds))
    table = profiles(groups,root/'branches',parent['table'])
    packets,_ = trajectory_inputs(root/'scan/survey.json')
    spec = dict(build=proof['revision'],plan=sha,parent=parent_sha,evidence=digest(root/'evidence.json'),
                export=EXPORT,models={},seeds=seeds,day=day,table=parent['table'],release_authorized=False,
                tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                       ('event_data','event_head','event_train','late_data','late_train','late_audit','stable_train',
                        'scoring','food_context','audit','train','rank_panel','paired_calibration')})
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp)/'locked'
        stage.mkdir()
        for k in sorted(KEYS):
            name,variant = k.split('_')
            src = prior/'locked'/(k+'.pkml' if name=='linear' else name+'_stable.pkml')
            q,b,m = decode(src.read_bytes())
            cases = []
            for seed in worlds:
                model = (q,b,m)
                if name!='linear':
                    fold = [g for g in groups if g.seed!=seed]
                    net = fit(q,fold)[0] if variant=='event' else q
                    model = decode(pack(net,envelope(b,groups,seed),m))
                cases.extend(measure(g,model,table[g.seed,g.day]) for g in groups if g.seed==seed)
            dest = stage/(k+'.pkml')
            net,head = fit(q,groups) if variant=='event' else (q,None)
            dest.write_bytes(src.read_bytes() if name=='linear' else pack(net,envelope(b,groups),m))
            decoded,limits,margin = decode(dest.read_bytes())
            if (margin!=m or not np.array_equal(limits,b if name=='linear' else envelope(b,groups))
                    or dest.stat().st_size!=src.stat().st_size):
                raise ValueError('wrong support, threshold or size')
            spec['models'][k] = dict(sha=digest(dest),bytes=dest.stat().st_size,margin=m,folds=cases,
                                     summary=summary(cases),head=None if head is None else head.tolist(),
                                     isolation=check_unchanged(q,decoded,packets) if variant=='event' else None)
        if (parent_lock(prior/'locked',parent_sha)!=parent or load(root,sha)[1]!=proof
                or digest(root/'evidence.json')!=spec['evidence']):
            raise ValueError('changed sources')
        atomic(stage/'protocol.json',spec)
        stage.rename(out)
    return digest(out/'protocol.json')


if __name__=='__main__':
    action,root,prior,sha,*args = sys.argv[1:]
    root,prior = Path(root),Path(prior)
    if action=='register':
        print(train(root,prior,sha,args[0],root/'locked',int(args[1]),list(map(int,args[2:]))))
    else:
        spec = verify(root/'locked',sha)
        with TemporaryDirectory(dir=root) as tmp:
            rebuilt = train(root,prior,spec['plan'],spec['parent'],Path(tmp)/'locked',spec['day'],spec['seeds'])
            if rebuilt!=sha:
                raise ValueError('different re-export')
        {'export':export,'evaluate':evaluate}[action](root,spec,sha,verify=verify)