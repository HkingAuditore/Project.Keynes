"""Prove removal of activation spill without changing any withdrawal forecasts."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import sys
import numpy as np
from collect import atomic,digest
from food_context import decode,directional,infer,pack,vectors
from packet_vectors import trajectory_inputs
from population_eval import VARIANTS
from population_head import attach
from rank_panel import lock
from train import DIMS,encode,vector_rows


def compare(packets,parent,old,new):
    x = np.vstack(packets)
    sizes = list(map(len,packets))
    ref = np.repeat(np.cumsum([0]+sizes[:-1]),sizes)
    if not np.isin(x[:,120],[0,-1228]).all():
        raise ValueError('unobserved food rate')
    current = x[ref,120]
    before,ungated,after = [infer(q,x,ref) for q in (parent,old,new)]
    activation = (current==0)&(x[:,120]!=0)
    withdrawal = (current!=0)&(x[:,120]==0)
    if not np.array_equal(after,np.where(withdrawal[:,None],ungated,before)):
        raise ValueError('changed outside withdrawal or lost learned response')
    old_changed = (ungated!=before).any(1)
    changed = (after!=before).any(1)
    return dict(packets=len(sizes),arms=len(x),activation=int(activation.sum()),withdrawal=int(withdrawal.sum()),
                activation_before=int((old_changed&activation).sum()),activation_after=int((changed&activation).sum()),
                withdrawal_changes=int((changed&withdrawal).sum()))


def export(root,rank,sha,scan,out):
    folder = rank/'locked'
    path = root/'models/report.json'
    if digest(path)!=sha or out.exists():
        raise ValueError('changed population report or existing export')
    report = json.loads(path.read_bytes())
    spec = lock(folder,report['parent'])
    inputs,proof = trajectory_inputs(root/'scan/survey.json')
    if (digest(root/'plan.json')!=report['plan'] or
            json.loads((root/'plan.json').read_bytes())['survey_sha256']!=proof['survey_sha256']):
        raise ValueError('different population trajectory')
    trajectory_inputs(scan)
    data,original = [json.loads(p.read_bytes()) for p in (scan,root/'scan/survey.json')]
    if (not set(data['seeds'])<=set(original['seeds']) or data['days']!=original['days']
            or data['packets']!=[p for p in original['packets'] if p['seed'] in data['seeds']]):
        raise ValueError('candidate drift in new RULES build')
    results = dict(source=sha,trajectory=proof,scan=digest(scan),native=data['build'],models={},
                   release_authorized=False,training_only=True)
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp)/'direction'
        stage.mkdir()
        for variant in VARIANTS:
            dest = stage/variant
            dest.mkdir()
            results['models'][variant] = {}
            for name in ('linear',*DIMS):
                key = 'linear_parent' if name=='linear' else name+'_joint'
                src = folder/(key+'.pkml')
                parent,bounds,margin = decode(src.read_bytes())
                blob = src.read_bytes()
                meta = {}
                if name!='linear':
                    item = report['models'][name][variant]
                    head = np.asarray(item['head'])
                    old,_ = attach(parent,head)
                    prior = root/f'models/{name}_{variant}.pkml'
                    if digest(prior)!=item['sha'] or encode(old,bounds,margin)!=prior.read_bytes():
                        raise ValueError('old residual reconstruction failed')
                    blob = pack(directional(parent,head),bounds,margin)
                    meta = compare(inputs,parent,old,decode(blob)[0])
                    if meta['activation_before']!=item['impact']['activation'] or not meta['activation_before']:
                        raise ValueError('not reproducing activation regression')
                model = dest/f'{name}.pkml'
                model.write_bytes(blob)
                if len(blob)!=spec['models'][key]['bytes']:
                    raise ValueError('network size changed')
                meta.update(bytes=len(blob),sha=digest(model))
                if variant=='cautious':
                    target = dest/f'{name}.vectors'
                    rows = (vector_rows if name=='linear' else vectors)(decode(blob)[0],inputs)
                    np.savetxt(target,rows,fmt='%d')
                    meta['vectors'] = digest(target)
                results['models'][variant][name] = meta
        if digest(path)!=sha or lock(folder,report['parent'])!=spec or digest(scan)!=results['scan']:
            raise ValueError('directional evidence changed')
        atomic(stage/'report.json',results)
        stage.rename(out)


if __name__=='__main__':
    root,rank,sha,scan,out = sys.argv[1:]
    export(Path(root),Path(rank),sha,Path(scan),Path(out))