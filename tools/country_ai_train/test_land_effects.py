import unittest
import numpy as np

from land_effects import window
from train import Group


class LandEffectsTests(unittest.TestCase):
    def setUp(self):
        x = np.zeros((5, 160), dtype=np.int64)
        x[1:4, 138] = x[3, 139] = 4096
        x[2, 120] = 250
        y = np.zeros((5, 32))
        y[1, 30] = y[1, 15] = 1
        y[2, 30] = 10
        y[3, 4] = np.nan
        y[3, 31] = -1
        y[:, [10, 26]] = np.nan
        targets = ((0, -1, -1), (1, -1, 315), (3, -1, 315), (5, -1, 236), (5, -1, -1))
        self.group = Group(x, y, 940, 2879, 1, (0, 1, 3, 5, 5), targets)

    def test_excludes_inherited_targets_and_keeps_paired_controls(self):
        data = window(self.group)
        self.assertEqual(data['best_actions'], [1])
        self.assertEqual([r['action'] for r in data['rows']], [0, 1, 3, 4])
        hold, rules, reinforce, skip = data['rows']
        self.assertFalse(hold['same_package'])
        self.assertTrue(skip['same_package'])
        self.assertTrue(reinforce['reinforce'])
        self.assertIsNone(reinforce['delta']['hold']['30']['cash_per_initial_person_millions'])
        self.assertNotIn('utility_vs_rules', hold)
        self.assertLess(reinforce['utility_vs_rules'], 0)
        self.assertEqual(reinforce['delta']['rules']['90']['starts_minus_failures'], -1)
        self.assertEqual(rules['delta']['hold']['30']['starts_minus_failures'], 1)
        self.assertEqual(skip['delta']['rules']['90']['territory'], -1)

    def test_rejects_mixed_packages_missing_outcomes_and_heldout_seeds(self):
        group = self.group
        with self.assertRaises(ValueError):
            window(group._replace(seed=947))
        with self.assertRaises(ValueError):
            window(group._replace(targets=(*group.targets[:3], (5, -1, 315), group.targets[4])))
        for index in (120, 137, 143, 159):
            x = group.x.copy()
            x[3, index] = 1
            with self.assertRaises(ValueError):
                window(group._replace(x=x))
        group.y[3, 30] = np.nan
        with self.assertRaises(ValueError):
            window(group)
    def test_distinct_target_ranking_excludes_other_actions(self):
        from land_rank import rank
        r = rank(self.group,[20,10,50,-2,99])
        self.assertEqual([row['cell'] for row in r['targets']],[315,236])
        self.assertEqual((r['choice'],r['accuracy'],r['pairs'],r['regret_q12']),(1,1,1,0))
        self.assertEqual(rank(self.group,[0]*5)['accuracy'],.5)
        bad = rank(self.group,[0,1,0,2,0])
        self.assertEqual((bad['accuracy'],bad['choice']),(0,3))
        self.assertGreater(bad['regret_q12'],0)
        for scores in ([0]*4,[0,1,np.nan,2,3]):
            with self.assertRaises(ValueError):
                rank(self.group,scores)
        with self.assertRaises(ValueError):
            rank(self.group._replace(kinds=(0,1,3,3,5)),[0]*5)
        tied = self.group._replace(y=np.zeros_like(self.group.y))
        self.assertIsNone(rank(tied,[0]*5)['accuracy'])

    def test_coverage_distinguishes_ties_from_success(self):
        from land_coverage import inspect_targets
        bounds = np.zeros((2, 160), dtype=np.int64)
        tied = inspect_targets(self.group, [0, 0, 10, 0, -1], bounds)
        self.assertEqual(tied['cells'], [315, 236])
        self.assertEqual((tied['pairs'], tied['ties'], tied['correct']), (1, 1, 0))
        self.assertEqual(tied['features']['has_target']['outside'], 2)
        self.assertEqual(tied['changed_outcomes'], [15, 30, 31])
        self.assertEqual((tied['distinct_features'], tied['distinct_scores']), (2, 1))
        for scores, key in [([0, 1, 0, 0, 0], 'correct'), ([0, 0, 0, 1, 0], 'incorrect')]:
            self.assertEqual(inspect_targets(self.group, scores, bounds)[key], 1)
        for bad in (bounds[:, :-1], bounds.astype(float), np.stack([bounds[0]+1, bounds[1]])):
            with self.assertRaises(ValueError):
                inspect_targets(self.group, [0]*5, bad)
        with self.assertRaises(ValueError):
            inspect_targets(self.group._replace(seed=947), [0]*5, bounds)
