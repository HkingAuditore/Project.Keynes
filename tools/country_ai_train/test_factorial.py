import unittest
from types import SimpleNamespace
import numpy as np
from factorial import matched
from factor_audit import effects
from factor_fit import install,fit,full_packet
from test_joint_windows import packet
from train import AccumulatorRelative,DIMS,infer


def model(name='tiny'):
    dims = DIMS[name]
    return AccumulatorRelative((np.zeros((b,a),dtype=np.int8),np.zeros(b,dtype=np.int32),s)
                    for a,b,s in zip(dims,dims[1:],[3]+[5]*(len(dims)-3)+[11]))


def actions():
    p = packet()
    joint = p['actions'][1].copy()
    joint[0],joint[124] = 6,0
    p['actions'].append(joint)
    return p


class FiscalTests(unittest.TestCase):
    def test_exact_four_arms(self):
        p = actions()
        self.assertEqual(matched(p),dict(hold=0,business=1,food=2,joint=4))
        for col in (0,1,2,3,8,124,125,126,127,128,159):
            altered = actions()
            altered['actions'][-1][col] += 1
            self.assertIsNone(matched(altered))
        p['actions'].append(p['actions'][-1])
        with self.assertRaises(ValueError):
            matched(p)

    def test_nonadditive_and_missing(self):
        y = np.zeros((4,32))
        y[:,0] = [11,12,15,18]
        y[1,10] = np.nan
        mask = np.isfinite(y).all(0)
        result = effects(y,mask)
        self.assertEqual(result['interaction_q12'][0],2)
        self.assertAlmostEqual(result['interaction'],.1)
        self.assertIsNone(result['interaction_q12'][10])
        for bad in (y[:3],y[:,1:],np.full_like(y,np.inf)):
            with self.assertRaises(ValueError):
                effects(bad,mask)

    def test_gated_path_rejects_bad_model_and_preserves_singles(self):
        head = np.full(32,24,dtype=np.int64)
        x = np.array(actions()['actions'])[:,4:]
        for name in DIMS:
            parent = model(name)
            q = install(parent,head)
            self.assertFalse(infer(q,x).any())
            x[:,21] = 600
            self.assertFalse(infer(parent,x).any())
            # Prior subsidy receipt may persist after rules already cleared
            # the override. A tax cut with no hunger must not fire this path.
            self.assertFalse(infer(q,x).any())
            x[:,4] = 99
            self.assertFalse(infer(q,x)[:-1].any())
            self.assertTrue((infer(q,x)[-1]>0).all())
            x[:,4] = x[:,21] = 0
            parent[0][0][:] = 1
            with self.assertRaises(ValueError):
                install(parent,head)
        for bad in (head[:31],head.astype(float),head*10):
            with self.assertRaises(ValueError):
                install(model(),bad)

    def test_full_packet_keeps_unmatched_competitors(self):
        y = np.zeros((9,32))
        y[4,0] = 1
        pred = y.copy()
        pred[1,0] = 2
        result = full_packet(y,pred)
        self.assertEqual((result['best'],result['pick']),(4,1))
        self.assertGreater(result['forced_regret'],0)
        with self.assertRaises(ValueError):
            full_packet(y,pred[:4])

    def test_world_isolation_and_masked_fit(self):
        x = np.array(actions()['actions'])[:,4:]
        x[:,21] = 600
        x[:,4] = 99
        y = np.zeros((len(x),32))
        y[-1,0] = 0.01
        y[-1,1] = np.nan
        def row(seed):
            return SimpleNamespace(seed=seed,x=x,y=y),[0,1,2,4]
        for seeds in ([34100],[34100,34100],[34100,1122]):
            with self.assertRaises(ValueError):
                fit(model(),list(map(row,seeds)))
        head = fit(model(),[row(34100),row(34101)])
        self.assertGreater(head[0],0)
        self.assertFalse(head[1:].any())