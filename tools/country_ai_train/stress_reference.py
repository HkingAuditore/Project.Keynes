"""Apply exactly the same masked offline comparison to the three earlier shared models."""
import argparse
from audit import check_lineage,decode
from collect import atomic,digest
from stress_eval import compare,evaluate,reference_args
from stress_model import check,score
from stress_plan import verify
from train import infer,lineage


def reference(args):
    check_lineage(args.original,args.models)
    a,b=[lineage(p) for p in args.roots]
    if (not a or not b or a.keys()&b.keys() or lineage(args.original)!={**a,**b}
            or digest(args.models/'report.json')!=args.report_sha.lower()):
        raise ValueError('prior model is not bound to the fit worlds')
    jobs=verify(args)
    forecasts={}
    for key in ('linear','tiny','small'):
        layers,(lo,hi),margin=decode((args.models/(key+'.pkml')).read_bytes())
        for k,p in jobs.items():
            x=check([a[4:] for a in p['actions']])
            y=infer(layers,x)
            forecasts.setdefault(k,{})[key]=dict(**score(y[1]-y[0]),supported=bool(((x>=lo)&(x<=hi)).all()),margin=margin)
    report=evaluate(args)
    for r in report['rows']:
        r['models'].update(forecasts[r['seed'],r['day']])
    for scope,results in report['scores'].items():
        rows=[r for r in report['rows'] if scope=='all' or r['pressure']==scope]
        for name in ('linear','tiny','small'):
            results[name]=dict(**compare(rows,name,report['material_welfare_loss_q12']),
                               supported=sum(r['models'][name]['supported'] for r in rows))
    check_lineage(args.original,args.models)
    if digest(args.models/'report.json')!=args.report_sha.lower():
        raise ValueError('prior report changed')
    return dict(**report,prior_sha256=args.report_sha.lower(),offline_only=True)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    reference_args(cli)
    args=cli.parse_args()
    atomic(args.branches/'reference_scores.json',reference(args))