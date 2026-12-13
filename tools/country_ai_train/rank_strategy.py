"""Offline policy-score replay on previously audited validation packets, not live actions."""
import json
import sys
from pathlib import Path
import numpy as np
from audit import decode
from collect import atomic,digest
from content_identity import source_bound
from packet_audit import audit_packets
from rank_panel import lock,score
from scoring import weights,policy_score
from train import Q,infer,paired_groups,lineage,utility


def replay(g,model,profile):
    q,bounds,margin = model
    if not g.x[0,116] or not g.x[0,117] or 4 not in g.kinds:
        raise ValueError('expected research windows with complete observations')
    outside = np.flatnonzero(((g.x<bounds[0])|(g.x>bounds[1])).any(0)).tolist()
    scores = np.array([policy_score(row,profile) for row in infer(q,g.x)])
    winner = min(range(len(scores)),key=lambda i:(-scores[i],*g.targets[i]))
    actual = utility(g.y)*Q
    gap = int(scores[winner]-scores[g.baseline])
    reason = 'unsupported' if outside else 'margin' if gap<=margin else 'hybrid'
    pick = winner if reason=='hybrid' else g.baseline
    i,j = np.triu_indices(len(scores),1)
    ordered = np.sign(actual[i]-actual[j])
    valid = ordered!=0
    pair = (ordered*np.sign(scores[i]-scores[j])+1)/2
    return dict(seed=g.seed,day=g.day,baseline=g.baseline,scores=scores.tolist(),winner=winner,
                actual_q12=actual.tolist(),best=int(actual.argmax()),gap=gap,margin=margin,
                reason=reason,pick=pick,unsupported=outside,forced_regret=float(actual.max()-actual[winner]),
                rules_regret=float(actual.max()-actual[g.baseline]),announced_regret=float(actual.max()-actual[pick]),
                pair_accuracy=float(pair[valid].mean()) if valid.any() else None)


def panel(root,folder,spec,source,filename,sha,table):
    data = json.loads((root/filename).read_bytes())
    extra = root/'branches'
    groups = paired_groups(extra)
    if (groups['test'] or groups['train'] or not groups['validation'] or data['protocol']!=sha
            or data['added']!=lineage(extra) or data['release_authorized'] is not False
            or data['forced_scores']!=score(groups['validation'],folder,spec,extra)):
        raise ValueError('mismatched validation report')
    result = {name:[] for name in spec['models']}
    for g in groups['validation']:
        raw = json.loads((extra/f'{g.seed}-{g.day}'/'group.json').read_bytes())
        if raw['build']!=spec['build'] or not source_bound(raw['build'],source):
            raise ValueError('different policy catalog build')
        row = raw['reference']
        profile = weights(table,row['personality'],row['agenda'])
        for name in result:
            model = decode((folder/(name+'.pkml')).read_bytes())
            result[name].append(replay(g,model,profile))
    if data['added']!=lineage(extra):
        raise ValueError('changed validation groups')
    return result


def evaluate(root,sha,conditional,csha):
    folder = root/'locked'
    spec = lock(folder,sha)
    native = root/'native'
    evidence = audit_packets(root/'replay/survey.json',root/'vectors',native)
    source = json.loads((native/'paired.json').read_bytes())
    if evidence!=json.loads((native/'packet_audit.json').read_bytes()):
        raise ValueError('different native evidence')
    for entry in evidence['results']:
        name = {'shadow':'tiny_rank','linear':'linear_parent','tiny':'tiny_rank','small':'small_rank'}[entry['model']]
        if entry['sha256']!=spec['models'][name]['sha']:
            raise ValueError('wrong native weights')
    table = source['trials'][0]['preferences']
    baseline = panel(root,folder,spec,source,'rank_report.json',sha,table)
    targeted = panel(conditional,folder,spec,source,'report.json',csha,table)
    if lock(folder,sha)!=spec:
        raise ValueError('source drift')
    return dict(release_authorized=False,offline_diagnostic=True,native=digest(native/'packet_audit.json'),
                fixed=baseline,conditional=targeted)


if __name__=='__main__':
    root,sha,conditional,csha = sys.argv[1:]
    atomic(Path(root)/'rank_strategy.json',evaluate(Path(root),sha,Path(conditional),csha))