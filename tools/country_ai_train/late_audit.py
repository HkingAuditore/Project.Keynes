"""Rebuild pre-registered late models; separate platform vectors from label evaluation."""
import json
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from collect import atomic,digest
from food_context import decode,infer,vectors,FoodContext
from late_train import measure,profiles,summary,train
from packet_vectors import trajectory_inputs
from rank_panel import verified
from train import calibration_margin,lineage,Q,vector_rows


def read_lock(folder,sha):
    p = folder/'protocol.json'
    if digest(p)!=sha:
        raise ValueError('wrong validation lock')
    spec = json.loads(p.read_bytes())
    if (spec['release_authorized'] is not False or spec['export']!=['linear_parent','tiny_economic','small_economic']
            or any(digest(folder/(k+'.pkml'))!=v['sha'] for k,v in spec['models'].items()) or digest(p)!=sha):
        raise ValueError('wrong model identity')
    return spec


def export(root,spec,sha,*,scan=None,verify=read_lock):
    inputs,proof = trajectory_inputs(scan if scan is not None else root/'scan/survey.json')
    result = dict(proof,real_packets=len(inputs),real_arms=sum(map(len,inputs)),models={},
                  stress_rows=0,release_authorized=False,protocol=sha)
    with TemporaryDirectory(dir=root) as tmp:
        stage = Path(tmp)/'vectors'
        stage.mkdir()
        for key in spec['export']:
            name = key.split('_')[0]
            model = stage/(name+'.pkml')
            model.write_bytes((root/'locked'/(key+'.pkml')).read_bytes())
            if digest(model)!=spec['models'][key]['sha']:
                raise ValueError('model changed during export')
            q,_,_ = decode(model.read_bytes())
            target = stage/(name+'.vectors')
            rows = vectors(q,inputs) if isinstance(q,FoodContext) else vector_rows(q,inputs)
            np.savetxt(target,rows,fmt='%d')
            result['models'][name] = dict(model=digest(model),vectors=digest(target))
        atomic(stage/'packets.json',result)
        verify(root/'locked',sha)
        stage.rename(root/'vectors')


def evaluate(root,spec,sha,*,verify=read_lock):
    extra = root/'validation'
    groups,before = verified(extra,spec)
    profile = profiles(groups,extra,spec['table'])
    report = dict(validation_only=True,release_authorized=False,groups=before,protocol=sha,models={})
    for name in spec['models']:
        model = decode((root/'locked'/(name+'.pkml')).read_bytes())
        rows = []
        errors = []
        for g in groups:
            r = measure(g,model,profile[g.seed,g.day])
            changed = np.flatnonzero(g.x[:,120]!=g.x[0,120])
            r['direction'] = ('none' if not len(changed) else 'mixed' if len(changed)!=1 or len(g.x)!=2
                              else 'activate' if g.x[changed[0],120]<g.x[0,120] else 'withdraw')
            rows.append(r)
            errors.append(np.where(np.isfinite(g.y),abs(infer(model[0],g.x)/Q-g.y),0))
        sides = {d:summary([r for r in rows if r['direction']==d],True) for d in sorted({r['direction'] for r in rows})}
        report['models'][name] = dict(summary=summary(rows,True),by_direction=sides,rows=rows,
                                      diagnostic_margin=calibration_margin(np.vstack(errors)),locked_margin=model[2])
    report['zero_hold_regret'] = float(np.mean([max(r['actual'])-r['actual'][0] for r in rows]))
    if lineage(extra)!=before or verify(root/'locked',sha)!=spec:
        raise ValueError('validation sources changed')
    atomic(root/'audit.json',report)


if __name__=='__main__':
    root,direction,sha,action = sys.argv[1:]
    root = Path(root)
    spec = read_lock(root/'locked',sha)
    with TemporaryDirectory(dir=root) as tmp:
        path = Path(tmp)/'locked'
        train(root,Path(direction),spec['plan'],path,spec['seeds'],spec['day'])
        if read_lock(path,sha)!=spec:
            raise ValueError('training reproduction failed')
    {'export':export,'evaluate':evaluate}[action](root,spec,sha)