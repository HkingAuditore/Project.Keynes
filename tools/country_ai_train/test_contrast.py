import unittest
from unittest.mock import patch
import numpy as np
from audit import decode
from train import (HoldRelative, hold_rows, contrast_gradient, quantize, fit, infer,
                   encode, raw_infer, select_mlp, DIMS, Q, vector_rows)


class ContrastTests(unittest.TestCase):
    def setUp(self):
        self.x = np.zeros((5,160),dtype=np.int64)
        self.x[:,120] = [-32768,32767,-1,32767,-32768]
        self.ref = np.array([1,1,1,3,3])
        w = np.zeros((160,32))
        w[120,0] = 1.
        self.q = HoldRelative(quantize([(w,np.zeros(32))]))

    def test_first_arm_not_rules_and_same_state_different_windows(self):
        ids = hold_rows(self.ref)
        np.testing.assert_array_equal(ids,[0,0,0,3,3])
        np.testing.assert_array_equal(infer(self.q,self.x,self.ref)[:,0],[0,32767,32767,0,-32768])
        np.testing.assert_array_equal(raw_infer(self.q,self.x)[:,0],self.x[:,120])
        np.testing.assert_array_equal(infer(self.q,self.x[:1]),np.zeros((1,32)))
        self.x[4,119] = 1
        for ref in (self.ref,None):
            with self.assertRaises(ValueError):
                infer(self.q,self.x,ref)
        for bad in ([],[0],[1,0],[0,0,0,0,0,0,0]*3,[3,3,3],[0.,0.]):
            with self.assertRaises(ValueError):
                hold_rows(np.array(bad))

    def test_contrast_trace_requires_zero_hold_even_on_fallback(self):
        from benchmark import check_trace
        hold = ';0 -1 -1 0'+' 0'*32
        for reason in ('margin','unsupported'):
            head = '0 0 0 5 '+reason
            self.assertEqual(check_trace(head+hold,'HYBRID',relative=True),reason)
            for bad in (hold[:-1]+'1',hold.replace('-1 0','-1 1'),hold.replace('-1 -1','6 -1')):
                with self.assertRaisesRegex(ValueError,'hold'):
                    check_trace(head+bad,'HYBRID',relative=True)

    def test_explicit_boundaries_in_vectors(self):
        rows = vector_rows(self.q,[self.x[:3],self.x[3:]])
        self.assertEqual(rows.shape,(5,225))
        np.testing.assert_array_equal(rows[:,192],[1,0,0,1,0])
        np.testing.assert_array_equal(rows[:,193:],infer(self.q,self.x,self.ref))
        np.testing.assert_array_equal(rows[:,160:192],raw_infer(self.q,self.x))

    def test_shared_reference_gradient_mask_and_saturation(self):
        y = np.array([[0.,0.],[.2,-.01],[.7,.2],[0.,0.],[-.1,.1]])
        mask = np.ones(y.shape,dtype=bool)
        mask[1,1]=False
        y[1,1]=np.nan
        z = np.array([[.02,.03],[.25,.02],[.1,9.],[.04,0.],[-.08,.05]])
        ids = hold_rows(self.ref)
        def objective(a):
            e = (np.clip(a-a[ids],-8,32767/Q)-y)[mask]
            return np.where(abs(e)<.1,.5*e*e,.1*abs(e)-.005).sum()/5
        result=contrast_gradient(z,y,mask,ids)
        for i,j in np.ndindex(y.shape):
            h=np.zeros_like(z)
            h[i,j]=1e-6
            self.assertAlmostEqual(result[i,j],(objective(z+h)-objective(z-h))/2e-6,places=8)
        self.assertEqual(result[2,1],0)
        for packet in (result[:3],result[3:]):
            np.testing.assert_allclose(packet.sum(0),0,atol=1e-15)

    def test_version_roundtrip_and_resealed_unknown_version(self):
        blob=encode(self.q,self.x,42)
        self.assertEqual(blob[4:8],b'\x02\x00\x00\x00')
        model,_,_=decode(blob)
        self.assertIsInstance(model,HoldRelative)
        np.testing.assert_array_equal(infer(model,self.x,self.ref),infer(self.q,self.x,self.ref))
        blob[4]=3
        h=14695981039346656037
        for b in blob[:-8]:
            h=((h^b)*1099511628211)&((1<<64)-1)
        blob[-8:]=h.to_bytes(8,'little')
        with self.assertRaises(ValueError):
            decode(blob)

    def test_multi_minibatch_does_not_mix_references(self):
        x=np.zeros((144,160))
        x[:,0]=np.repeat(np.arange(9),16)/16
        x[:,120]=np.tile(np.arange(16),9)/32
        ids=np.repeat(np.arange(0,144,16)+1,16)
        y=np.zeros((144,32))
        y[:,0]=x[:,120]*.01
        t=x,y,np.ones_like(y,dtype=bool)
        from train import contrast_gradient as original
        calls=[]
        def check(values,labels,mask,hold):
            np.testing.assert_array_equal(hold,np.repeat(np.arange(0,len(values),16),16))
            calls.append(len(values))
            return original(values,labels,mask,hold)
        with patch('train.contrast_gradient',side_effect=check):
            fit(DIMS['tiny'],t,t,train_ref=ids,val_ref=ids,contrast=True)
        self.assertEqual(set(calls),{16,128})
        x[17,0]=1
        with self.assertRaisesRegex(ValueError,'mixed training'):
            fit(DIMS['tiny'],t,t,train_ref=ids,val_ref=ids,contrast=True)

    def test_fit_and_tie_preference(self):
        x=self.x/(Q*128)
        y=np.zeros((5,32))
        mask=np.ones_like(y,dtype=bool)
        mask[:,1]=False
        t=x,y,mask
        dims=DIMS['tiny']
        q,report=select_mlp(dims,t,t,self.ref,self.ref,contrast=True)
        self.assertEqual(report['selected'],'hold')
        self.assertIn('contrast',report['validation_losses'])
        self.assertNotIsInstance(q,HoldRelative)
        y[:,0]=x[:,120]-x[hold_rows(self.ref),120]
        real=fit(dims,t,t,train_ref=self.ref,val_ref=self.ref,contrast=True)
        self.assertFalse(infer(HoldRelative(quantize(real)),x*Q,self.ref)[:,1].any())
        with self.assertRaises(ValueError):
            fit(dims,t,t,contrast=True)
        with patch('train.fit',return_value=[(np.eye(160,32,k=-120),np.zeros(32))]):
            q,report=select_mlp(dims,t,t,self.ref,self.ref,contrast=True)
            self.assertEqual(report['selected'],'contrast')
            self.assertIsInstance(q,HoldRelative)