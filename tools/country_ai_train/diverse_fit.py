"""Expand a frozen fiscal fit using verified branches, not survey extrema."""
import argparse
from collections import Counter
import json
from pathlib import Path
import numpy as np
from audit import decode
from balanced_freeze import final_split
from balanced_head import readout
from collect import atomic,digest,split
from coverage_audit import pinned,paired
from late_train import measure
import hashlib
from diverse_windows import eligible,register,sides
from economy_windows import verified_groups
from feature_spec import NAMES
from fiscal_contrasts import fit_head
from fiscal_freeze import check_fiscal
from land_network import inputs,train_models,DISABLED
from train import encode,lineage,vector_rows


def extend(old,stop,extra,plan):
    additions={(r['seed'],r['day']) for r in plan['selected']}
    if (not old or not extra or len(extra)!=len(additions) or len(extra)!=len(plan['selected'])
            or {(g.seed,g.day) for g in extra}!=additions
            or {g.seed for g in old}&{g.seed for g in extra}
            or len({(g.seed,g.day) for g in old})!=len(old)
            or any(g.seed in plan['probes'] or g.seed==stop or split(g.seed)!='train' for g in old+extra)):
        raise ValueError('incomplete or non-disjoint fitting dates')
    return sorted(old+extra,key=lambda g:(g.seed,g.day))


def coverage(packets,old,full):
    if not packets or len({(s,d) for s,d,_ in packets})!=len(packets):
        raise ValueError('missing or duplicate survey date')
    spans=np.stack([sides(x) for _,_,x in packets])
    def metrics(missing):
        ok=~missing.any(1)
        counts=Counter(NAMES.get(int(i%160),str(i%160)) for i in np.nonzero(missing)[1])
        return dict(supported=int(ok.sum()),missing=int(missing.sum()),features=dict(counts),
                    by_seed={str(s):int(sum(bool(yes) for (seed,_,_),yes in zip(packets,ok) if seed==s))
                             for s in sorted({s for s,d,x in packets})})
    initial=sides(np.vstack([g.x for g in old]))
    after=sides(np.vstack([g.x for g in full]))
    if (after<initial).any(): raise ValueError('fitting range shrank')
    return dict(windows=len(packets),arms=sum(len(x) for s,d,x in packets),
                before=metrics(spans>initial),after=metrics(spans>after))


def fit_models(fit,stop,profiles):
    sub={(g.seed,g.day):profiles[g.seed,g.day] for g in stop}
    models=train_models(fit,stop,objective='combined',stop_profiles=sub,domain='economy')
    raw=np.vstack([g.x for g in fit])
    for name in ('tiny','small'):
        q,bounds,margin=models[name]
        models[name+'_tight']=(readout(q,fit,'tight'),bounds,margin)
        models[name+'_both']=(fit_head(q,fit,'both'),bounds,margin)
    result={}
    for name,(q,bounds,margin) in models.items():
        blob=encode(q,raw,margin)
        if margin!=DISABLED or not np.array_equal(decode(blob)[1],bounds):
            raise ValueError('unexpected threshold or range')
        result[name]=blob
    return result


def fold(full,held,stop):
    seeds={g.seed for g in full}
    if (held not in seeds or stop in seeds or len(seeds)<3 or any(split(s)!='train' for s in seeds)
            or len({(g.seed,g.day) for g in full})!=len(full)):
        raise ValueError('invalid fold or training leakage')
    return [g for g in full if g.seed!=held]


def diagnostics(full,stop,profiles,controls,extra,extra_profiles):
    # Survey inputs influenced selection, so this remains a training diagnostic.
    folds=[];cases={k:[[],[]] for k in controls}
    for g in sorted(extra,key=lambda a:a.seed):
        fit=fold(full,g.seed,stop[0].seed)
        new=fit_models(fit,stop,profiles)
        folds.append(dict(seed=g.seed,fit_dates=[[a.seed,a.day] for a in fit],
                          hashes={k:hashlib.sha256(v).hexdigest() for k,v in new.items()}))
        for name,arms in cases.items():
            for rows,model in zip(arms,(controls[name],new[name]),strict=True):
                row=measure(g,decode(model),extra_profiles[g.seed,g.day])
                if row['chosen']!=g.baseline or row['margin']!=DISABLED:
                    raise ValueError('unexpected intervention')
                rows.append(row)
    return dict(folds=folds,models={k:paired(*v) for k,v in cases.items()})


