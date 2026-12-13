"""World-held-out population forecasts and integer action-ranking diagnostics."""
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import numpy as np
from audit import decode
from collect import atomic,digest
from content_identity import source_bound
from packet_audit import audit_packets
from packet_vectors import trajectory_inputs
from population_data import load
from population_head import fit,OUTPUTS
from rank_panel import lock
from rank_strategy import replay
from scoring import weights
from train import DIMS,Q,encode,infer,lineage,paired_groups


VARIANTS = ('constant','conditioned','cautious')


def forecast(g,parent,candidate,profile):
    before = infer(parent[0],g.x)
    pred = infer(candidate[0],g.x)
    if (not np.array_equal(np.delete(before,OUTPUTS,axis=1),np.delete(pred,OUTPUTS,axis=1))
            or not np.array_equal(before[g.x[:,120]==g.x[0,120]],pred[g.x[:,120]==g.x[0,120]])
            or not np.array_equal(candidate[1],parent[1]) or candidate[2]!=parent[2]):
        raise ValueError('unexpected policy, output, support or margin change')
    food, = [i for i,k in enumerate(g.kinds) if k==3 and g.x[i,120]==0]
    if g.x[0,120]!=-1228 or g.baseline!=0 or not np.array_equal(g.x[0,121:],g.x[food,121:]):
        raise ValueError('expected isolated withdrawal versus hold')
    truth = g.y[food,OUTPUTS]*Q
    if not np.isfinite(truth).all():
        raise ValueError('missing population labels')
    estimate = pred[food,OUTPUTS]
    return dict(strategy=replay(g,candidate,profile),truth=truth.tolist(),estimate=estimate.tolist(),
                absolute=abs(estimate-truth).tolist(),optimism=np.maximum(0,estimate-truth).tolist())


def aggregate(cases):
    if not cases or len({c['strategy']['seed'] for c in cases})!=len(cases):
        raise ValueError('one observation per world required')
    truth = np.array([c['truth'] for c in cases])
    pred = np.array([c['estimate'] for c in cases])
    negative = truth<0
    return dict(worlds=len(cases),loss_worlds=negative.sum(0).tolist(),
                missed_loss=(negative & (pred>=0)).sum(0).tolist(),
                false_alarm=((~negative) & (pred<0)).sum(0).tolist(),
                mae=np.mean(abs(pred-truth),axis=0).tolist(),zero_mae=np.mean(abs(truth),axis=0).tolist(),
                worst_optimism=np.maximum(0,pred-truth).max(0).tolist(),
                forced_regret=float(np.mean([r['strategy']['forced_regret'] for r in cases])),
                switched=sum(r['strategy']['reason']=='hybrid' for r in cases))


def impact(inputs,original,model):
    x = np.vstack(inputs)
    sizes = list(map(len,inputs))
    ref = np.repeat(np.cumsum([0]+sizes[:-1]),sizes)
    a,b = [infer(q,x,ref) for q in (original,model)]
    changed = (a!=b).any(1)
    if (np.any(changed & (x[:,120]==x[ref,120])) or
            not np.array_equal(np.delete(a,OUTPUTS,axis=1),np.delete(b,OUTPUTS,axis=1))):
        raise ValueError('population channel leaked')
    if not np.isin(x[:,120],[-1228,0]).all():
        raise ValueError('unsupported subsidy levels')
    return dict(arms=len(x),changed=int(changed.sum()),
                withdrawal=int((changed & (x[:,120]==0)).sum()),activation=int((changed & (x[ref,120]==0)).sum()))


def run(root,rank,sha,prior,out):
    if out.exists():
        raise ValueError('choose new output directory')
    folder = rank/'locked'
    groups,proof = load(root,folder,sha)
    spec = lock(folder,proof['parent'])
    if (lineage(prior)!=spec['groups'] or any(json.loads(p.read_bytes())['build']!=spec['build']
            for p in prior.glob('*/group.json'))):
        raise ValueError('unregistered parent samples')
    old = paired_groups(prior)['train']
    if len(old)!=len(spec['groups']) or set(g.seed for g in old)&set(g.seed for g in groups):
        raise ValueError('population folds overlap')
    native = rank/'native'
    source = json.loads((native/'paired.json').read_bytes())
    if (not source_bound(proof['revision'],source) or audit_packets(rank/'replay/survey.json',rank/'vectors',native)
            !=json.loads((native/'packet_audit.json').read_bytes())):
        raise ValueError('unaudited personality catalog')
    table = source['trials'][0]['preferences']
    profiles = {}
    for g in groups:
        r = json.loads((root/f'branches/{g.seed}-{g.day}/group.json').read_bytes())['reference']
        profiles[g.seed] = weights(table,r['personality'],r['agenda'])
    inputs,_ = trajectory_inputs(root/'scan/survey.json')
    report = dict(**proof,old=spec['groups'],models={},catalog=table,
                  fold_scope='new training worlds only; old parent samples always in fit',
                  sources={k:digest(Path(__file__).with_name(k+'.py')) for k in
                           ('population_head','population_data','population_eval','rank_strategy','scoring')})
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp)/'models'
        stage.mkdir()
        for name in DIMS:
            parent = decode((folder/(name+'_joint.pkml')).read_bytes())
            results = {}
            for variant in ('parent',*VARIANTS):
                cases = []
                for g in groups:
                    train = old+[t for t in groups if t.seed!=g.seed]
                    q = parent[0] if variant=='parent' else fit(parent[0],train,variant)[0]
                    cases.append(forecast(g,parent,decode(encode(q,*parent[1:])),profiles[g.seed]))
                item = dict(cases=cases,summary=aggregate(cases))
                if variant!='parent':
                    model,head = fit(parent[0],old+groups,variant)
                    path = stage/f'{name}_{variant}.pkml'
                    path.write_bytes(encode(model,*parent[1:]))
                    if path.stat().st_size!=spec['models'][name+'_joint']['bytes']:
                        raise ValueError('changed network size')
                    item.update(head=head.tolist(),sha=digest(path),bytes=path.stat().st_size,
                                impact=impact(inputs,parent[0],decode(path.read_bytes())[0]))
                results[variant] = item
            report['models'][name] = results
        report['no_activation_spill'] = all(not v[k]['impact']['activation']
                                            for v in report['models'].values() for k in VARIANTS)
        if (lineage(prior)!=spec['groups'] or lock(folder,proof['parent'])!=spec
                or load(root,folder,sha)[1]!=proof):
            raise ValueError('training evidence changed')
        atomic(stage/'report.json',report)
        stage.rename(out)


if __name__=='__main__':
    root,rank,sha,prior,out = sys.argv[1:]
    run(Path(root),Path(rank),sha,Path(prior),Path(out))