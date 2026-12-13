import unittest
import numpy as np
from train import packet_batches, packet_gradient, fit, quantize, infer, DIMS, metrics, Group, utility


class PacketTests(unittest.TestCase):
    def test_batches_do_not_split_or_cross_snapshots(self):
        rng = np.random.default_rng(12)
        ref = np.repeat([1,3,20,35], [3,16,16,2])
        batches = list(packet_batches(ref,rng,limit=16))
        self.assertEqual(sorted(i for batch in batches for i in batch),list(range(len(ref))))
        for batch in batches:
            self.assertLessEqual(len(batch),16)
            for j in np.unique(ref[batch]):
                self.assertTrue(set(np.flatnonzero(ref==j)) <= set(batch))
        for bad in ([],[0],[1,2],[0,1,0],[-1,-1],[0]*17,[0.,0.]):
            with self.assertRaises(ValueError):
                list(packet_batches(np.array(bad),rng))

    def test_huber_gradient_matches_both_sides_of_every_pair(self):
        e = np.array([[.05,.2],[-.03,-.1],[.07,.1],[.2,.07],[.1,.03]])
        valid = np.ones_like(e,dtype=bool)
        valid[1,1] = False
        def loss(error):
            huber = lambda a: np.where(abs(a)<.1, a*a/2, .1*abs(a)-.005)
            total = 0.
            for ids in ([0,1,2],[3,4]):
                a,b = np.triu_indices(len(ids),1)
                r,m = error[ids],valid[ids]
                total += (huber(r)*m).sum()/len(ids)
                total += (huber(r[a]-r[b])*m[a]*m[b]).sum()/len(a)
            return total/4
        grad = packet_gradient(e,valid,np.array([1,1,1,3,3]))
        for i,j in np.ndindex(e.shape):
            h = np.zeros_like(e)
            h[i,j] = 1e-6
            # At |error|=.1 Huber switches curvature. Cancel the linear
            # finite-difference bias at that point without weakening precision.
            full = (loss(e+h)-loss(e-h))/2e-6
            half = (loss(e+h/2)-loss(e-h/2))/1e-6
            self.assertAlmostEqual(grad[i,j],2*half-full,places=9)
        e[1,1] = np.nan
        np.testing.assert_array_equal(grad,packet_gradient(e,valid,np.array([0,0,0,4,4])))

    def test_missing_label_does_not_reverse_matched_ranking(self):
        y = np.zeros((2,32))
        y[0,11] = np.nan
        y[1,11] = -100
        y[1,8] = .1
        y[:,10] = np.nan
        self.assertAlmostEqual(utility(y)[1],.1*.15*.4/2)
        x = np.zeros((2,160))
        g = Group(x,y,940,34,0,(0,1))
        stat = metrics([g],lambda x:np.nan_to_num(y))
        self.assertEqual(stat['pair_accuracy'],1.)
        self.assertEqual(stat['regret'],0.)
        self.assertEqual(stat['groups'][0]['excluded_outputs'],[10,11])

    def test_unobserved_ranking_and_nonfinite_predictions_refused(self):
        with self.assertRaisesRegex(ValueError,'no common'):
            utility(np.full((3,32),np.nan))
        g = Group(np.zeros((2,160)),np.zeros((2,32)),940,34,0,(0,1))
        for bad in (np.full((2,32),np.nan), np.zeros((2,31))):
            with self.assertRaisesRegex(ValueError,'invalid policy'):
                metrics([g],lambda x:bad)

    def test_third_fit_must_win_on_validation(self):
        from unittest.mock import patch
        from train import select_mlp
        x = np.zeros((2,160))
        y = np.zeros((2,32))
        t = x,y,np.ones_like(y,dtype=bool)
        ref = np.zeros(2,dtype=int)
        for values,winner in (((0,0,0),'hold'), ((.2,.1,0),'all_pairs'), ((.2,0,0),'paired')):
            models = [[(np.eye(160,32),np.full(32,b))] for b in values]
            with patch('train.fit',side_effect=models) as fit_mock:
                _,report = select_mlp(DIMS['tiny'],t,t,ref,ref,all_pairs=True)
                self.assertEqual(report['selected'],winner)
                self.assertTrue(fit_mock.call_args_list[2].kwargs['all_pairs'])

    def test_integer_path_is_repeatable_and_masked(self):
        rng = np.random.default_rng(22)
        x,y = rng.normal(size=(7,160)),rng.normal(size=(7,32))*.02
        m = np.ones_like(y,dtype=bool)
        m[:,10]=False
        t = x,y,m
        ref = np.array([1,1,1,3,3,3,3])
        def run():
            q=quantize(fit(DIMS['tiny'],t,t,train_ref=ref,val_ref=ref,all_pairs=True))
            return infer(q,x*4096)
        actual = run()
        np.testing.assert_array_equal(actual,run())
        self.assertFalse(actual[:,10].any())
        with self.assertRaises(ValueError):
            fit(DIMS['tiny'],t,t,all_pairs=True)