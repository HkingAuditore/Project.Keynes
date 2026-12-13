import unittest
import numpy as np
from aliasing import analyze
from test_survey import packet
from train import Group


class AliasingTests(unittest.TestCase):
    def setUp(self):
        self.p = packet(2, 10)
        rows = self.p['actions']
        rows.append(rows[1].copy())
        y = np.zeros((3,32))
        y[:,10] = np.nan
        y[2,28] = 2
        self.g = Group(np.array(rows)[:,4:], y, 940, 2, 0, (0,3,3), tuple(tuple(r[:3]) for r in rows))

    def test_irreducible_error(self):
        result = analyze([self.p], [self.g])
        self.assertEqual(result['unequal_completion_pairs'], [0,1])
        self.assertEqual(result['unequal_utility_pairs'], 1)
        self.assertAlmostEqual(result['pooled_mae_floor'], 2/93)
        self.assertAlmostEqual(result['first_index_regret_floor'], .06)
        self.assertIsNone(result['output_mae_floor'][10])
        self.g.y[1,28] = np.nan
        result = analyze([self.p], [self.g])
        self.assertEqual(result['differing_pairs'], 0)
        self.assertEqual(result['pooled_mae_floor'], 0)
        self.assertIsNone(result['first_index_regret_floor'])

    def test_target_order_is_not_insertion_order(self):
        for row, tech in zip(self.p['actions'][1:], (9, 4)):
            row[:2] = [4, tech]
            x = row[4:]
            x[116] = x[117] = x[129] = 4096
            x[137], x[144] = 512, 1024
            row[4:] = x
        for row in self.p['actions']:
            row[120] = row[121] = 4096
        x = np.array(self.p['actions'])[:,4:]
        targets = ((0,-1,-1),(4,9,-1),(4,4,-1))
        g = self.g._replace(x=x, targets=targets, kinds=(0,4,4))
        result = analyze([self.p], [g])
        self.assertAlmostEqual(result['first_index_regret_floor'], .06)
        self.assertEqual(result['target_tie_regret_floor'], 0.)

    def test_rejects_mismatch_duplicates_and_leakage(self):
        for packets, groups in (([self.p], []), ([self.p]*2, [self.g]), ([self.p], [self.g]*2),
                                ([self.p], [self.g._replace(baseline=1)]),
                                ([self.p], [self.g._replace(x=self.g.x+1)]),
                                ([dict(self.p, seed=947)], [self.g._replace(seed=947)])):
            with self.assertRaises(ValueError):
                analyze(packets, groups)