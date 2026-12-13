"""Count independent training worlds behind single-instrument comparisons."""
import argparse
from itertools import combinations
from pathlib import Path
import numpy as np
from channels import ACTION, CHANNELS
from collect import atomic, split
from train import dataset, lineage


def evidence(groups):
    if (not groups or any(split(g.seed) != 'train' for g in groups)
            or len({(g.seed,g.day) for g in groups}) != len(groups)):
        raise ValueError('require unique training windows')
    result = {}
    for k,name in enumerate(CHANNELS):
        observed, changed = {}, {}
        windows, events = set(), set()
        pairs = hits = 0
        for g in groups:
            if (g.x.shape != (len(g.targets),160) or g.y.shape != (len(g.targets),32)
                    or not 2 <= len(g.targets) <= 16 or (g.x[:,:120] != g.x[0,:120]).any()):
                raise ValueError('inconsistent packet')
            for a,b in combinations(range(len(g.x)),2):
                # Exclude aliases of other instruments. IDs are only a check,
                # never a continuous feature or evidence of a visible change.
                delta = g.x[a,120:] != g.x[b,120:]
                if (delta[ACTION!=k].any() or not delta[ACTION==k].any()
                        or (name!='research' and g.targets[a][1]!=g.targets[b][1])
                        or (name!='land' and g.targets[a][2]!=g.targets[b][2])):
                    continue
                valid = np.isfinite(g.y[a]) & np.isfinite(g.y[b])
                if not valid.any():
                    continue
                pairs += 1
                windows.add((g.seed,g.day))
                observed.setdefault(g.seed,np.zeros(32,bool))[:] |= valid
                effect = valid & (g.y[a]!=g.y[b])
                if effect.any():
                    hits += 1
                    events.add((g.seed,g.day))
                    changed.setdefault(g.seed,np.zeros(32,bool))[:] |= effect
        result[name] = dict(observed_pairs=pairs,changed_pairs=hits,
            observed_windows=len(windows),changed_windows=len(events),
            observed_seeds=sorted(observed),changed_seeds=sorted(changed),
            observed_worlds_by_output=sum(observed.values(),np.zeros(32,int)).tolist(),
            worlds_by_output=sum(changed.values(),np.zeros(32,int)).tolist())
    return result


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('directory',type=Path)
    parser.add_argument('out',type=Path)
    args=parser.parse_args()
    before=lineage(args.directory)
    channels=evidence(dataset(args.directory)['train'])
    if lineage(args.directory)!=before:
        raise ValueError('changed dataset')
    atomic(args.out,dict(training_only=True,release_authorized=False,input_sha256=before,channels=channels))