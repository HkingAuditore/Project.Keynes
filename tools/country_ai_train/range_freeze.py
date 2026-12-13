"""Predeclare separate old/new support domains on one untouched validation cohort."""
import argparse
from itertools import count, islice
import json
from pathlib import Path
from collect import atomic, check_seeds, digest, split
from coverage_audit import pinned
from fiscal_freeze import check_fiscal
from verify_diverse import corpus


def cohort(prior, start):
    excluded = sorted(prior['excluded']+prior['seeds'])
    seeds = list(islice((s for s in count(start) if split(s)=='validation'),19))
    check_seeds(seeds,prior['day'],set(excluded))
    return seeds,excluded


def register(old,fresh,proof_sha,start,out):
    proof=json.loads(pinned(fresh/'verified.json',proof_sha))
    report,_,expected=corpus(fresh/'models',proof['report'])
    prior=json.loads(pinned(old/'protocol.json',report['control']))
    check_fiscal(prior)
    if (proof['complete_refit'] is not True or proof['release_authorized'] is not False
            or proof['training_only'] is not True or proof['names']!=list(report['models'])
            or proof['native']!=expected or proof['web']!=expected or report['build']!=prior['build']
            or prior['stop']!=report['stop'] or not set(map(tuple,prior['fit_dates']))<set(map(tuple,report['fit_dates']))):
        raise ValueError('missing paired training proof')
    seeds,excluded=cohort(prior,start)
    expanded={k:v['sha'] for k,v in report['models'].items()}
    spec=dict(prior,seeds=seeds,excluded=excluded,fit_dates=report['fit_dates'],models=expanded,
              control_models=prior['models'],control_dates=prior['fit_dates'],control_sha=report['control'],
              expanded_sha=proof['report'],proof_sha=proof_sha,start=start,
              compare_domains=['all','common','new_only','old_only','neither'],
              primary='tiny_both',registration=digest(Path(__file__)))
    check_fiscal(spec)
    out.mkdir(exist_ok=False)
    for key,folder,models in [('control',old,prior['models']),('expanded',fresh/'models',expanded)]:
        dest=out/key
        dest.mkdir()
        for name,sha in models.items():
            path=name+'.pkml'
            (dest/path).write_bytes(pinned(folder/path,sha))
    atomic(out/'protocol.json',spec)
    return digest(out/'protocol.json')


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('old',type=Path)
    cli.add_argument('fresh',type=Path)
    cli.add_argument('proof_sha')
    cli.add_argument('start',type=int)
    cli.add_argument('out',type=Path)
    print(register(**vars(cli.parse_args())))
