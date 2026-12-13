"""Regression only: replay known validation panels without training on them or pooling them."""
import json
from pathlib import Path
import sys
import numpy as np
from collect import atomic
from event_train import verify
from food_context import decode,infer
from late_audit import read_lock
from late_train import measure,profiles,summary
from rank_panel import verified
from stable_compare import matched
from stable_train import verify as parent_lock
from train import lineage


def compare(control,model,groups,table):
    if control[2]!=model[2] or not np.array_equal(control[1],model[1]):
        raise ValueError('support or threshold differs')
    panels = [[],[]]
    for g in groups:
        same = g.x[:,120]>=g.x[0,120]
        if not np.array_equal(infer(control[0],g.x)[same],infer(model[0],g.x)[same]):
            raise ValueError('non-activation outputs differ')
        for rows,q in zip(panels,(control,model)):
            rows.append(measure(g,q,table[g.seed,g.day]))
    return dict(paired=matched(*panels),control=summary(panels[0],True),event=summary(panels[1],True),
                rows=dict(control=panels[0],event=panels[1]))


def audit(root,prior,late,sha):
    spec = verify(root/'locked',sha)
    old = parent_lock(prior/'locked',spec['parent'])
    earlier = read_lock(late/'locked',old['parent'])
    result = dict(protocol=sha,retrospective_only=True,release_authorized=False,panels={})
    seen = set(spec['seeds'])
    for label,path,locked,lock_sha in (('late',late,earlier,old['parent']),('stable',prior,old,spec['parent'])):
        if locked['build']!=spec['build'] or locked['table']!=spec['table'] or seen.intersection(locked['seeds']):
            raise ValueError('incompatible or reused validation worlds')
        seen.update(locked['seeds'])
        extra = path/'validation'
        groups,before = verified(extra,locked)
        history = json.loads((path/'audit.json').read_bytes())
        if history['protocol']!=lock_sha or history['groups']!=before:
            raise ValueError('different historical panel')
        profile = profiles(groups,extra,spec['table'])
        entry = dict(groups=before,protocol=lock_sha,models={})
        for name in ('tiny','small'):
            control,model = [decode((root/'locked'/f'{name}_{suffix}.pkml').read_bytes()) for suffix in ('control','event')]
            entry['models'][name] = compare(control,model,groups,profile)
        result['panels'][label] = entry
        if lineage(extra)!=before:
            raise ValueError('historical data changed')
    if (verify(root/'locked',sha)!=spec or parent_lock(prior/'locked',spec['parent'])!=old
            or read_lock(late/'locked',old['parent'])!=earlier):
        raise ValueError('protocol changed during replay')
    atomic(root/'retrospective.json',result)


if __name__=='__main__':
    root,prior,late,sha = sys.argv[1:]
    audit(Path(root),Path(prior),Path(late),sha)