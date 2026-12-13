import unittest
import numpy as np
from order_probe import summarize, run_block


class OrderTests(unittest.TestCase):
    def setUp(self):
        self.history = ['a','b','b','a']
        self.times = np.ones((4,20))

    def test_opposite_pairs_retained_even_when_pool_is_flat(self):
        self.times[1] *= 1.2
        self.times[2] *= .8
        result = summarize(self.times,self.history)
        self.assertFalse(result['forward']['within_timing_budget'])
        self.assertTrue(result['reverse']['within_timing_budget'])
        self.assertFalse(result['all_pairs_within_budget'])
        self.assertAlmostEqual(result['pooled']['mean_change_pct'],0)
        self.assertFalse(result['pooled']['within_timing_budget'])

    def test_invalid_or_different_runs(self):
        for history in ([],['a','b','c','a'],['a','b','b','c']):
            with self.assertRaises(ValueError):
                summarize(self.times,history)
        for times in (self.times[:3],self.times[:,:9],-self.times,self.times*np.nan):
            with self.assertRaises(ValueError):
                summarize(times,self.history)

    def test_small_label_and_order_are_bound(self):
        result = summarize(self.times,self.history,'small')
        self.assertNotIn('tiny',result)
        self.assertEqual(result['small']['mean_ms'],1)
        with self.assertRaisesRegex(ValueError,'unknown timing network'):
            summarize(self.times,self.history,'rules')
        for order in ([], ['rules','tiny','tiny','rules'], ['rules','small','rules','small']):
            with self.assertRaisesRegex(ValueError,'invalid crossover order'):
                run_block(None,None,None,None,None,lambda: dict(order=order),'small')

    def test_single_stall_is_not_trimmed(self):
        self.times[1,3] = 81
        result = summarize(self.times,self.history)
        self.assertEqual(result['tiny']['mean_ms'],3)
        self.assertFalse(result['pooled']['within_timing_budget'])