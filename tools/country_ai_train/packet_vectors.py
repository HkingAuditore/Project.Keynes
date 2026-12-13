"""Export all real arms with Python INT outputs, preserving contiguous decision packets."""
import argparse
import hashlib
import json
from survey import packets
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from audit import check_lineage, decode
from collect import atomic, digest
from train import dataset, vector_rows


def trajectory_inputs(scan):
    # This is only an input corpus. It need not share the training DLL and
    # must never be interpreted as counterfactual labels or paired outcomes.
    raw=scan.read_bytes()
    data=json.loads(raw)
    seeds=data['seeds']
    if (not seeds or any(type(s) is not int for s in seeds) or seeds!=sorted(set(seeds))
            or type(data['days']) is not int):
        raise ValueError('invalid survey timeline')
    verified=[]
    logs={}
    for seed in seeds:
        content=(scan.parent/str(seed)/'survey.log').read_bytes()
        logs[str(seed)]=hashlib.sha256(content).hexdigest()
        text=content.decode('utf8',errors='replace')
        if 'SCRIPT ERROR:' in text or ', 0 failures' not in text:
            raise ValueError('failed survey')
        records=[json.loads(line[10:]) for line in text.splitlines() if line.startswith('AI_SURVEY=')]
        verified.extend(packets(seed,data['days'],records))
    if verified!=data['packets']:
        raise ValueError('survey differs from game log')
    return ([np.asarray([a[4:] for a in p['actions']],dtype=np.int64) for p in verified],
            dict(survey_sha256=hashlib.sha256(raw).hexdigest(),logs=logs,labels_used=False))


def export(groups, models, out, survey=None):
    if out.exists():
        raise ValueError('use a fresh directory for verification vectors')
    check_lineage(groups, models)
    if survey is None:
        parts = dataset(groups)
        inputs = [g.x for split in ('train','validation','test') for g in parts[split]]
        source = {}
    else:
        inputs, source = trajectory_inputs(survey)
    result = dict(real_packets=len(inputs),real_arms=sum(map(len,inputs)),models={},
                  stress_rows=17 if survey is None else 0,release_authorized=False,**source)
    if survey is None:
        # Keep timing on live trajectories separate from boundary fixtures.
        edges = np.full((16,160),-32768,dtype=np.int64)
        for i in range(16):
            edges[i,120+i::16] = 32767
        inputs.extend([edges,np.full((1,160),32767)])
    out.parent.mkdir(parents=True,exist_ok=True)
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp)/'vectors'
        stage.mkdir()
        for name in ('linear','tiny','small'):
            model = stage/(name+'.pkml')
            model.write_bytes((models/model.name).read_bytes())
            layers,_,_ = decode(model.read_bytes())
            target = stage/(name+'.vectors')
            np.savetxt(target,vector_rows(layers,inputs),fmt='%d')
            result['models'][name] = dict(model=digest(model),vectors=digest(target))
        check_lineage(groups,models)
        if any(digest(models/(k+'.pkml'))!=v['model'] for k,v in result['models'].items()):
            raise ValueError('model changed during export')
        atomic(stage/'packets.json',result)
        stage.rename(out)


if __name__=='__main__':
    parser = argparse.ArgumentParser()
    for name in ('groups','models','out'):
        parser.add_argument(name,type=Path)
    parser.add_argument('--survey',type=Path,help='replay logged RULES inputs only, no labels or stress rows')
    export(**vars(parser.parse_args()))