import unittest
import numpy as np
from decision_loss import regret_gradient, stopping_regret
from test_land_head import packet
from train import utility


class DecisionLossTests(unittest.TestCase):
    def setUp(self):
        self.y = np.zeros((3,32))
        self.y[1,0] = .8
        self.y[2,0] = -.3
        self.mask = np.ones_like(self.y,dtype=bool)
        self.mask[0,5] = False
        self.hold = np.zeros(3,dtype=int)

    def test_cost_augmented_huber_matches_derivative(self):
        def loss(v):
            score = utility(np.where(self.mask,v-v[0],np.nan))
            actual = utility(np.where(self.mask,self.y,np.nan))
            gap = max(score-actual) - (score[1]-actual[1])
            return gap*gap/2 if gap<=.1 else .1*gap-.005
        for scale in (.1,4.):
            v = -self.y*scale
            grad = regret_gradient(v,self.y,self.mask,self.hold)
            for i,j in [(1,0),(2,1),(2,5),(0,2),(1,31)]:
                h = np.zeros_like(v)
                h[i,j] = 1.e-6
                self.assertAlmostEqual(grad[i,j],(loss(v+h)-loss(v-h))/2.e-6,places=9)
            np.testing.assert_allclose(grad.sum(0),0,atol=1.e-15)
            self.assertFalse(grad[:,5].any())
            self.assertLess(grad[1,0],0)
            self.assertLess(grad[2,1],0)

    def test_no_pressure_when_correct_and_no_arbitrary_tie_break(self):
        for v in (self.y,2*self.y):
            self.assertFalse(regret_gradient(v,self.y,self.mask,self.hold).any())
        self.y[0,0] = self.y[1,0]
        grad = regret_gradient(self.y*0,self.y,self.mask,self.hold)
        np.testing.assert_allclose(grad[0],grad[1])
        self.assertFalse(regret_gradient(self.y,self.y*0,self.mask,self.hold).any())

    def test_independent_windows_clipping_and_bad_inputs(self):
        v = np.zeros_like(self.y)
        one = regret_gradient(v,self.y,self.mask,self.hold)
        other = v.copy()
        other[2,0] = 99
        mixed = regret_gradient(np.vstack([v,other]),np.tile(self.y,(2,1)),
                                np.tile(self.mask,(2,1)),np.array([0,0,0,3,3,3]))
        np.testing.assert_array_equal(mixed[:3]*2,one)
        self.assertEqual(mixed[5,0],0)
        for bad in (np.array([0,0,2]),np.array([0,1,0]),np.array([1,1,1])):
            with self.assertRaises(ValueError):
                regret_gradient(v,self.y,self.mask,bad)
        with self.assertRaises(ValueError):
            regret_gradient(v,self.y,self.mask & False,self.hold)

    def test_stopping_uses_integer_tie_order_and_profile(self):
        g = packet(940)
        g.y[2,30] = 1
        q = np.zeros((3,32),dtype=np.int64)
        w = {(940,17):[25,20,15,15,15,10]}
        q[2,30] = 1
        self.assertGreater(stopping_regret([g],w,q),0)
        q[2,30] = 4096
        self.assertEqual(stopping_regret([g],w,q),0)
        for bad in (q[:2],q.astype(float),q+40000):
            with self.assertRaises(ValueError):
                stopping_regret([g],w,bad)
