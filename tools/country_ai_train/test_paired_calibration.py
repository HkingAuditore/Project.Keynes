import unittest
import numpy as np
from paired_calibration import measure, world_bound
from test_validation_panel import sample
from train import quantize


def window(seed=1122, day=94):
    g = sample(seed, 1, day)
    g.y[:, 26] = np.nan
    return g._replace(baseline=1)


class PairedTests(unittest.TestCase):
    def setUp(self):
        q = quantize([(np.zeros((160,32)), np.zeros(32))])
        self.model = (q, np.zeros((2,160)), 0)

    def test_world_max_relative_to_rules(self):
        other = window(day=184)
        other.y[1,4] = .25
        result = measure([window(), other, window(1123)], self.model)
        self.assertEqual((result['windows'],result['worlds']), (3,2))
        first, second, _ = result['rows']
        self.assertEqual(first['actual'][1], 0)
        self.assertLess(first['actual'][0], 0)
        self.assertEqual(result['worst_optimism'], -first['actual'][0])
        self.assertGreater(first['worst_optimism'], second['worst_optimism'])
        self.assertIsNone(result['world_bound_q12'])

    def test_support_and_forced_loss_are_separate(self):
        g = window()
        g.x[1,120] = 1
        result = measure([g], self.model)
        self.assertEqual((result['forced_losses'],result['forced_wins']), (1,0))
        self.assertEqual(result['rules_regret'], 0)
        self.assertEqual(result['supported'], 0)
        self.assertEqual(len(result['rows'][0]['unsupported']), 1)
        self.assertFalse(result['rows'][0]['above_stored_margin'])

    def test_cutoff(self):
        self.assertIsNone(world_bound([0]*18))
        self.assertEqual(world_bound([4.1]+[0]*18), 5)
        self.assertEqual(world_bound([5.5,20]+[0]*37), 6)
        for v in ([], [np.nan], [np.inf], [-1], [[1]]):
            with self.assertRaises(ValueError):
                world_bound(v)

    def test_refuse_incomplete_or_unrelated(self):
        for groups in ([], [window(),window()], [window(1102)], [window(1100)],
                       [window()._replace(baseline=2)]):
            with self.assertRaises(ValueError):
                measure(groups, self.model)
        for index,value in ((0,np.inf), (0,np.nan), (26,0), (slice(None),np.nan)):
            g = window()
            g.y[:,index] = value
            with self.assertRaises(ValueError):
                measure([g], self.model)