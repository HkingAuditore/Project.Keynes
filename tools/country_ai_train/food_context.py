"""PKML4: broadcast the actual hold food rate inside the first layer only.

Wire features remain schema 3. Ordinary scalar vectors are unconditioned;
only an explicitly delimited hold-relative packet has a current food rate.
"""
from dataclasses import dataclass
import numpy as np
from audit import decode as legacy_decode,verify_predictions as legacy_verify
from population_head import attach
from train import AccumulatorRelative,encode,infer as legacy_infer,hold_rows,raw_infer


@dataclass(frozen=True)
class FoodContext:
    # Do not expose this as an iterable v3 model: calling legacy infer/encode
    # without packet conditioning must fail rather than silently downgrade it.
    layers: AccumulatorRelative


def versioned(blob,version):
    raw = bytearray(blob)
    raw[4:8] = version.to_bytes(4,'little')
    h = 14695981039346656037
    for byte in raw[:-8]:
        h = ((h^byte)*1099511628211)&((1<<64)-1)
    raw[-8:] = h.to_bytes(8,'little')
    return bytes(raw)


def pack(q,bounds,margin):
    if not isinstance(q,FoodContext) or bounds.shape!=(2,160) or bounds[:,119].any():
        raise ValueError('invalid hold policy envelope')
    return versioned(encode(q.layers,bounds,margin),4)


def decode(blob):
    if blob[4:8]!=b'\x04\0\0\0':
        return legacy_decode(blob)
    if not 668<=len(blob)<=65536 or versioned(blob,4)!=blob:
        raise ValueError('invalid context model hash or size')
    q,bounds,margin = legacy_decode(versioned(blob,3))
    if bounds[:,119].any():
        raise ValueError('reserved wire column must be zero')
    return FoodContext(q),bounds,margin


def contextual(x,ref=None):
    x = np.asarray(x)
    if (x.ndim!=2 or x.shape[1]!=160 or not len(x) or x.dtype.kind!='i' or x[:,119].any()
            or x.min() < -32768 or x.max()>32767 or (ref is None and len(x)>16)):
        raise ValueError('invalid food context packet')
    hold = np.zeros(len(x),dtype=int) if ref is None else hold_rows(ref)
    if len(hold)!=len(x) or not np.array_equal(x[:,:120],x[hold,:120]):
        raise ValueError('invalid hold row')
    result = x.copy()
    result[:,119] = x[hold,120]
    return result


def infer(q,x,ref=None):
    if isinstance(q,FoodContext):
        return legacy_infer(q.layers,contextual(x,ref),ref)
    return legacy_infer(q,x,ref)


def verify_predictions(x,baseline,targets,row,profile,mode,model):
    q,bounds,margin = model
    if isinstance(q,FoodContext):
        if tuple(targets[0])!=(0,-1,-1):
            raise ValueError('expected hold first')
        x = contextual(x)
        # Runtime checks support on the wire inputs. The raw lane is verified
        # zero above; the current rate is already checked on hold lane 120.
        bounds = bounds.copy()
        bounds[:,119] = x[0,119]
        model = q.layers,bounds,margin
    return legacy_verify(x,baseline,targets,row,profile,mode,model)


def directional(parent,head):
    if type(parent) is not AccumulatorRelative:
        raise ValueError('expected standard unconditioned parent')
    q,outputs = attach(parent,head)
    w,b,s = q[0]
    # Old models can have arbitrary initialization on this always-zero
    # input. Erase only this dead column on our private copy before reuse.
    w[:,119] = 0
    next_layer = q[1][0]
    ids = np.flatnonzero((w==0).all(1) & (b==0) & (next_layer==0).all(0))
    if not len(ids):
        raise ValueError('no disconnected context unit')
    i = ids[0]
    # relu(2048 + 2*current_rate). Off -> 2048, canceling the full
    # residual bias. Standard relief (-1228) -> zero, preserving training.
    w[i,119],b[i] = 16,16384
    if len(q)==4:
        outputs = np.flatnonzero(q[2][0][outputs].any(0))
    next_layer[outputs,i] = -32
    return FoodContext(q)


def vectors(q,packets):
    rows = []
    for x in packets:
        start = np.zeros(len(x),dtype=int)
        start[0] = 1
        rows.append(np.column_stack((x,raw_infer(q.layers,x),start,infer(q,x))))
    return np.vstack(rows)