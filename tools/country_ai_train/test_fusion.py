import unittest
from unittest.mock import patch
from fusion_drift import measure
import numpy as np
from food_fusion import coefficients,contrasts,drift,fit_readout,fuse
from fusion_cv import refit
from fusion_risk import tail_head,summarize_risk
from test_stress import group
from train import DIMS,HoldRelative,Q,encode,infer,raw_infer


def blank(dims):
    return HoldRelative((np.zeros((m,n),dtype='i1'),np.zeros(m,dtype='<i4'),s)
                        for n,m,s in zip(dims,dims[1:],[3]+[5]*(len(dims)-3)+[11]))


class FusionTests(unittest.TestCase):
    def setUp(self):
        self.a=group(940,100,.01)
        self.b=group(941,1200,.2)
        self.data=[self.a,self.b]

    def test_matched_arms_require_same_nonfood_package(self):
        a,b=self.data
        x=np.vstack([a.x,a.x[0]])
        x[-1,122]=256
        mixed=a._replace(x=x,kinds=(0,3,2),y=np.vstack([a.y,a.y[0]]))
        z,y,w=contrasts([a,b,mixed._replace(day=93)])
        self.assertEqual(z.shape,(3,2,160))
        np.testing.assert_array_equal(w,[.5,1.,.5])
        np.testing.assert_array_equal(y[0],y[2])
        starts=a._replace(x=a.x[::-1],y=a.y[::-1])
        np.testing.assert_array_equal(coefficients([starts,b]),coefficients(self.data))
        mixed=mixed._replace(targets=((0,-1,-1),(3,1,-1),(2,-1,-1)))
        with self.assertRaises(ValueError):
            contrasts([mixed,b])
        for bad in ([a],[a,a,b],[a,b._replace(seed=945)],[a,b._replace(seed=947)]):
            with self.assertRaises(ValueError):
                contrasts(bad)
        with self.assertRaises(ValueError):
            fit_readout(z,y,-w)

    def test_fusion_does_not_change_other_channel_weights_or_parent(self):
        head=coefficients(self.data)
        np.testing.assert_array_equal(head,tail_head(self.data,1))
        self.assertFalse(head[[10,26]].any())
        for dims in DIMS.values():
            q=blank(dims)
            q[0][0][2,122]=8
            for w,b,s in q[1:-1]:
                w[2,2]=32
            q[-1][0][7,2]=64
            old=encode(q,self.a.x,100)
            merged=fuse(q,head)
            self.assertEqual(encode(q,self.a.x,100),old)
            self.assertEqual(len(old),len(encode(merged,self.a.x,100)))
            x=self.b.x.copy()
            x[0,120]=0
            x[1,122]=Q
            self.assertEqual(infer(q,x)[1,7],128)
            self.assertEqual(drift([self.b._replace(x=x)],q,merged)['max_abs_q12'],0)
            self.assertTrue(infer(merged,self.b.x)[1].any())

    def test_integer_splitting_exact_for_both_signs(self):
        for dims in DIMS.values():
            parent=blank(dims)
            h=np.zeros((32,3))
            h[0]=[128,-194,260]
            h[1]=-h[0]
            model=fuse(parent,h/2048)
            x=self.b.x
            hidden=raw_infer(model[:-1],x)
            # raw_infer skips ReLU on the last layer; these final copied
            # activations are all nonnegative.
            expected=hidden[:,[0,1,8]]@h.T
            actual=hidden@model[-1][0].T
            np.testing.assert_array_equal(actual,expected)
            self.assertTrue(actual.any())
            with self.assertRaises(ValueError):
                fuse(parent,np.full_like(h,127*7/2048))

    def test_refuse_cross_channel_or_bad_scale(self):
        q=blank(DIMS['tiny'])
        h=np.zeros((32,3))
        for bad in (tuple(q),HoldRelative([(q[0][0],q[0][1],4),*q[1:]])):
            with self.assertRaises(ValueError):
                fuse(bad,h)
        q[0][0][2,120]=1
        with self.assertRaises(ValueError):
            fuse(q,h)
        with self.assertRaises(ValueError):
            refit(self.data,[self.a],[self.b])
        with self.assertRaises(ValueError):
            tail_head(self.data,0)

    def test_distinguish_reversal_from_tie_and_ignore_rate_change(self):
        x=np.zeros((4,160),dtype=int)
        x[3,120]=-1228
        old=np.zeros((4,32),dtype=int)
        old[1,0]=100
        new=old.copy()
        new[1,0]=-100
        new[2,0]=100
        bounds=np.array([x.min(0),x.max(0)])
        with patch('fusion_drift.infer',side_effect=[old,new]):
            result=measure([x],(None,bounds),(None,bounds))
        self.assertEqual(result['supported']['n'],3)
        self.assertEqual(result['all']['ordering'],3)
        self.assertEqual(result['all']['strict_reversals'],2)
        with self.assertRaises(ValueError):
            measure([x],(None,bounds),(None,bounds+1))
        with self.assertRaises(ValueError):
            measure([x[2:]],(None,bounds),(None,bounds))

    def test_warning_must_change_the_action_to_prevent_loss(self):
        case=dict(seed=940,day=3,truth=dict(gain=-20,welfare=-50),base=dict(gain=-1),risk=dict(welfare=-60))
        bad=dict(case,seed=941,base=dict(gain=1),risk=dict(welfare=-1))
        d=summarize_risk([case,bad])
        self.assertEqual(d['caught'],1)
        self.assertEqual(d['with_warning']['losses'],1)
        self.assertEqual(d['with_warning'],d['ungated'])
        for invalid in ([],[case,case],[dict(case,seed=945)]):
            with self.assertRaises(ValueError):
                summarize_risk(invalid)