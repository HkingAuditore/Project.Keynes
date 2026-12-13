"""Refit every model and run the same untouched survey decisions through C++ and wasm."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from batch_vectors import run_corpus
from collect import atomic,digest
from coverage_audit import pinned
from diverse_fit import experiment
from verify_land_network import inventory


def corpus(folder,report_sha):
    report=json.loads(pinned(folder/'report.json',report_sha))
    if (report['release_authorized'] is not False or report['training_only'] is not True
            or report['calibration'] is not None or set(report['models'])!={
                'zero','linear','tiny','small','tiny_tight','small_tight','tiny_both','small_both'}):
        raise ValueError('not a complete training panel')
    files=[];expected=[]
    for name,meta in report['models'].items():
        blob=pinned(folder/(name+'.pkml'),meta['sha'])
        vec=pinned(folder/(name+'.vectors'),meta['vectors'])
        n=len(vec.splitlines())
        if not n or n!=report['coverage']['probe']['arms'] or len(blob)!=meta['bytes']:
            raise ValueError('missing model or probe inputs')
        files.extend([blob,vec])
        identity=int.from_bytes(blob[-8:],'little')
        expected.append(f'PKML_OK vectors={n} bytes={len(blob)} hash={identity}')
    return report,files,expected


def verify(folder,report_sha,compiler,browser,**args):
    snapshot=inventory(folder)
    report,files,expected=corpus(folder,report_sha)
    with TemporaryDirectory() as tmp:
        new=Path(tmp)/'reproduced'
        if experiment(**args,sha=report['plan'],out=new)!=report_sha or inventory(new)!=snapshot:
            raise ValueError('unreproducible fit, packet or coverage')
    native,web=run_corpus(files,expected,compiler,browser)
    if inventory(folder)!=snapshot: raise ValueError('exports changed')
    return dict(report=report_sha,complete_refit=True,training_only=True,release_authorized=False,
                names=list(report['models']),native=native,web=web,
                tools={k:digest(Path(__file__).with_name(k)) for k in ('verify_diverse.py','batch_vectors.py','vectors.cpp')})


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for key in ('root','extension','catalog','frozen','sample','folder','report_sha','out'):
        cli.add_argument(key,type=str.lower if key=='report_sha' else Path)
    cli.add_argument('--compiler',required=True)
    cli.add_argument('--browser',required=True)
    args=vars(cli.parse_args());out=args.pop('out')
    if out.exists() or out.resolve().is_relative_to(args['folder'].resolve()):
        cli.error('new proof outside model directory required')
    atomic(out,verify(**args));print(digest(out))
