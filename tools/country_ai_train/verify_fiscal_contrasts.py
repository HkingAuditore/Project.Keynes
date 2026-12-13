"""Refit the matched-fiscal panel and verify both native and wasm vector logs."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from batch_vectors import NAMES, expected_rows
from collect import atomic,digest
from coverage_audit import pinned
from fiscal_contrasts import experiment
from verify_land_network import inventory,check_results


def verify(panel,sha,logs,**kwargs):
    spec=json.loads(pinned(panel/'matrix.json',sha))
    snapshot=inventory(panel)
    with TemporaryDirectory() as temp:
        new=Path(temp)/'panel'
        if experiment(**kwargs,out=new)!=sha or inventory(new)!=snapshot:
            raise ValueError('failed fiscal refit')
    checks={}
    for key,report in spec['reports'].items():
        seeds,files,expected=expected_rows(panel/key,report)
        lines=[]
        for i,seed in enumerate(seeds):
            chunk=expected[3*i:3*i+3]
            lines.extend(['SEED='+str(seed),*chunk,*(n+' '+v for n,v in zip(NAMES,chunk,strict=True))])
        log=logs/(key+'.log')
        identity=digest(log)
        check_results(pinned(log,identity).decode(errors='replace'),lines)
        checks[key]=dict(log=identity,models_per_platform=len(expected),
                         vectors_per_platform=sum(len(v.splitlines()) for v in files[1::2]))
    if inventory(panel)!=snapshot: raise ValueError('changed panel during verification')
    return dict(matrix=sha,training_only=True,release_authorized=False,complete_refit=True,checks=checks)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for name in ('root','extension','catalog','control','control_sha','panel','sha','logs','out'):
        cli.add_argument(name,type=str.lower if name.endswith('sha') else Path)
    args=vars(cli.parse_args())
    out=args.pop('out')
    if out.exists() or out.resolve().is_relative_to(args['panel'].resolve()):
        cli.error('fresh proof outside panel required')
    atomic(out,verify(**args))
    print(digest(out))
