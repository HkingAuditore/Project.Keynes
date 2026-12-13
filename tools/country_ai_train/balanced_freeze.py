"""Freeze one final training split, encoders, scoring controls and validation cohort."""
import argparse
import json
from pathlib import Path
from balanced_head import readout
from collect import atomic, digest, check_seeds, split
from coverage_audit import pinned
from land_network import inputs, read_catalog, train_models, DISABLED
from train import encode


def final_split(groups,extra):
    seeds = sorted({g.seed for g in groups})
    if (len(seeds)<4 or len(groups)!=len(seeds) or any(split(s)!='train' for s in seeds)
            or not extra or any(g.seed not in seeds for g in extra)
            or len({(g.seed,g.day) for g in groups+extra})!=len(groups)+len(extra)):
        raise ValueError('invalid training cohort')
    # Deterministic first anchor for stopping; never use other days of this seed.
    stopping = [g for g in groups if g.seed==seeds[0]]
    train = sorted([g for g in groups+extra if g.seed!=seeds[0]],key=lambda g:(g.seed,g.day))
    return train,stopping


def freeze(root,extension,catalog,parent_sha,seeds,day,out):
    parent = json.loads(pinned(extension/'matrix/combined/report.json',parent_sha))
    if (parent['domain']!='coverage' or parent['objective']!='combined' or parent['training_only'] is not True
            or parent['release_authorized'] is not False):
        raise ValueError('expected frozen combined parent')
    plan = extension/'plan.json'
    spec = json.loads(pinned(plan,parent['source_sha']))
    args = ('coverage',plan,parent['source_sha'],[root,extension],catalog,parent['catalog_sha'])
    groups,profiles,proof,extra = inputs(*args)
    if proof!=parent['evidence']: raise ValueError('different training data')
    worlds = sorted(g.seed for g in groups)
    check_seeds(seeds,day,set(worlds))
    if len(seeds)<19: raise ValueError('at least 19 registered validation worlds required')
    table = read_catalog(catalog,parent['catalog_sha'],worlds)
    train,stop = final_split(groups,extra)
    sub = {(g.seed,g.day):profiles[g.seed,g.day] for g in stop}
    models = train_models(train,stop,objective='combined',stop_profiles=sub,domain='economy')
    out.mkdir(exist_ok=False)
    report = dict(training_only=False,diagnostic_only=True,release_authorized=False,calibration=None,
                  build=spec['revision'],parent=parent_sha,seeds=seeds,day=day,table=table,
                  stop=stop[0].seed,fit_dates=[[g.seed,g.day] for g in train],models={},
                  tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                         ('balanced_freeze','balanced_head','train','land_network','late_train','decision_loss',
                          'coverage_windows','economy_windows','scoring','paired_calibration')})
    for name,(q,bounds,margin) in models.items():
        if margin!=DISABLED: raise ValueError('uncalibrated model')
        variants = ('parent','tight') if name in ('tiny','small') else ('parent',)
        for v in variants:
            key = name if v=='parent' else name+'_'+v
            path = out/(key+'.pkml')
            path.write_bytes(encode(q if v=='parent' else readout(q,train,v),bounds,margin))
            report['models'][key]=digest(path)
    if inputs(*args)[2]!=proof: raise ValueError('training data changed')
    atomic(out/'protocol.json',report)
    return digest(out/'protocol.json')


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for k in ('root','extension','catalog','parent_sha','out','day'):
        parser.add_argument(k,type=int if k=='day' else str.lower if k=='parent_sha' else Path)
    parser.add_argument('seeds',type=int,nargs='+')
    print(freeze(**vars(parser.parse_args())))
