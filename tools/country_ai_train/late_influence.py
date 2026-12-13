"""Offline training influence only: never select or export a leave-one-out model."""
import sys
from pathlib import Path
import numpy as np
from collect import atomic,digest
from food_context import decode,infer
from late_audit import read_lock
from late_data import load
from late_head import fit
from late_train import profiles
from scoring import policy_score
from train import Q,utility


def components(y):
    # Decompose the common-mask utility without changing its denominator.
    parts = []
    for j in range(32):
        sample = np.where(np.isfinite(y),0.,np.nan)
        sample[:,j] = y[:,j]
        parts.append(utility(sample))
    values = np.stack(parts,axis=1)
    if not np.allclose(values.sum(1),utility(y),atol=1e-10,rtol=1e-12):
        raise ValueError('utility decomposition mismatch')
    return values


def diagnose(root,direction,sha):
    folder = root/'locked'
    spec = read_lock(folder,sha)
    groups,proof = load(root,direction/'models',spec['plan'])
    if proof['groups']!=spec['original'] or digest(root/'evidence.json')!=spec['evidence']:
        raise ValueError('wrong training evidence')
    table = profiles(groups,root/'branches',spec['table'])
    rows = []
    for name in ('tiny','small'):
        q = decode((folder/(name+'_parent.pkml')).read_bytes())[0]
        full = decode((folder/(name+'_economic.pkml')).read_bytes())[0]
        seeds = sorted({g.seed for g in groups})
        omitted = {s:fit(q,[g for g in groups if g.seed!=s],'economic')[0] for s in seeds}
        for g in groups:
            arm, = np.flatnonzero(g.x[:,120]!=g.x[0,120])
            actual = components(g.y*Q)[arm]
            predicted = components(np.where(np.isfinite(g.y),infer(full,g.x),np.nan))[arm]
            def gap(model):
                y = infer(model,g.x)
                weights = table[g.seed,g.day]
                return policy_score(y[arm],weights)-policy_score(y[0],weights)
            rows.append(dict(model=name,seed=g.seed,day=g.day,activate=bool(g.x[0,120]==0),
                             actual=actual.tolist(),predicted=predicted.tolist(),score=gap(full),
                             without={str(s):gap(v) for s,v in omitted.items()}))
    if read_lock(folder,sha)!=spec:
        raise ValueError('model changed')
    atomic(root/'influence.json',dict(training_only=True,release_authorized=False,protocol=sha,rows=rows))


if __name__=='__main__':
    root,direction,sha = sys.argv[1:]
    diagnose(Path(root),Path(direction),sha)