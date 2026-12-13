import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from audit import decode
from collect import digest
from coverage_audit import envelope, paired, pinned, replay
from land_network import DISABLED
from late_train import measure
from train import Group, HoldRelative, encode, quantize


class AuditTests(unittest.TestCase):
    def setUp(self):
        x = np.zeros((2,160),dtype=np.int64)
        x[:,122] = [-1,2]
        self.g = Group(x,np.zeros((2,32)),40100,392,0,(0,2),((0,-1,-1),(2,-1,-1)))
        self.q = HoldRelative(quantize([(np.zeros((160,32)),np.zeros(32))]))
        self.profile = [25,20,15,15,15,10]
        self.blob = encode(self.q,x,DISABLED)
        self.row = measure(self.g,decode(self.blob),self.profile)
        self.case = dict(full=self.row,targets=[list(a) for a in self.g.targets],forced_safety_vs_rules=[0]*4)

    def test_bounds_count_sides_not_coordinates(self):
        fit = self.g._replace(x=self.g.x*0)
        bounds, count = envelope([fit],self.g)
        self.assertEqual(count,2)
        with self.assertRaises(ValueError):
            replay(self.blob,bounds,self.g,self.profile,self.case)
        bounds,_ = envelope([self.g],self.g)
        self.assertEqual(replay(self.blob,bounds,self.g,self.profile,self.case),self.row)
        with self.assertRaises(ValueError):
            replay(encode(self.q,self.g.x,1),bounds,self.g,self.profile,self.case)
        for k,v in [('full',dict(self.row,gap=100)),('targets',[]),('forced_safety_vs_rules',[1]*4)]:
            with self.assertRaises(ValueError):
                replay(self.blob,bounds,self.g,self.profile,dict(self.case,**{k:v}))

    def test_same_subset_or_no_estimate(self):
        before = dict(self.row,outside=[1],reason='unsupported')
        self.assertIsNone(paired([before],[before])['supported_after'])
        self.assertEqual([r['supported'] for r in paired([before],[self.row])['supported_after']],[0,1])
        for bad in ([],[dict(before,outside=[2])],[dict(before,day=393)],[dict(before,actual=[0,1])]):
            with self.assertRaises(ValueError):
                paired([before],bad)

    def test_pinned_content(self):
        with TemporaryDirectory() as tmp:
            p = Path(tmp)/'file'
            p.write_bytes(self.blob)
            sha = digest(p)
            self.assertEqual(pinned(p,sha),self.blob)
            p.write_bytes(self.blob[:-1])
            with self.assertRaises(ValueError):
                pinned(p,sha)
