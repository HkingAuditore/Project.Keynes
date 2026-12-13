import unittest
import numpy as np
from train import Group
from fiscal_contrasts import pairs, fit_head


class ContrastTests(unittest.TestCase):
    def setUp(self):
        x=np.zeros((5,160),dtype=int)
        x[1:,120]=-1228
        x[1,122]=x[4,122]=41
        x[2,122]=-41
        x[3,124]=-82
        x[4,120]=0
        y=np.zeros((5,32))
        y[:,0]=[0,4,3,2,1]
        y[2,1]=np.nan
        kinds=(0,1,2,2,3)
        self.g=Group(x,y,40100,393,1,kinds,tuple((k,-1,-1) for k in kinds))

    def test_rule_and_alternative_pairs_exclude_hold_with_different_food(self):
        tax=pairs(self.g,2)
        self.assertEqual(tax,[(1,2),(1,3),(2,3)])
        self.assertEqual(pairs(self.g,3),[(1,4)])
        self.g.x[2,120]=0
        with self.assertRaises(ValueError): pairs(self.g,2)
        with self.assertRaises(ValueError): pairs(self.g,4)

    def test_invalid_duplicates_and_no_validation_leakage(self):
        self.g.x[2]=self.g.x[1]
        with self.assertRaises(ValueError): pairs(self.g,2)
        for name in ('tax','food','both','unknown'):
            with self.assertRaises(ValueError): fit_head(None,[self.g._replace(seed=945)],name)

    def test_observed_outputs_only_and_training_isolation(self):
        from train import DIMS,HoldRelative,quantize
        dims=DIMS['tiny']
        q=HoldRelative(quantize([(np.full((a,b),.01),np.full(b,.5)) for a,b in zip(dims,dims[1:])]))
        values=self.g.y.copy();values[:,7]=np.nan
        g=self.g._replace(y=values)
        for option in ('tax','food','both'):
            for invalid in (g,g._replace(seed=945)):
                with self.assertRaises(ValueError): fit_head(q,[g,invalid],option)
            model=fit_head(q,[g,g._replace(seed=40101)],option)
            self.assertFalse(model[-1][0][7].any())
            self.assertTrue(model[-1][0][0].any())
            for a,b in zip(q[:-1],model[:-1]):
                for i,j in zip(a,b): np.testing.assert_array_equal(i,j)

    def test_no_proof_from_wrong_or_modified_panel(self):
        from verify_fiscal_contrasts import verify
        from tempfile import TemporaryDirectory
        from pathlib import Path
        from unittest.mock import patch
        from collect import atomic,digest
        with TemporaryDirectory() as tmp:
            root=Path(tmp);file=root/'matrix.json'
            atomic(file,dict(reports={}))
            with self.assertRaises(ValueError): verify(root,'bad',root)
            with patch('verify_fiscal_contrasts.experiment',return_value=digest(file)):
                with self.assertRaises(ValueError): verify(root,digest(file),root)
