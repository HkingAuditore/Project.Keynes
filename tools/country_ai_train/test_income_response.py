import unittest
import numpy as np
from audit import decode
from income_response import fit, install, observations, rounded
from pathlib import Path
from tempfile import TemporaryDirectory
from test_tax_panel import packet
from collect import atomic
from train import Group
from test_fusion import blank
from train import AccumulatorRelative, DIMS, encode, infer


class IncomeTests(unittest.TestCase):
    def test_same_step_varies_by_state_without_changing_untaxed_arms(self):
        for dims in DIMS.values():
            parent = AccumulatorRelative(blank(dims))
            # A live path with a nonzero output must survive insertion.
            for i,(w,b,s) in enumerate(parent):
                w[0,123 if i==0 else 0] = 1<<min(5,s)
            head = np.zeros((32,2),dtype=int)
            head[1,1] = 64
            x = np.zeros((5,160),dtype=np.int64)
            x[:,122] = [0,41,-41,0,0]
            x[:,123] = [0,0,0,32767,-32768]
            before = encode(parent,x,0)
            blob = encode(install(parent,head),x,0)
            self.assertEqual(before,encode(parent,x,0))
            self.assertEqual(len(blob),len(before))
            q = decode(blob)[0]
            for income, expected in [(-32768,72),(0,72),(300,37),(615,0),(32767,0)]:
                x[:,32] = income
                out = infer(q,x)
                np.testing.assert_array_equal(out[:,1],[0,expected,-expected,0,0])
                np.testing.assert_array_equal(out[[0,3,4]],infer(parent,x)[[0,3,4]])

    def test_reject_connected_or_unrepresentable_paths(self):
        parent = AccumulatorRelative(blank(DIMS['tiny']))
        head = np.zeros((32,2),dtype=int)
        for bad in (head+128,head-128,head[:,:1],head.astype(float)):
            with self.assertRaises(ValueError):
                install(parent,bad)
        for layer in (0,1,2):
            q = AccumulatorRelative(blank(DIMS['tiny']))
            q[layer][0][:] = 1
            with self.assertRaises(ValueError):
                install(q,head)
        with self.assertRaises(ValueError):
            install(blank(DIMS['tiny']),head)

    def test_fit_uses_mask_and_training_worlds_only(self):
        def row(seed, gate):
            y = np.full(32,np.nan)
            y[3] = gate
            return seed,np.array([2048,gate*2048]),np.zeros(32,dtype=int),np.zeros(32,dtype=int),y
        data = [row(32100,0),row(32101,1)]
        head = fit(data,True)
        self.assertEqual(np.count_nonzero(head),1)
        self.assertEqual(head[3,1],1)
        self.assertFalse(fit(data,False)[:,1].any())
        np.testing.assert_array_equal(fit(data+[data[0]],True),head)
        for bad in ([], data[:1], data+[row(1122,1)], data+[row(1102,1)]):
            with self.assertRaises(ValueError):
                fit(bad,True)
        data[0][-1][1] = np.inf
        with self.assertRaises(ValueError):
            fit(data,True)

    def test_pre_rounding_fit_matches_deployed_residual(self):
        rng = np.random.default_rng(123)
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            groups = []
            for seed,income in [(32100,447),(32101,265)]:
                p = packet(seed)
                for i,action in enumerate(p['actions']):
                    action[4+32] = income
                    action[4+112] = 4096
                    action[4+120] = -1228 if i else 0
                folder = root/f'{seed}-62'
                folder.mkdir()
                atomic(folder/'group.json',p)
                x = np.array([a[4:] for a in p['actions']])
                groups.append(Group(x,np.zeros((4,32)),seed,62,1,(0,1,2,2)))
            for dims in DIMS.values():
                q = AccumulatorRelative(blank(dims))
                q[0][0][0,120] = -8
                q[0][0][0,122] = 6
                for w,b,s in q[1:-1]:
                    w[0,0] = 32
                q[-1][0][:,0] = rng.integers(-127,128,size=32)
                head = rng.integers(-127,128,size=(32,2))
                deployed = install(q,head)
                evidence = observations(root,groups,q)
                for i,(seed,z,arm,base,_) in enumerate(evidence):
                    g = groups[i//2]
                    self.assertEqual(seed,g.seed)
                    actual = infer(deployed,g.x).astype(np.int64)
                    expected = rounded(arm+head@z)-rounded(base)
                    np.testing.assert_array_equal(actual[3-i%2]-actual[1],expected)
            with self.assertRaises(ValueError):
                observations(root,groups+groups,q)
            with self.assertRaises(ValueError):
                observations(root,groups[:1],q)

    def test_exact_integer_rounding(self):
        np.testing.assert_array_equal(rounded(np.array([-2**32,-1024,-1023,1023,1024,2**32])),
                                      [-32768,-1,0,0,1,32767])