import unittest
import numpy as np
from audit import decode
from train import AccumulatorRelative,HoldRelative,encode,infer,raw_infer,vector_rows
from test_fusion import blank
from food_fusion import fuse
from fusion_drift import measure


class AccumulatorTests(unittest.TestCase):
    def test_remove_shared_offset_before_rounding_and_saturation(self):
        x=np.zeros((3,160),dtype=np.int64)
        x[:,122]=[0,1,2]
        model=blank((160,64,32,32))
        model[0][0][2,122]=8
        model[1][0][2,2]=32
        w,b,_=model[-1]
        w[0,2]=1
        w[1,2]=-1
        b[:2]=[1,-1]
        model=HoldRelative([*model[:-1],(w,b,2)])
        new=AccumulatorRelative(model)
        np.testing.assert_array_equal(infer(model,x)[:,:2],[[0,0],[1,-1],[1,-1]])
        expected=[[0,0],[0,0],[1,-1]]
        for bias in (1,2147483647,-2147483647):
            b[:2]=[bias,-bias]
            decoded,_,_=decode(encode(new,x,300))
            self.assertIsInstance(decoded,AccumulatorRelative)
            np.testing.assert_array_equal(infer(decoded,x)[:,:2],expected)
            np.testing.assert_array_equal(raw_infer(decoded,x),raw_infer(model,x))
            np.testing.assert_array_equal(vector_rows(decoded,[x])[:,193:195],expected)
        np.testing.assert_array_equal(infer(new,np.vstack([x,x[::-1]]),np.array([1]*3+[3]*3))[:,:2],
                                      expected+[[0,0],[0,0],[-1,1]])
        x[-1,119]=1
        with self.assertRaises(ValueError):
            infer(new,x)

    def test_subsidy_offset_never_changes_same_rate_hold_contrasts(self):
        x=np.zeros((3,160),dtype=np.int64)
        x[:,120]=-1228
        x[:,122]=[0,8,10]
        q=blank((160,64,32,32))
        q[0][0][2,122]=8
        q[1][0][2,2]=32
        q[-1][0][0,2]=127
        # 10*127 crosses the half step 1024; adding 1228*8 first hides it.
        head=np.zeros((32,3))
        head[0,0]=1/2048
        alt=fuse(q,head)
        limits=np.array([x.min(0),x.max(0)])
        def diff(cls):
            return measure([x],(cls(q),limits),(cls(alt),limits))['all']['changed']
        self.assertGreater(diff(HoldRelative),0)
        self.assertEqual(diff(AccumulatorRelative),0)

    def test_drift_partitions_pairs_by_hold_rate(self):
        x=np.zeros((5,160),dtype=np.int64)
        x[2:,120]=4
        model=(AccumulatorRelative(blank((160,64,32,32))),np.zeros((2,160)))
        result=measure([x],model,model)
        self.assertEqual([result[k]['n'] for k in ('all','same_as_hold','joint_change','supported')],
                         [4,1,3,0])
        self.assertIsNone(result['supported']['max'])

    def test_reject_linear_accumulator_format(self):
        with self.assertRaises(ValueError):
            encode(AccumulatorRelative(blank((160,32))),np.zeros((1,160)),0)