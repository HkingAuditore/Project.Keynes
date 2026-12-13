"""Verify the frozen validation models on the exact registered packet inputs."""
import argparse
import json
from pathlib import Path
import numpy as np
from audit import decode
from balanced_validation import check_protocol
from batch_vectors import run_corpus
from collect import atomic, digest
from coverage_audit import pinned
from rank_panel import verified
from train import lineage, vector_rows


def corpus(frozen,sha,capture,results,report_sha):
    spec = json.loads(pinned(frozen/'protocol.json',sha))
    if spec.get('objective')=='both':
        from fiscal_freeze import check_fiscal
        check_fiscal(spec)
    else:
        check_protocol(spec)
    report = json.loads(pinned(results/'report.json',report_sha))
    if (report['protocol']!=sha or report['release_authorized'] is not False
            or report['validation_only'] is not True or set(report['models'])!=set(spec['models'])):
        raise ValueError('unpaired validation results')
    groups,proof = verified(capture,spec)
    if proof!=report['groups']: raise ValueError('wrong validation group hashes')
    packets = [g.x for g in sorted(groups,key=lambda g:g.seed)]
    files,expected = [],[]
    for name,model_sha in spec['models'].items():
        blob = pinned(frozen/(name+'.pkml'),model_sha)
        data = pinned(results/(name+'.vectors'),report['models'][name]['vectors'])
        values = vector_rows(decode(blob)[0],packets)
        if not np.array_equal(values,np.loadtxt(data.splitlines(),dtype=np.int64)):
            raise ValueError('vector inputs or labels differ from frozen validation')
        files.extend([blob,data])
        identity = int.from_bytes(blob[-8:],'little')
        expected.append(f'PKML_OK vectors={len(values)} bytes={len(blob)} hash={identity}')
    if lineage(capture)!=proof: raise ValueError('validation changed')
    return files,expected,list(spec['models'])


def run(out,compiler,browser,**args):
    if out.exists(): raise ValueError('fresh vector proof required')
    files,expected,names = corpus(**args)
    native,web = run_corpus(files,expected,compiler,browser)
    if corpus(**args)!=(files,expected,names): raise ValueError('validation changed during run')
    atomic(out,dict(protocol=args['sha'],report=args['report_sha'],release_authorized=False,
                    validation_only=True,models=names,native=native,web=web,
                    sources={n:digest(Path(__file__).with_name(n)) for n in
                             ('balanced_vectors.py','batch_vectors.py','vectors.cpp')}))
    print(digest(out))


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for key in ('frozen','sha','capture','results','report_sha','out'):
        cli.add_argument(key,type=str.lower if key.endswith('sha') else Path)
    cli.add_argument('--compiler',required=True)
    cli.add_argument('--browser',required=True)
    run(**vars(cli.parse_args()))
