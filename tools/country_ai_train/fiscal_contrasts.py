"""Train the PKML2 readout on matched tax and subsidy alternatives within packets."""
import argparse
from itertools import combinations
import json
from pathlib import Path
import numpy as np
from audit import decode
from balanced_head import mass, solve, readout
from balanced_panel import case_result
from balanced_validation import module_scores
from collect import atomic,digest
from coverage_audit import pinned,paired
from coverage_windows import augment
from land_network import inputs,DISABLED
from train import DIMS,HoldRelative,Q,raw_infer,quantize,encode,vector_rows

OBJECTIVES={'tax':(2,), 'food':(3,), 'both':(2,3)}


def pairs(g,kind):
    if kind not in (2,3) or g.baseline not in (0,1) or g.kinds[g.baseline]!=g.baseline:
        raise ValueError('expected a tax or subsidy comparison against rules')
    columns={122,123,124} if kind==2 else {120}
    ids=[g.baseline]+[i for i,k in enumerate(g.kinds) if k==kind]
    result=list(combinations(ids,2))
    for i,j in result:
        changed=set(np.flatnonzero(g.x[i]!=g.x[j]))
        if not changed or not changed<=columns:
            raise ValueError('confounded or duplicate policy contrast')
    return result


def fit_head(parent,groups,objective):
    if (objective not in OBJECTIVES or type(parent) is not HoldRelative
            or (160,*(len(b) for _,b,_ in parent)) not in DIMS.values()):
        raise ValueError('expected registered fiscal objective and PKML2 MLP')
    mass(groups) # Reject validation worlds, duplicate dates and malformed packets.
    xs,ys,weights=[],[],[]
    for g in groups:
        h=np.maximum(0,raw_infer(parent[:-1],g.x))/Q
        # Preserve every original outcome. Add one packet-equivalent of
        # gradient mass per requested module, independent of its arm count.
        xs.extend(h[1:]-h[0]); ys.extend(g.y[1:]-g.y[0]); weights.extend([1.]*(len(h)-1))
        for kind in OBJECTIVES[objective]:
            matches=pairs(g,kind)
            if not matches: raise ValueError('missing paired fiscal control')
            for i,j in matches:
                xs.append(h[j]-h[i]); ys.append(g.y[j]-g.y[i])
                weights.append((len(h)-1)/len(matches))
    head=solve(np.stack(xs),np.stack(ys),np.asarray(weights),1/128)
    return HoldRelative(list(parent[:-1])+quantize([(head,np.zeros(32))]))


def experiment(root,extension,catalog,control,control_sha,out):
    old=json.loads(pinned(control/'tight/report.json',control_sha))
    if (old['variant']!='tight' or old['training_only'] is not True or old['release_authorized'] is not False
            or old['calibration'] is not None):
        raise ValueError('expected tight training control')
    parent=extension/'matrix/combined'
    base=json.loads(pinned(parent/'report.json',old['parent']))
    args=('coverage',extension/'plan.json',base['source_sha'],[root,extension],catalog,base['catalog_sha'])
    groups,profiles,proof,extra=inputs(*args)
    if proof!=base['evidence'] or sorted(g.seed for g in groups)!=[f['held'] for f in old['folds']]:
        raise ValueError('mismatched controls')
    out.mkdir(exist_ok=False)
    reports={}
    for objective in OBJECTIVES:
        folder=out/objective
        folder.mkdir()
        cases={name:[] for name in ('linear','tiny','small')}
        folds=[]
        for index,(ref,original) in enumerate(zip(old['folds'],base['folds'],strict=True)):
            seed=ref['held']
            fit,stop,(g,)=augment(groups,extra,seed)
            if (ref['fit_dates']!=[[a.seed,a.day] for a in fit] or ref['stop']!=stop[0].seed
                    or any(ref[k]!=original[k] for k in ('held','training','stop','fit_dates'))):
                raise ValueError('changed fold')
            dest=folder/str(seed)
            dest.mkdir()
            fold=dict(ref,models={});folds.append(fold)
            for name in cases:
                raw=pinned(parent/str(seed)/(name+'.pkml'),original['models'][name]['sha'])
                q,bounds,margin=decode(raw)
                x=np.vstack([a.x for a in fit])
                if margin!=DISABLED or not np.array_equal(bounds,np.stack([x.min(0),x.max(0)])):
                    raise ValueError('incorrect fitting envelope or margin')
                control_blob=pinned(control/'tight'/str(seed)/(name+'.pkml'),ref['models'][name]['sha'])
                expected=raw if name=='linear' else encode(readout(q,fit,'tight'),bounds,margin)
                if expected!=control_blob: raise ValueError('unreproducible control')
                profile=profiles[seed,g.day]
                old_case=old['cases'][name][index]
                if case_result(g,decode(control_blob),profile,old_case['full'])!=old_case:
                    raise ValueError('changed control results')
                if name!='linear': q=fit_head(q,fit,objective)
                file=dest/(name+'.pkml');vec=dest/(name+'.vectors')
                file.write_bytes(encode(q,bounds,margin))
                model=decode(file.read_bytes())
                cases[name].append(case_result(g,model,profile,old_case['full']))
                np.savetxt(vec,vector_rows(model[0],[g.x]),fmt='%d')
                fold['models'][name]=dict(sha=digest(file),bytes=file.stat().st_size,vectors=digest(vec))
        metrics={}
        for name,rows in cases.items():
            before=old['cases'][name]
            comparison=paired([r['full'] for r in before],[r['full'] for r in rows])
            safety=np.asarray([r['safety'] for r in rows])
            metrics[name]=dict(all_windows=comparison['all_windows'],supported_after=comparison['supported_after'],
                lower_population=(safety[:,::2]<0).sum(0).tolist(),higher_hunger=(safety[:,1::2]>0).sum(0).tolist(),
                modules=[module_scores(before),module_scores(rows)])
        atomic(folder/'report.json',dict(training_only=True,release_authorized=False,calibration=None,
               held_out_scope='whole_network',objective=objective,control=control_sha,folds=folds,cases=cases,
               metrics=metrics,tool=digest(Path(__file__))))
        reports[objective]=digest(folder/'report.json')
    if inputs(*args)[2]!=proof: raise ValueError('changed training data')
    atomic(out/'matrix.json',dict(training_only=True,release_authorized=False,reports=reports,control=control_sha))
    return digest(out/'matrix.json')


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for name in ('root','extension','catalog','control','control_sha','out'):
        cli.add_argument(name,type=str.lower if name=='control_sha' else Path)
    print(experiment(**vars(cli.parse_args())))
