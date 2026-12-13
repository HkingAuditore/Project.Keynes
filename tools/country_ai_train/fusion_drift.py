"""Audit spillover into unchanged-rate action rankings on real RULES packets."""
import argparse
from pathlib import Path
import numpy as np
from audit import check_lineage,decode
from collect import atomic,digest
from packet_vectors import trajectory_inputs
from scoring import policy_score
from train import DIMS,infer


PROFILE=[25,20,15,15,15,10]


def measure(xs,old,new):
    if not np.array_equal(old[1],new[1]):
        raise ValueError('different model support')
    lo,hi=old[1]
    rows=[]
    reversals=[]
    for packet,x in enumerate(xs):
        a,b=np.triu_indices(len(x),1)
        same=x[a,120]==x[b,120]
        a,b=a[same],b[same]
        if not len(a):
            continue
        ok=bool(((lo<=x)&(x<=hi)).all())
        y,z=[infer(model[0],x) for model in (old,new)]
        delta=z-y
        err=abs(delta[a]-delta[b]).max(1)
        u,v=[np.array([policy_score(row,PROFILE) for row in outputs]) for outputs in (y,z)]
        left,right=u[a]-u[b],v[a]-v[b]
        rows.extend(zip([ok]*len(a),err,np.sign(left)!=np.sign(right),left*right<0,x[a,120]==x[0,120]))
        for i in np.flatnonzero(left*right<0):
            reversals.append(dict(packet=packet,arms=[int(a[i]),int(b[i])],supported=ok,
                                  before=int(left[i]),after=int(right[i])))
    if not rows:
        raise ValueError('no matched comparisons')
    data=np.array(rows)
    result=dict(reversals=reversals)
    for label,sub in [('all',data),('supported',data[data[:,0]==1]),
                      ('same_as_hold',data[data[:,4]==1]),('joint_change',data[data[:,4]==0])]:
        result[label]=dict(n=len(sub),max=int(sub[:,1].max()) if len(sub) else None,
                           changed=int((sub[:,1]>0).sum()),ordering=int(sub[:,2].sum()),
                           strict_reversals=int(sub[:,3].sum()))
    return result


def run(scan,groups,original,challenger):
    xs,source=trajectory_inputs(scan)
    result=dict(source=source,diagnostic_only=True,release_authorized=False,profile=PROFILE)
    for name in DIMS:
        paths=[root/(name+'.pkml') for root in (original,challenger)]
        hashes=[digest(p) for p in paths]
        for root in (original,challenger):
            check_lineage(groups,root)
        result[name]=dict(hashes=hashes,**measure(xs,*[decode(p.read_bytes()) for p in paths]))
        if hashes!=[digest(p) for p in paths]:
            raise ValueError('changed model during comparison')
    return result


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    for k in ('scan','groups','original','challenger','out'):
        cli.add_argument(k,type=Path)
    args=cli.parse_args()
    atomic(args.out,run(args.scan,args.groups,args.original,args.challenger))