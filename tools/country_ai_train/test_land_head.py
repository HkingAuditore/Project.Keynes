import unittest
import numpy as np
from food_context import FoodContext, infer, pack, decode
from land_head import BASIS, OUTPUTS, check, install, observations, fit
from train import AccumulatorRelative, DIMS, Group, Q


def packet(seed):
    x = np.zeros((3, 160), dtype=np.int64)
    x[:, [103,112,114,115]] = Q
    x[1:, 138] = Q
    x[1:, 140] = [1000, 3000]
    x[1:, 141] = [100, 200]
    y = np.zeros((3, 32))
    y[1:, 15] = 1
    return Group(x, y, seed, 17, 1, (0,1,5), ((0,-1,-1),(1,-1,9),(5,-1,10)))


def blank(dims):
    shifts = [3] + [5]*(len(dims)-3) + [11]
    return FoodContext(AccumulatorRelative((np.zeros((n, m), dtype=np.int8),
        np.zeros(n, dtype=np.int32), s) for m,n,s in zip(dims[:-1],dims[1:],shifts,strict=True)))


class LandHeadTests(unittest.TestCase):
    def test_land_metrics_balance_worlds_and_separate_rejected_picks(self):
        from land_train import summarize_land

        def diagnostic(n, ties):
            return dict(pairs=n, correct=n-ties, incorrect=0, ties={'prediction':ties},
                        exact_correct=n-ties, exact_incorrect=0, exact_tied=ties)
        a = dict(seed=940, day=17, resolution=diagnostic(2,0), order=dict(pairs=2, accuracy=1., regret_q12=0.),
                 fallback='unsupported', outside=[0,138], baseline=1, chosen=1, actual_gain=0., distinct_scores=2)
        b = dict(a, seed=39000, resolution=diagnostic(1,1), order=dict(pairs=1, accuracy=.5, regret_q12=8.),
                 fallback='hybrid', outside=[], chosen=2, actual_gain=-4., distinct_scores=1)
        rows = [a, dict(a, day=22), b]
        keys = {(940,17),(940,22),(39000,17)}
        empty = diagnostic(0,0)
        result = summarize_land(rows, keys)
        self.assertEqual(result['target_accuracy'], .75)
        self.assertEqual(result['target_regret_q12'], 4.)
        self.assertEqual(result['gated_gain_q12'], -2.)
        self.assertEqual(result['outside_windows_by_feature'], {'population':2, 'has_target':2})
        self.assertEqual(result['gated_changes'], 1)
        self.assertEqual(result['all_scores_tied'], 1)
        self.assertEqual(result['exact_diagnostic_accuracy'], .75)
        self.assertEqual(result['tied_pairs_by_stage'], {'prediction':1})
        tied = dict(a, resolution=empty, order=dict(pairs=0, accuracy=None, regret_q12=0.))
        self.assertIsNone(summarize_land([tied], {(940,17)})['target_accuracy'])
        for invalid in ([dict(a,resolution=empty), *rows[1:]], rows[:-1], rows+[b], [a, rows[1], dict(b, fallback='margin')],
                        [dict(a,outside=[]), *rows[1:]], [dict(a,outside=[0,0]), *rows[1:]],
                        [dict(a,outside=[160]), *rows[1:]], [a, rows[1], dict(b, seed=945)], [dict(a,actual_gain=1.), *rows[1:]]):
            with self.assertRaises(ValueError):
                summarize_land(invalid, keys)

    def test_gated_exact_rounding_both_sizes(self):
        weights = np.array([[127,-127],[-127,-127],[0,127],[1,0]])
        for dims in DIMS.values():
            model = blank(dims)
            x = np.zeros((7,160),dtype=np.int64)
            x[1:,138] = Q
            x[5:,139] = Q
            for basis in BASIS:
                col, scale, direction = basis
                x[:,col] = [0,-32768,2,2500,32767,0,32767]
                net = install(model,basis,weights)
                restored, _, _ = decode(pack(net,np.zeros((2,160),dtype=int),430))
                self.assertEqual(check(model,restored,x),4)
                attr = np.clip((x[1:5,col]*scale+4)//8,0,32767)
                attr = attr if direction == 1 else 32767-attr
                acc = 32767*weights[:,0] + attr[:,None]*weights[:,1]
                expected = np.sign(acc)*((abs(acc)+1024)//2048)
                np.testing.assert_array_equal(infer(restored,x)[1:5, list(OUTPUTS)],expected)
                self.assertFalse(infer(model,x).any())
                x[:,col] = 0

    def test_reject_unsafe_parent_or_out_of_range(self):
        parent = blank(DIMS['tiny'])
        weights = np.zeros((4,2),dtype=int)
        for basis,w in [((139,24,1),weights),(BASIS[0],weights+128),
                        (BASIS[0],weights.astype(float)),(BASIS[0],weights[:2])]:
            with self.assertRaises(ValueError):
                install(parent,basis,w)
        parent.layers[0][0][:,0] = 1
        with self.assertRaises(ValueError):
            install(parent,BASIS[0],weights)
        parent = blank(DIMS['tiny'])
        parent.layers[-1][0][14,0] = 1
        with self.assertRaises(ValueError):
            install(parent,BASIS[0],weights)

    def test_reject_repeated_or_incomplete_worlds(self):
        a = packet(940)
        for rows in ([], [a], [a,a], [a,a._replace(day=18)], [a,packet(947)]):
            with self.assertRaises(ValueError):
                fit(rows)
        for i,j in ((1,14),(0,30)):
            b = packet(39000)
            b.y[i,j] = np.nan
            with self.assertRaises(ValueError):
                observations([b])
        a.x[2,139] = Q
        with self.assertRaises(ValueError):
            observations([a])

    def test_model_is_independent_of_target_id_and_order(self):
        a,b = packet(940),packet(39000)
        basis,w = fit([a,b])
        changed = a._replace(targets=((0,-1,-1),(1,-1,20),(5,-1,11)))
        alt,v = fit([b,changed])
        self.assertEqual(basis,alt)
        np.testing.assert_array_equal(w,v)
        self.assertFalse(w[[0,2,3]].any())
        self.assertTrue(w[1].any())

    def test_mixed_revisions_and_repeated_packets_rejected(self):
        from pathlib import Path
        from unittest.mock import patch
        from land_train import combine
        a, b = packet(940), packet(39000)
        roots = [(Path('a'), 'one'), (Path('b'), 'two')]
        for second, tag in [(b,'different'), (a,'same')]:
            with patch('land_train.load',side_effect=[([a],{'revision':'same'}),
                                                     ([second],{'revision':tag})]), \
                    patch('land_train.profiles',return_value={(a.seed,a.day):{}}):
                with self.assertRaises(ValueError):
                    combine(roots,{})

    def test_spread_is_checked_per_packet_after_clipping(self):
        from land_head import distinguishable
        self.assertFalse(distinguishable(np.array([1,1,2,3]), [2,2]))
        self.assertTrue(distinguishable(np.array([1,2,2,3]), [2,2]))
        a,b = packet(940),packet(39000)
        b.x[1:,140:143] = 32767
        with self.assertRaisesRegex(ValueError, 'no attribute'):
            fit([a,b], pairwise=True, require_spread=True)
        b = packet(39000)
        a.y[2,14] = b.y[2,14] = 1
        basis, w = fit([a,b], pairwise=True, require_spread=True)
        self.assertNotEqual(basis[0],142)
        self.assertNotEqual(w[0,1],0)

    def test_joint_projection_matches_native_rounding_and_masks(self):
        from land_head import JOINT_BASIS, projection
        weights = np.array([[0,127],[127,-91],[15,64],[-114,1]])
        for dims in DIMS.values():
            q = blank(dims)
            x = np.zeros((7,160),dtype=np.int16)
            x[1:,138] = x[-1,139] = Q
            x[1:,140:143] = [[-32768,32767,-32768], [32767,-32768,32767],
                              [2859,409,7123],[3100,409,7234],[3120,819,4321],[4080,819,7599]]
            for basis in JOINT_BASIS:
                model,_,_ = decode(pack(install(q,basis,weights),np.zeros((2,160),dtype=int),430))
                y = infer(model,x)
                self.assertFalse(y[[0,6]].any())
                attr = projection(x[1:6],basis)
                acc = 32767*weights[:,0] + attr[:,None]*weights[:,1]
                np.testing.assert_array_equal(y[1:6,list(OUTPUTS)], np.sign(acc)*((abs(acc)+1024)//2048))
                self.assertNotEqual(attr[2],attr[3])
        for bad in ((8,8,8,1), (8,8,8,0), (1,1,1,1,1)):
            with self.assertRaises(ValueError):
                install(q,bad,weights)

    def test_where_land_pairs_lose_resolution(self):
        from land_resolution import diagnose
        g = packet(940)
        g.y[2,14] = 1
        from land_rank import rank
        weights = [25,20,15,15,15,10]
        y = np.zeros((3,32),dtype=int)
        order = rank(g, [0,0,0])
        for value, reason in [(0,'prediction'),(1,'group_division'),(2,'final_division')]:
            y[2,14] = value
            report = diagnose(g.x, y, weights, order)
            self.assertEqual(report['ties'], {reason:1})
            self.assertEqual(report['exact_correct'], int(value>0))
        y[2,14:16] = [2,-2]
        self.assertEqual(diagnose(g.x, y, weights, order)['ties'], {'cancellation':1})
        y[2,14:16] = [-100,0]
        with self.assertRaises(ValueError):
            diagnose(g.x, y, weights, order)
        result = diagnose(g.x, y, weights, rank(g,[0,0,-2]))
        self.assertEqual((result['incorrect'],result['exact_incorrect']), (1,1))
        y[2,14] = 0
        g.x[2] = g.x[1]
        self.assertEqual(diagnose(g.x, y, weights, order)['ties'], {'features':1})
        with self.assertRaises(ValueError):
            diagnose(g.x, y, weights, dict(order,pairs=0))

    def test_cached_folds_match_independent_refits(self):
        from land_head import fit_folds
        from unittest.mock import patch
        rows = [packet(940), packet(39000), packet(39002), packet(940)._replace(day=22)]
        rows[1].x[1:,140] = 3000  # rejected basis is allowed again when this seed is absent
        for i, row in enumerate(rows):
            row.y[1 + i%2, 14] = 1
        opts = dict(pairwise=True, require_spread=True)
        with patch('land_head.BASIS', ((140,8,1), (141,24,-1))):
            full, folds = fit_folds(rows, **opts)
            self.assertEqual(set(folds), {940,39000,39002})
            for seed, (basis,w) in [(None,full), *folds.items()]:
                ref,expected = fit([g for g in rows if g.seed != seed], **opts)
                self.assertEqual(basis,ref)
                np.testing.assert_array_equal(w,expected)
            self.assertFalse(fit_folds(rows[:2], **opts)[1])
            rows[1].y[1:,14] = -1
            rows[1].x[1:,140] = [10, 4000]
            altered = fit_folds(rows, **opts)[1][39000]
            self.assertEqual(altered[0],folds[39000][0])
            np.testing.assert_array_equal(altered[1],folds[39000][1])

    def test_no_manifest_for_corrupt_or_existing_export(self):
        from pathlib import Path
        from tempfile import TemporaryDirectory
        from land_train import publish
        from collect import digest
        with TemporaryDirectory() as tmp:
            stage = Path(tmp)
            out = stage/'new'
            model = stage/'tiny.pkml'
            model.write_bytes(b'fixture')
            (stage/'tiny.vectors').write_bytes(b'changed')
            report = {'models':{'tiny':dict(sha=digest(model),vectors=digest(model))}}
            with self.assertRaises(ValueError):
                publish(stage,out,report)
            self.assertFalse((out/'report.json').exists())
            with self.assertRaises(FileExistsError):
                publish(stage,out,report)
