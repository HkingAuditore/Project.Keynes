import unittest
import numpy as np
from train import Group, calibration_margin, robust_head, masked_ridge, quantize
from world_cv import evaluate, folds, gated, summarize


class WorldCVTests(unittest.TestCase):
    def test_separate_training_worlds(self):
        def group(seed, day=2):
            return Group(None, None, seed, day, 0, ())
        groups = [group(940), group(941), group(942), group(943), group(941, 3)]
        rounds = list(folds(groups))
        self.assertEqual(len(rounds), 4)
        pairs = [(probe[0].seed, stop[0].seed) for _, stop, probe in folds(groups, exhaustive=True)]
        self.assertEqual(len(pairs), 12)
        self.assertEqual(len(set(pairs)), 12)
        for train, stop, probe in rounds:
            self.assertEqual(len(train + stop + probe), 5)
            self.assertEqual(len({g.seed for g in probe}), 1)
            self.assertEqual(len({g.seed for g in stop}), 1)
            self.assertFalse({g.seed for g in train} & {g.seed for g in stop + probe})
            self.assertNotEqual(stop[0].seed, probe[0].seed)
        for invalid in (groups[:2], groups + [group(945)], groups + [group(947)], groups*2):
            with self.assertRaises(ValueError):
                list(folds(invalid))

    def test_masked_outlier_does_not_move_fit(self):
        x = np.ones((12, 3))
        y = np.zeros((12, 3))
        y[-1] = 1
        mask = np.ones_like(y, dtype=bool)
        mask[-1, 1] = False
        mask[:, 2] = False
        y[~mask] = np.nan
        pred = x @ robust_head(x, y, mask)
        self.assertTrue(np.isfinite(pred).all())
        self.assertTrue((pred[:, 1:] == 0).all())
        self.assertGreater(pred[0, 0], 0)
        self.assertLess(pred[0, 0], (x @ masked_ridge(x, y, mask))[0, 0])

    def test_calibration_refuses_invalid_errors(self):
        for bad in (np.zeros((0, 32)), np.zeros((1, 31)), np.zeros(32),
                    np.full((1, 32), np.nan), np.full((1, 32), -1.)):
            with self.assertRaises(ValueError):
                calibration_margin(bad)

    def test_gate_checks_whole_packet_and_strict_margin(self):
        x = np.zeros((2, 160), dtype=int)
        x[1, 120] = 4096
        y = np.zeros((2, 32))
        y[1, 0] = 1.
        g = Group(x, y, 940, 2, 0, (0, 3), ((0,-1,-1), (3,-1,-1)))
        w = np.zeros((160, 32))
        w[120, 0] = 1
        q = quantize([(w, np.zeros(32))])
        def check(error, hi):
            stop = (x/4096, y+error, np.ones_like(y, dtype=bool))
            return gated([g], q, (x[0], hi), stop)
        self.assertEqual(check(0, x[0])['switched'], 0)
        self.assertEqual(check(0, x[1])['wins'], 1)
        # Integer score difference: trunc(4096 / 2 * .25 * .4) = 204.
        self.assertEqual(check(102/4096, x[1])['margin'], 204)
        self.assertEqual(check(102/4096, x[1])['switched'], 0)
        y[:, 28] = np.nan
        stats = evaluate([g], lambda a: np.zeros((len(a), 32)))
        self.assertIsNone(stats['unchanged_mae'])
        self.assertIsNone(stats['event_mae'])

    def test_move_effects_are_relative_to_hold_and_horizon_masked(self):
        x=np.zeros((6,160),dtype=int)
        x[1:,159]=4096
        x[1:,137]=512
        x[3,120]=1  # simultaneous food change
        x[4,121]=1  # simultaneous funding change
        x[5,125]=1  # simultaneous weight change
        y=np.zeros((6,32))
        y[1,12]=-1
        y[1,28]=np.nan
        y[3:,12]=-1
        pred=np.full((6,32),.75)
        pred[1,12]=.25
        pred[2,12]=1.25
        g=Group(x,y,940,2,0,(0,4,4,4,4,4))
        stats=evaluate([g],lambda a:pred)
        self.assertEqual(stats['move30_event_mae'],.5)
        self.assertEqual(stats['move30_direction'],1.)
        self.assertEqual(stats['move30_false_positive'],1.)
        self.assertEqual(stats['move30_unchanged_mae'],.5)
        self.assertIsNone(stats['move90_event_mae'])
        self.assertIsNone(stats['move90_direction'])
        self.assertEqual(stats['move90_false_positive'],0.)
        pred[1,12]=.5
        self.assertEqual(evaluate([g],lambda a:pred)['move30_direction'],0.)
        y[0,12]=np.nan
        self.assertIsNone(evaluate([g],lambda a:pred)['move30_direction'])

    def test_world_means_preserve_missing_rank(self):
        self.assertEqual(summarize([dict(rank=None, loss=1), dict(rank=None, loss=3)]),
                         dict(rank=None, loss=2))