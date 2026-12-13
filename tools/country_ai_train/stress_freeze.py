"""Strictly extend the shared 4-action corpus after scoring a registered training experiment."""
import argparse
import json
from pathlib import Path
from collect import digest,planned_jobs
from completion_data import extend
from market_trial import evaluate as market_evaluate
from stress_eval import evaluate as stress_evaluate,experiment_args
from train import dataset,lineage


def freeze(scan,plan,original,models,extra,out,expected,report):
    if out.exists() or digest(plan)!=expected:
        raise ValueError('changed protocol or occupied output')
    spec=json.loads(plan.read_text())
    if (not spec['training_only'] or spec['release_authorized'] is not False or report['protocol']!=expected
            or report['release_authorized'] is not False or report['groups']!=lineage(extra)):
        raise ValueError('unverified experiment')
    jobs=planned_jobs(plan,scan,spec['build'])
    initial={(g.seed,g.day) for g in dataset(original)['train']}
    extend(scan,plan,original,models,extra,out,spec,jobs,initial)


def market(args):
    args.godot=None
    args.verify=[args.extra,args.sha]
    report=market_evaluate(args)
    if report!=json.loads((args.extra/'market_trial.json').read_text()):
        raise ValueError('market scores not reproduced')
    freeze(args.fresh,args.plan,args.groups,args.models,args.extra,args.destination,args.sha,report)


def stress(args):
    report=stress_evaluate(args)
    if report!=json.loads((args.branches/'stress.json').read_text()):
        raise ValueError('stress scores not reproduced')
    a,b=[lineage(p) for p in args.roots]
    if not a or not b or a.keys()&b.keys() or lineage(args.original)!={**a,**b}:
        raise ValueError('intermediate corpus differs from prior training inputs')
    freeze(args.scan,args.plan,args.original,args.models,args.branches,args.destination,args.sha,report)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    sub=cli.add_subparsers(required=True)
    first=sub.add_parser('market')
    for k in ('scan','out','groups','models','fresh','probes','plan','extra','destination'):
        first.add_argument(k,type=Path)
    first.add_argument('sha')
    first.set_defaults(run=market)
    second=sub.add_parser('stress')
    experiment_args(second)
    for k in ('original','models','destination'):
        second.add_argument(k,type=Path)
    second.set_defaults(run=stress)
    args=cli.parse_args()
    args.run(args)