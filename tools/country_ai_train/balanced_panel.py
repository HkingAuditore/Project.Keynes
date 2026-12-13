"""Reconstruct all parent weights before comparing fixed-encoder readouts."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from audit import decode
from balanced_head import VARIANTS, readout
from batch_vectors import NAMES, expected_rows
from collect import atomic, digest
from coverage_audit import pinned, paired
from coverage_windows import augment
from land_network import inputs, run, DISABLED
from late_train import measure
from train import encode, vector_rows
from verify_land_network import check_results, inventory


def case_result(g, model, profile, reference):
    row = measure(g,model,profile)
    if (row['outside']!=reference['outside'] or row['margin']!=DISABLED
            or row['chosen']!=g.baseline or row['actual']!=reference['actual']
            or (row['seed'],row['day'])!=(reference['seed'],reference['day'])):
        raise ValueError('changed support, observations or intervention')
    delta = (g.y[row['forced']]-g.y[g.baseline])[[0,1,16,17]]
    return dict(full=row,targets=[list(t) for t in g.targets],safety=delta.tolist())


def fit_panel(root, extension, catalog, parent_sha, out):
    ref = extension/'matrix'/'combined'
    parent = json.loads(pinned(ref/'report.json',parent_sha))
    args = dict(domain='coverage',manifest=extension/'plan.json',sha=parent['source_sha'],
                roots=[root,extension],catalog=catalog,catalog_sha=parent['catalog_sha'])
    out.mkdir(exist_ok=False)
    with TemporaryDirectory() as tmp:
        reproduced = Path(tmp)/'parent'
        if (run(reproduced,objective='combined',**args)!=parent_sha
                or inventory(ref)!=inventory(reproduced)):
            raise ValueError('parent model or training source mismatch')
    groups, profiles, evidence, extra = inputs(**args)
    if parent['evidence']!=evidence:
        raise ValueError('unexpected training groups')
    reports = {}
    for variant in VARIANTS:
        folder = out/variant
        folder.mkdir()
        folds = deepcopy(parent['folds'])
        cases = {name:[] for name in NAMES}
        for i,fold in enumerate(folds):
            seed = fold['held']
            train,stop,(g,) = augment(groups,extra,seed)
            if fold['fit_dates']!=[[a.seed,a.day] for a in train] or fold['stop']!=stop[0].seed:
                raise ValueError('different training or stopping split')
            dest = folder/str(seed)
            dest.mkdir()
            del fold['models']['zero']
            for name in NAMES:
                meta = fold['models'][name]
                raw = pinned(ref/str(seed)/(name+'.pkml'),meta['sha'])
                q,bounds,margin = decode(raw)
                if name!='linear': q = readout(q,train,variant)
                blob = encode(q,bounds,margin)
                model = decode(blob)
                old = parent['models'][name]['cases'][i]['full']
                case = case_result(g,model,profiles[seed,g.day],old)
                if len(raw)!=len(blob) or (name=='linear' and (raw!=blob or case['full']!=old)):
                    raise ValueError('changed architecture or linear control')
                cases[name].append(case)
                file,vec = dest/(name+'.pkml'),dest/(name+'.vectors')
                file.write_bytes(blob)
                np.savetxt(vec,vector_rows(model[0],[g.x]),fmt='%d')
                meta.update(sha=digest(file),vectors=digest(vec))
        metrics = {}
        for name,items in cases.items():
            before = [c['full'] for c in parent['models'][name]['cases']]
            after = [c['full'] for c in items]
            side = paired(before,after)
            safety = np.array([c['safety'] for c in items])
            metrics[name] = dict(all_windows=side['all_windows'], supported_after=side['supported_after'],
                                 higher_hunger=(safety[:,1::2]>0).sum(0).tolist(),
                                 lower_population=(safety[:,::2]<0).sum(0).tolist())
        atomic(folder/'report.json',dict(training_only=True,release_authorized=False,held_out_scope='whole_network',
               parent=parent_sha,variant=variant,settings=VARIANTS[variant],calibration=None,folds=folds,
               cases=cases,metrics=metrics,tools={k:digest(Path(__file__).with_name(k+'.py'))
               for k in ('balanced_head','balanced_panel','coverage_audit')}))
        reports[variant] = digest(folder/'report.json')
    if digest(ref/'report.json')!=parent_sha or inputs(**args)[2]!=evidence:
        raise ValueError('source changed during training')
    atomic(out/'matrix.json',dict(parent=parent_sha,reports=reports,training_only=True,release_authorized=False))
    return digest(out/'matrix.json')


def verify(out,sha,logs,**kwargs):
    data = json.loads(pinned(out/'matrix.json',sha))
    snapshot = inventory(out)
    with TemporaryDirectory() as tmp:
        fresh = Path(tmp)/'refit'
        if fit_panel(**kwargs,out=fresh)!=sha or inventory(fresh)!=snapshot:
            raise ValueError('different refit')
    proof = {}
    for k,v in data['reports'].items():
        seeds,files,expected = expected_rows(out/k,v)
        lines = []
        for i,seed in enumerate(seeds):
            batch = expected[3*i:3*i+3]
            lines.extend(['SEED='+str(seed),*batch,*(n+' '+s for n,s in zip(NAMES,batch,strict=True))])
        path = logs/(k+'.log')
        log_sha = digest(path)
        check_results(pinned(path,log_sha).decode(errors='replace'),lines)
        proof[k] = dict(log=log_sha,models_per_platform=len(expected),
                        vectors_per_platform=sum(len(b.splitlines()) for b in files[1::2]))
    if inventory(out)!=snapshot: raise ValueError('panel changed during verification')
    return dict(matrix=sha,proof=proof,complete_refit=True,training_only=True,release_authorized=False)


if __name__=='__main__':
    cli = argparse.ArgumentParser()
    for key in ('root','extension','catalog','parent_sha','out'):
        cli.add_argument(key,type=str.lower if key=='parent_sha' else Path)
    cli.add_argument('--verify',nargs=3,metavar=('SHA','LOGS','PROOF'))
    params = vars(cli.parse_args())
    check = params.pop('verify')
    if not check:
        print(fit_panel(**params))
    else:
        sha,logs,dest = check
        path = Path(dest)
        if path.exists() or path.resolve().is_relative_to(params['out'].resolve()):
            cli.error('fresh proof outside panel required')
        atomic(path,verify(**params,sha=sha.lower(),logs=Path(logs)))
        print(digest(path))
