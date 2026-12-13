"""Register one mixed fiscal window in each of eight fresh training worlds."""
import argparse
import json
from pathlib import Path
import numpy as np
from audit import decode
from collect import atomic,digest,split,target_slot
from coverage_audit import pinned
from fiscal_freeze import check_fiscal
from land_network import DISABLED
from packet_vectors import trajectory_inputs


def eligible(packet,days):
    return 365<packet['day']<=days-90 and {2,3,4}.issubset(a[0] for a in packet['actions'])


def sides(x):
    v=np.asarray(x,dtype=np.int64)
    return np.r_[-v.min(0),v.max(0)]


def choose(seeds,days,packets,bounds):
    if (len(seeds)!=12 or seeds!=sorted(set(seeds)) or bounds.shape!=(2,160)
            or (bounds[0]>bounds[1]).any() or any(split(s)!='train' for s in seeds)):
        raise ValueError('expected twelve ordered training worlds and valid bounds')
    seen=set();pool={}
    for p in packets:
        key=p['seed'],p['day']
        if key in seen or key[0] not in seeds: raise ValueError('duplicate or unexpected input')
        seen.add(key)
        if key[0] in seeds[:8] and eligible(p,days): pool[key]=p['actions']
    if {s for s,d in pool}!=set(seeds[:8]): raise ValueError('missing mixed policy decision')
    keys=sorted(pool)
    span=np.stack([sides([a[4:] for a in pool[k]]) for k in keys])
    initial=sides(bounds)
    # Compare only columns for which some training window is not yet covered.
    active=(span>initial).any(0)
    span=span[:,active];current=initial[active]
    def score(limit):
        missing=span>limit
        return int((~missing.any(1)).sum()),-int(missing.sum())
    before=score(current)
    used=set();selected=[]
    for _ in range(8):
        def priority(i):
            s,d=keys[i]
            return (*score(np.maximum(current,span[i])),-len(pool[keys[i]]),-s,-d)
        i=max((j for j,k in enumerate(keys) if k[0] not in used),key=priority)
        s,d=keys[i];used.add(s)
        selected.append(dict(seed=s,day=d,slot=target_slot(d),arms=len(pool[keys[i]])))
        current=np.maximum(current,span[i])
    after=score(current)
    cost=sum(r['arms']+1 for r in selected)
    return dict(selected=selected,probes=seeds[8:],mixed_windows=len(keys),planned_processes=cost,
                process_budget=cost,supported_before=before[0],supported_after=after[0],
                missing_before=-before[1],missing_after=-after[1])


def register(scan,frozen,sha):
    _,proof=trajectory_inputs(scan)
    data=json.loads(pinned(scan,proof['survey_sha256']))
    spec=json.loads(pinned(frozen/'protocol.json',sha))
    check_fiscal(spec)
    used={s for s,d in spec['fit_dates']}|{spec['stop']}
    if data['revision']!=spec['build'] or used.intersection(data['seeds']):
        raise ValueError('reused training world or changed build')
    _,bounds,margin=decode(pinned(frozen/'tiny_both.pkml',spec['models']['tiny_both']))
    if margin!=DISABLED: raise ValueError('unexpected intervention threshold')
    selection=choose(data['seeds'],data['days'],data['packets'],bounds)
    return dict(**selection,**proof,build=data['build'],revision=data['revision'],control=sha,
                training_only=True,release_authorized=False)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for key in ('scan','frozen','sha','out'):
        cli.add_argument(key,type=str.lower if key=='sha' else Path)
    args=vars(cli.parse_args());out=args.pop('out')
    if out.exists(): cli.error('new plan required')
    atomic(out,register(**args));print(digest(out))