def experiment(root,extension,catalog,frozen,sample,sha,out):
    spec=json.loads(pinned(sample/'plan.json',sha))
    scan=sample/'sample/survey.json'
    if register(scan,frozen,spec['control'])!=spec: raise ValueError('different sampling plan')
    prior=json.loads(pinned(frozen/'protocol.json',spec['control']))
    check_fiscal(prior)
    base=json.loads(pinned(extension/'matrix/combined/report.json',prior['parent']))
    args=('coverage',extension/'plan.json',base['source_sha'],[root,extension],catalog,base['catalog_sha'])
    groups,profiles,proof,earlier=inputs(*args)
    old,stop=final_split(groups,earlier)
    if (proof!=base['evidence'] or stop[0].seed!=prior['stop']
            or prior['fit_dates']!=[[g.seed,g.day] for g in old]):
        raise ValueError('different source or split')
    controls=fit_models(old,stop,profiles)
    if set(controls)!=set(prior['models']) or any(blob!=pinned(frozen/(name+'.pkml'),prior['models'][name])
               for name,blob in controls.items()): raise ValueError('frozen controls do not reproduce')
    extra,extra_profiles,evidence=verified_groups(scan,sample/'plan.json',sample/'branches',sha,spec,prior['table'])
    full=extend(old,stop[0].seed,extra,spec)
    models=fit_models(full,stop,profiles)
    data=json.loads(pinned(scan,spec['survey_sha256']))
    pools={'selection':[],'probe':[]}
    for p in data['packets']:
        if eligible(p,data['days']):
            key='probe' if p['seed'] in spec['probes'] else 'selection'
            pools[key].append((p['seed'],p['day'],np.array([a[4:] for a in p['actions']],dtype=np.int64)))
    if {s for s,d,x in pools['probe']}!=set(spec['probes']): raise ValueError('missing probe world')
    stats={k:coverage(v,old,full) for k,v in pools.items()}
    if (stats['selection']['windows']!=spec['mixed_windows'] or
            any(stats['selection'][side][metric]!=spec[metric+'_'+side]
                for side in ('before','after') for metric in ('supported','missing'))):
        raise ValueError('labeled fitting bounds disagree with plan')
    report=dict(plan=sha,control=spec['control'],training_only=True,release_authorized=False,
                calibration=None,build=prior['build'],groups=evidence,stop=stop[0].seed,
                fit_dates=[[g.seed,g.day] for g in full],coverage=stats,models={},
                tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                       ('diverse_fit','diverse_windows','train','fiscal_contrasts','balanced_head','land_network')})
    report['diagnostics']=diagnostics(full,stop,profiles,controls,extra,extra_profiles)
    out.mkdir(exist_ok=False)
    for name,blob in models.items():
        if len(blob)!=len(controls[name]): raise ValueError('changed network size')
        file=out/(name+'.pkml');vec=out/(name+'.vectors')
        file.write_bytes(blob)
        np.savetxt(vec,vector_rows(decode(blob)[0],[x for s,d,x in pools['probe']]),fmt='%d')
        report['models'][name]=dict(sha=digest(file),vectors=digest(vec),bytes=len(blob))
    if (lineage(sample/'branches')!=evidence or inputs(*args)[2]!=proof or digest(sample/'plan.json')!=sha
            or register(scan,frozen,spec['control'])!=spec): raise ValueError('changed experiment evidence')
    atomic(out/'report.json',report)
    return digest(out/'report.json')


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for key in ('root','extension','catalog','frozen','sample','sha','out'):
        cli.add_argument(key,type=str.lower if key=='sha' else Path)
    print(experiment(**vars(cli.parse_args())))
