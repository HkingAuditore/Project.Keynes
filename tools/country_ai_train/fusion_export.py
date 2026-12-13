"""Build a shadow-only challenger without modifying the selected PKML artifacts."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from audit import check_lineage,decode
from collect import atomic,digest
from feature_spec import SCHEMA
from food_fusion import coefficients,contrasts,drift,fuse
from readout_audit import reproduce
from risk import explain
from train import (AccumulatorRelative,DIMS,Q,batch,calibration_margin,dataset,encode,infer,lineage,masked_ridge,
                   metrics,observed_errors,paired_error,rule_indices,vector_rows)


def compare(groups,model):
    stats=metrics(groups,lambda x:infer(model,x)/Q)
    stats.pop('groups')
    x,y,mask=batch(groups)
    ref=rule_indices(groups)
    delta=infer(model,x*Q,ref)/Q-y
    stats['paired_objective']=float(paired_error(delta,mask,ref))
    return stats


def export(groups,original,out,*,variant='fusion'):
    if variant not in ('fusion','delta_base','delta_fusion'):
        raise ValueError('invalid fusion variant')
    if out.exists():
        raise ValueError('need a new challenger directory')
    before=lineage(groups)
    identity=digest(original/'report.json')
    reproduce(groups,original)
    parts=dataset(groups)
    train,val=parts['train'],parts['validation']
    raw,y,mask=batch(train)
    raw=(raw*Q).astype(np.int64)
    v,vy,vm=batch(val)
    ref=rule_indices(val)
    h=coefficients(train)
    report=dict(eligible=False,release_authorized=False,experiment='food_fusion_v1' if variant=='fusion' else variant,schema=SCHEMA,
                original=identity,input_sha256=before,contrasts=len(contrasts(train)[0]),
                worlds=len({g.seed for g in train}),sources={k:digest(Path(__file__).with_name(k+'.py'))
                for k in ('food_fusion','fusion_export','stress_model','channels','train','readout_audit')})
    out.parent.mkdir(exist_ok=True,parents=True)
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage=Path(tmp)/'models'
        stage.mkdir()
        for name in ('linear',*DIMS):
            data=(original/(name+'.pkml')).read_bytes()
            parent,bounds,old_margin=decode(data)
            if not np.array_equal(bounds,[raw.min(0),raw.max(0)]):
                raise ValueError('unexpected parent bounds')
            explain(val,parent,old_margin)
            if name=='linear':
                from train import quantize
                model=quantize([(masked_ridge(raw/Q,y,mask),np.zeros(32))])
            else:
                merged=fuse(parent,h)
                if variant=='fusion':
                    model=merged
                else:
                    model=AccumulatorRelative(parent if variant=='delta_base' else merged)
            residual=abs(infer(model,v*Q,ref)/Q-vy)*vm
            margin=calibration_margin(residual)
            blob=encode(model,raw,margin)
            if len(blob)!=len(data) or (name=='linear' and blob!=data):
                raise ValueError('changed architecture or linear baseline')
            path=stage/(name+'.pkml')
            path.write_bytes(blob)
            restored,_,_=decode(blob)
            comparisons={k:dict(before=compare(gs,parent),after=compare(gs,restored),
                                unchanged_rate_drift=drift(gs,parent,restored)) for k,gs in parts.items()}
            report[name]=dict(sha256=digest(path),bytes=len(blob),margin=margin,original_margin=old_margin,
                              validation=explain(val,restored,margin),splits=comparisons)
            np.savetxt(stage/(name+'.vectors'),vector_rows(restored,[train[0].x,np.full((1,160),32767),
                                                                   np.full((1,160),-32768)]),fmt='%d')
            atomic(stage/(name+'.errors.json'),observed_errors(parts['test'],restored))
        check_lineage(groups,original)
        if before!=lineage(groups) or digest(original/'report.json')!=identity:
            raise ValueError('changed parent corpus or weights')
        atomic(stage/'report.json',report)
        check_lineage(groups,stage)
        stage.rename(out)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for k in ('groups','original','out'):
        cli.add_argument(k,type=Path)
    cli.add_argument('--variant',choices=['fusion','delta_base','delta_fusion'],default='fusion')
    export(**vars(cli.parse_args()))