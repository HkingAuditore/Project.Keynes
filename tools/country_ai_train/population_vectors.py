"""Reconstruct one population experiment before exporting deterministic test vectors."""
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import numpy as np
from audit import decode
from collect import atomic,digest
from packet_vectors import trajectory_inputs
from population_eval import run,VARIANTS
from rank_panel import lock
from train import vector_rows


def export(root,rank,sha,prior,report_sha,variant,out):
    if out.exists() or variant not in VARIANTS:
        raise ValueError('new vector directory and known model variant required')
    report = root/'models/report.json'
    if digest(report)!=report_sha:
        raise ValueError('population report changed')
    with TemporaryDirectory(dir=out.parent) as temp:
        tmp = Path(temp)
        run(root,rank,sha,prior,tmp/'replay')
        if digest(tmp/'replay/report.json')!=report_sha:
            raise ValueError('population reproduction failed')
        data = json.loads(report.read_bytes())
        parent = rank/'locked'
        spec = lock(parent,data['parent'])
        packets,proof = trajectory_inputs(root/'scan/survey.json')
        if proof['survey_sha256']!=json.loads((root/'plan.json').read_bytes())['survey_sha256']:
            raise ValueError('population trajectories changed')
        stage = tmp/'vectors'
        stage.mkdir()
        results = dict(training_only=True,release_authorized=False,variant=variant,models={},source=proof,
                       packets=len(packets),arms=sum(map(len,packets)),report=report_sha)
        for name in ('linear','tiny','small'):
            if name=='linear':
                src = parent/'linear_parent.pkml'
                expected = spec['models']['linear_parent']['sha']
            else:
                src = root/f'models/{name}_{variant}.pkml'
                expected = data['models'][name][variant]['sha']
            path = stage/f'{name}.pkml'
            path.write_bytes(src.read_bytes())
            if digest(path)!=expected:
                raise ValueError('population export weight mismatch')
            target = stage/f'{name}.vectors'
            np.savetxt(target,vector_rows(decode(path.read_bytes())[0],packets),fmt='%d')
            results['models'][name] = dict(sha=expected,vectors=digest(target))
        if digest(report)!=report_sha or digest(root/'plan.json')!=sha:
            raise ValueError('experiment changed during export')
        atomic(stage/'packets.json',results)
        stage.rename(out)


if __name__=='__main__':
    root,rank,sha,prior,report,variant,out = sys.argv[1:]
    export(Path(root),Path(rank),sha,Path(prior),report,variant,Path(out))