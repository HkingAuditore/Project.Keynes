import unittest
import numpy as np
from food_context import contextual,decode,directional,infer,pack,versioned
from food_direction import compare
from population_head import attach,RAMPS
from test_factorial import model
from train import DIMS,encode,infer as legacy_infer


def fixtures():
    off = np.zeros((3,160),dtype=np.int64)
    off[:,[4,5,21,32]] = [200,3700,600,410]
    off[1,120] = -1228
    on = off[[1,0,2]]
    return off,on


class DirectionTests(unittest.TestCase):
    def test_both_directions_and_untrained_reserved_edges(self):
        off,on = fixtures()
        head = np.full((2,len(RAMPS)),12,dtype=int)
        for name in DIMS:
            parent = model(name)
            for w,b,s in parent:
                w[-1,-1] = 48
            parent[0][0][-1,119] = -24
            parent[0][0][-1,120] = 32
            old,_ = attach(parent,head)
            gated = directional(parent,head)
            stats = compare([off,on],parent,old,gated)
            self.assertEqual((stats['activation_before'],stats['activation_after'],stats['withdrawal_changes']),(1,0,2))
            self.assertEqual(parent[0][0][-1,119],-24)
            joined = np.vstack([off,on])
            ref = np.array([1,1,1,3,3,3])
            expected = np.vstack([infer(parent,off),infer(old,on)])
            np.testing.assert_array_equal(infer(gated,joined,ref),expected)
            self.assertFalse(joined[:,119].any())
            with self.assertRaises(TypeError):
                legacy_infer(gated,on)
            with self.assertRaises(ValueError):
                compare([off,on],parent,old,old)

    def test_strict_packet(self):
        off,on = fixtures()
        for i in (119,42):
            bad = on.copy()
            bad[1,i] = 10
            with self.assertRaises(ValueError):
                contextual(bad)
        for x in (off[:0],np.vstack([off]*6),on.astype(float),on[:,:159]):
            with self.assertRaises(ValueError):
                contextual(x)
        with self.assertRaises(ValueError):
            contextual(on,np.array([0,0]))

    def test_model_roundtrip_rejects_resealed_and_truncated(self):
        off,on = fixtures()
        bounds = np.stack([off.min(0),off.max(0)])
        q = directional(model(),np.ones((2,5),dtype=int))
        raw = pack(q,bounds,430)
        self.assertEqual(pack(*decode(raw)),raw)
        self.assertEqual(len(raw),14528)
        self.assertEqual(raw[4],4)
        bad = bytearray(raw)
        bad[20+320+119*2] = 1
        for blob in (raw[:-1],bad,versioned(bad,4),versioned(raw,5),versioned(raw[:-1],4)):
            with self.assertRaises(ValueError):
                decode(blob)
        bounds[1,119] = 1
        with self.assertRaises(ValueError):
            pack(q,bounds,430)
        linear = [(np.zeros((32,160),dtype='i1'),np.zeros(32,dtype='<i4'),3)]
        with self.assertRaises(ValueError):
            decode(versioned(encode(linear,off,430),4))