import unittest
import numpy as np
from channels import channel_masks, initialize_food
from readout_audit import observations
from train import DIMS, Group, fit, forward, quantize, HoldRelative


class ReadoutTests(unittest.TestCase):
    def test_state_interacts_only_with_subsidy(self):
        for dims in DIMS.values():
            masks=channel_masks(dims,np.ones((4,32),bool))
            layers=[(np.zeros((a,b)),np.zeros(b)) for a,b in zip(dims,dims[1:])]
            units=initialize_food(layers,masks)
            self.assertEqual(len(set(units)),6)
            x=np.zeros((6,160))
            x[:,3]=1
            x[:,5]=1
            x[1::2,120]=-.3
            x[2:4,4]=.2
            x[4:,32]=.2
            hidden=forward(layers,x)[-2][:,units]
            changes=hidden[1::2]-hidden[::2]
            self.assertTrue((changes[0]!=changes[1]).any())
            self.assertTrue((changes[0]!=changes[2]).any())
            x[:,122:]=1
            np.testing.assert_array_equal(hidden,forward(layers,x)[-2][:,units])
            for (w,_),mask in zip(layers,masks):
                self.assertFalse(w[~mask].any())
            with self.assertRaises(ValueError):
                fit(dims,None,None,food_paths=True)

    def test_integer_audit_compares_relative_scores_to_rules(self):
        x=np.zeros((2,160),int)
        x[1,120]=4096
        y=np.zeros((2,32));y[1,0]=1
        g=Group(x,y,940,2,1,(0,3))
        w=np.zeros((160,32));w[120,0]=1
        layers=[(w,np.zeros(32))]
        q=HoldRelative(quantize(layers))
        r=observations([g],layers,q)
        self.assertLess(r['float']['peak'],0)
        self.assertEqual(r['float']['peak'],r['actual']['peak'])
        self.assertEqual(r['integer']['mae_to_float'],0)
        for bad in ([],[g._replace(seed=945)]):
            with self.assertRaises(ValueError):
                observations(bad,layers,q)