"""Freeze combined fiscal readouts against reproduced controls, before any new validation."""
import argparse
import json
from pathlib import Path
import re
from tempfile import TemporaryDirectory
from audit import decode
from balanced_freeze import final_split,freeze
from balanced_validation import check_protocol
from collect import atomic,check_seeds,digest
from coverage_audit import pinned
from fiscal_contrasts import fit_head
from land_network import inputs
from train import encode
from verify_land_network import inventory


def check_fiscal(spec):
    new={'tiny_both','small_both'}
    models=spec['models']
    if (spec['objective']!='both' or not new<=models.keys() or
            any(not isinstance(s,str) or not re.fullmatch('[0-9a-f]{64}',s)
                for s in [*models.values(),spec['previous'],spec['training_report']])):
        raise ValueError('invalid fiscal model inventory')
    check_protocol(dict(spec,models={k:v for k,v in models.items() if k not in new}))
    check_seeds(spec['excluded'],spec['day'],set(spec['seeds']))


def register(root,extension,catalog,previous,previous_sha,training,training_sha,seeds,out):
    prior=json.loads(pinned(previous/'protocol.json',previous_sha))
    check_protocol(prior)
    check_seeds(seeds,prior['day'],set(prior['seeds']))
    trial=json.loads(pinned(training/'both/report.json',training_sha))
    if (trial['objective']!='both' or trial['training_only'] is not True or trial['release_authorized'] is not False
            or trial['calibration'] is not None or trial['tool']!=digest(Path(__file__).with_name('fiscal_contrasts.py'))):
        raise ValueError('unexpected training experiment')
    parent=json.loads(pinned(extension/'matrix/combined/report.json',prior['parent']))
    with TemporaryDirectory() as tmp:
        fresh=Path(tmp)/'frozen'
        if (freeze(root,extension,catalog,prior['parent'],prior['seeds'],prior['day'],fresh)!=previous_sha
                or inventory(fresh)!=inventory(previous)):
            raise ValueError('previous controls do not reproduce')
    groups,_,proof,extra=inputs('coverage',extension/'plan.json',parent['source_sha'],
                               [root,extension],catalog,parent['catalog_sha'])
    fit,stop=final_split(groups,extra)
    if (proof!=parent['evidence'] or [[g.seed,g.day] for g in fit]!=prior['fit_dates']
            or stop[0].seed!=prior['stop'] or [f['held'] for f in trial['folds']]!=sorted(g.seed for g in groups)):
        raise ValueError('different source or split')
    spec=dict(prior,seeds=seeds,previous=previous_sha,excluded=prior['seeds'],training_report=training_sha,
              objective='both',models=dict(prior['models']))
    for k in ('fiscal_freeze','fiscal_contrasts'):
        spec['tools'][k]=digest(Path(__file__).with_name(k+'.py'))
    out.mkdir(exist_ok=False)
    for name,sha in prior['models'].items():
        blob=pinned(previous/(name+'.pkml'),sha)
        (out/(name+'.pkml')).write_bytes(blob)
        if name in ('tiny','small'):
            q,bounds,margin=decode(blob)
            path=out/(name+'_both.pkml')
            payload=encode(fit_head(q,fit,'both'),bounds,margin)
            decode(payload)
            if len(payload)!=len(blob): raise ValueError('architecture changed')
            path.write_bytes(payload)
            spec['models'][name+'_both']=digest(path)
    check_fiscal(spec)
    atomic(out/'protocol.json',spec)
    return digest(out/'protocol.json')


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for key in ('root','extension','catalog','previous','previous_sha','training','training_sha','out'):
        cli.add_argument(key,type=str.lower if key.endswith('sha') else Path)
    cli.add_argument('seeds',nargs='+',type=int)
    print(register(**vars(cli.parse_args())))
