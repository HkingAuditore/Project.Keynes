"""Replay-verified research head experiment with paired leave-whole-world-out diagnostics."""
import json
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from collect import atomic,digest
from food_context import decode,infer,pack,vectors
from lane_audit import report
from lane_head import fit,check,OUTPUT
from late_data import envelope
from late_train import measure,profiles,summary
from packet_vectors import trajectory_inputs
from stable_train import verify
from train import paired_groups,lineage,Q,vector_rows


def completion_metrics(cases):
    result = {}
    for key in ('move','other'):
        rows = [(y,p,b) for r in cases for i,(y,p,b) in enumerate(zip(
            r['completion90'],r['predicted90'],r['parent90'],strict=True))
            if i and (i in r['moves'])==(key=='move')]
        if not rows:
            continue
        y,p,b = np.array(rows).T
        if not np.isfinite(y).all():
            raise ValueError('missing completion observations')
        result[key] = dict(arms=len(rows),losses=int(sum(y<0)),predicted_losses=int(sum(p<0)),
                           false_losses=int(sum((y>=0)&(p<0))),missed_losses=int(sum((y<0)&(p>=0))),
                           mae_q12=float(abs(y-p).mean()),parent_mae_q12=float(abs(y-b).mean()))
    return result


def train(root,old,project,prior,parent_sha,early_sha,long_sha,out):
    if out.exists():
        raise ValueError('fresh experiment required')
    spec = verify(prior/'locked',parent_sha)
    groups,table,proof = [],{},{}
    for folder,ref,sha in ((root,old,early_sha),(root/'long',None,long_sha)):
        evidence = report(folder,ref,project,sha)
        if evidence!=json.loads((folder/'allocation.json').read_bytes()):
            raise ValueError('changed allocation results')
        extra = folder/'branches'
        rows = paired_groups(extra)['train']
        if lineage(extra)!=evidence['groups'] or proof.keys()&evidence['groups'].keys():
            raise ValueError('overlapping or changed interventions')
        proof.update(evidence['groups'])
        groups.extend(rows)
        table.update(profiles(rows,extra,spec['table']))
    worlds = sorted({g.seed for g in groups})
    if (len(worlds)<3 or any(sum(g.seed==s for g in groups)!=3 for s in worlds)
            or evidence['revision']!=json.loads((root/'allocation.json').read_bytes())['revision']):
        raise ValueError('different simulation revision or incomplete worlds')
    packets,source = trajectory_inputs(root/'long/survey.json')
    result = dict(release_authorized=False,training_only=True,revision=evidence['revision'],groups=proof,
                  parent=parent_sha,plans=[early_sha,long_sha],models={},source=source,
                  tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                         ('lane_train','lane_head','lane_audit','research','late_train','late_data','food_context')})
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp)/'models'
        stage.mkdir()
        for name in ('linear','tiny','small'):
            key = 'linear_parent' if name=='linear' else name+'_stable'
            path = prior/'locked'/(key+'.pkml')
            q,b,m = decode(path.read_bytes())
            cases,controls,folds = [],[],[]
            for s in worlds:
                sub = [g for g in groups if g.seed!=s]
                bounds = envelope(b,groups,s)
                net,head = (q,None) if name=='linear' else fit(q,sub)
                model = decode(pack(net,bounds,m)) if head else (q,b,m)
                for g in groups:
                    if g.seed!=s:
                        continue
                    if head:
                        check(q,model[0],g.x,head['domain'])
                    profile = table[g.seed,g.day]
                    r = measure(g,model,profile)
                    r['completion90'] = (g.y[:,OUTPUT]*Q).tolist()
                    r['predicted90'] = infer(model[0],g.x)[:,OUTPUT].tolist()
                    r['parent90'] = infer(q,g.x)[:,OUTPUT].tolist()
                    r['moves'] = np.flatnonzero(g.x[:,159]==Q).tolist()
                    cases.append(r)
                    controls.append(measure(g,(q,model[1],m),profile))
                folds.append(dict(held=s,head=head))
            file = stage/(name+'.pkml')
            head = None
            if name=='linear':
                file.write_bytes(path.read_bytes())
            else:
                final,head = fit(q,groups)
                file.write_bytes(pack(final,envelope(b,groups),m))
            net,limits,margin = decode(file.read_bytes())
            if (margin!=m or file.stat().st_size!=path.stat().st_size or
                    not np.array_equal(limits,b if not head else envelope(b,groups))):
                raise ValueError('model size, threshold or bounds mismatch')
            changed = sum(check(q,net,x,head['domain']) for x in packets) if head else 0
            vec = stage/(name+'.vectors')
            np.savetxt(vec,vectors(net,packets) if head else vector_rows(net,packets),fmt='%d')
            result['models'][name] = dict(sha=digest(file),vectors=digest(vec),bytes=file.stat().st_size,margin=m,
               head=head,changed=changed,arms=sum(map(len,packets)),folds=folds,cases=cases,controls=controls,
               completion=completion_metrics(cases),summary=summary(cases),control_summary=summary(controls))
        if (verify(prior/'locked',parent_sha)!=spec or digest(root/'plan.json')!=early_sha
                or digest(root/'long/plan.json')!=long_sha or trajectory_inputs(root/'long/survey.json')[1]!=source
                or {**lineage(root/'branches'),**lineage(root/'long/branches')}!=proof):
            raise ValueError('changed inputs during export')
        atomic(stage/'report.json',result)
        stage.rename(out)
    return digest(out/'report.json')


if __name__=='__main__':
    root,old,project,prior,parent_sha,early_sha,long_sha,out = sys.argv[1:]
    print(train(Path(root),Path(old),Path(project),Path(prior),parent_sha,early_sha,long_sha,Path(out)))