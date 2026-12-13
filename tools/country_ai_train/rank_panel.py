"""Rebuild registered models, verify live validation evidence, and score every candidate."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from audit import decode
from collect import atomic,digest
from factorial import matched
from fiscal_rank import build,loss
from packet_vectors import trajectory_inputs
from train import Q,infer,lineage,paired_groups,vector_rows


def lock(folder,expected):
    path = folder/'protocol.json'
    if digest(path)!=expected:
        raise ValueError('changed ranking protocol')
    spec = json.loads(path.read_bytes())
    expected_names = {'linear_parent'}|{m+'_'+v for m in ('tiny','small') for v in ('parent','joint','rank')}
    if (spec['release_authorized'] is not False or set(spec['models'])!=expected_names
            or any(digest(folder/(name+'.pkml'))!=info['sha'] for name,info in spec['models'].items())
            or any(digest(Path(__file__).with_name(k+'.py'))!=v for k,v in spec['tools'].items())):
        raise ValueError('changed model, sources or authorization')
    return spec


def verified(extra,spec):
    wanted = {f"{seed}-{spec['day']}" for seed in spec['seeds']}
    before = lineage(extra)
    if (set(before)!=wanted or {p.name for p in extra.iterdir() if p.is_dir()}!=wanted
            or any(not (extra/k/'.ai-experiment').is_file() for k in wanted)):
        raise ValueError('expected all registered live branches')
    parts = paired_groups(extra)
    if parts['train'] or parts['test'] or len(parts['validation'])!=len(wanted):
        raise ValueError('unexpected validation split')
    for key in wanted:
        raw = json.loads((extra/key/'group.json').read_bytes())
        if raw['build']!=spec['build'] or key!=f"{raw['seed']}-{raw['day']}":
            raise ValueError('wrong validation revision or identity')
    if lineage(extra)!=before:
        raise ValueError('changed validation source')
    return parts['validation'],before


def score(groups,folder,spec,extra):
    summary = {}
    prior = {}
    for name in sorted(spec['models']):
        q,bounds,margin = decode((folder/(name+'.pkml')).read_bytes())
        records = []
        for g in groups:
            raw = json.loads((extra/f'{g.seed}-{g.day}'/'group.json').read_bytes())
            pred = infer(q,g.x)
            if name.endswith('_parent'):
                prior[name,g.seed] = pred
            _,case = loss(g,pred)
            case.update(seed=g.seed,day=g.day,arms=len(pred),baseline=g.baseline,
                        unsupported=np.flatnonzero(((g.x<bounds[0])|(g.x>bounds[1])).any(0)).tolist(),
                        has_joint=6 in g.kinds,
                        matched=matched(raw) is not None,
                        max_error_q12=float(np.nanmax(abs(pred-g.y*Q))))
            if name.endswith('_rank'):
                case['changed_arms'] = np.flatnonzero((prior[name.split('_')[0]+'_parent',g.seed]!=pred).any(1)).tolist()
            records.append(case)
        averages = {k:float(np.mean([r[k] for r in records])) for k in ('regret','rank_loss','mae')}
        summary[name] = dict(cases=records,averages=averages,parent_margin=margin)
    return summary


def vectors(scan,folder,spec,out):
    inputs,proof = trajectory_inputs(scan)
    if json.loads(scan.read_bytes())['revision']!=spec['build']:
        raise ValueError('wrong trajectory build')
    out.mkdir()
    result = dict(packets=len(inputs),arms=sum(map(len,inputs)),source=proof,models={},release_authorized=False)
    for name in ('linear','tiny','small'):
        key = name+('_parent' if name=='linear' else '_rank')
        path = out/(name+'.pkml')
        path.write_bytes((folder/(key+'.pkml')).read_bytes())
        if digest(path)!=spec['models'][key]['sha']:
            raise ValueError('model changed during vector export')
        target = out/(name+'.vectors')
        np.savetxt(target,vector_rows(decode(path.read_bytes())[0],inputs),fmt='%d')
        result['models'][name] = dict(model=digest(path),vectors=digest(target))
    atomic(out/'packets.json',result)


def run(root,models,original,panel,expected,export):
    folder = panel/'locked'
    spec = lock(folder,expected)
    with TemporaryDirectory() as tmp:
        dest = Path(tmp)/'rebuild'
        build(root,models,spec['protocol'],original,dest,spec['seeds'],spec['day'])
        if lock(dest,expected)!=spec:
            raise ValueError('model reproduction failed')
    if export:
        vectors(root/'newscan/survey.json',folder,spec,panel/'vectors')
        return
    extra = panel/'branches'
    groups,before = verified(extra,spec)
    result = dict(protocol=expected,added=before,release_authorized=False,validation_only=True,
                  forced_scores=score(groups,folder,spec,extra))
    if lock(folder,expected)!=spec or lineage(extra)!=before:
        raise ValueError('changed panel evidence')
    atomic(panel/'rank_report.json',result)


if __name__=='__main__':
    cli = argparse.ArgumentParser()
    for name in ('root','models','original','panel'):
        cli.add_argument(name,type=Path)
    cli.add_argument('expected')
    cli.add_argument('--export',action='store_true')
    run(**vars(cli.parse_args()))