import unittest
import numpy as np
from balanced_head import mass, solve, readout
from train import Group, HoldRelative, quantize, DIMS


class BalancedTests(unittest.TestCase):
    def setUp(self):
        def packet(seed,day,n):
            x=np.zeros((n,160),dtype=int)
            x[:,122]=np.arange(n)*41
            y=np.zeros((n,32)); y[:,10]=np.nan
            y[1:,0]=.1
            return Group(x,y,seed,day,0,tuple(range(n)),tuple((i,-1,-1) for i in range(n)))
        self.groups=[packet(40100,392,3),packet(40100,397,5),packet(40101,392,4)]

    def test_mass_equal_per_world_then_date_then_alternative(self):
        w=mass(self.groups)
        np.testing.assert_allclose(w[[0,3,8]],0)
        np.testing.assert_allclose([sum(w[:3]),sum(w[3:8]),sum(w[8:])],[2.25,2.25,4.5])
        self.assertTrue((w[[1,2,4,5,6,7,9,10,11]]>0).all())
        for bad in ([],self.groups[:2],self.groups+self.groups[:1],
                    self.groups+[self.groups[0]._replace(seed=945)]):
            with self.assertRaises(ValueError): mass(bad)

    def test_huber_uses_crisis_without_imputing_absent_labels(self):
        x=np.ones((5,1)); y=np.zeros((5,32)); y[-1,0]=1; y[:,1]=np.nan
        wide=solve(x,y,np.ones(5),.1)
        tight=solve(x,y,np.ones(5),1/128)
        self.assertTrue(0<tight[0,0]<wide[0,0])
        self.assertFalse(tight[:,1:].any())
        for bad in (np.zeros(5),np.ones(4),np.full(5,np.nan),-np.ones(5)):
            with self.assertRaises(ValueError): solve(x,y,bad,.1)
        with self.assertRaises(ValueError): solve(x,y,np.ones(5),0)

    def test_only_last_layer_can_change(self):
        dims=DIMS['tiny']
        layers=[(np.zeros((a,b)),np.zeros(b)) for a,b in zip(dims,dims[1:])]
        layers[0][0][122,0]=1; layers[1][0][0,0]=1
        parent=HoldRelative(quantize(layers))
        q=readout(parent,self.groups,'balanced_tight')
        self.assertTrue(q[-1][0].any())
        self.assertFalse(parent[-1][0].any())
        self.assertFalse(q[-1][0][10].any())
        for a,b in zip(parent[:-1],q[:-1]):
            for i,j in zip(a,b): np.testing.assert_array_equal(i,j)
        with self.assertRaises(ValueError): readout(parent,self.groups,'bad')
        with self.assertRaises(ValueError): readout(list(parent),self.groups,'balanced_tight')
