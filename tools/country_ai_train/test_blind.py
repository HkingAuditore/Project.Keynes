import unittest
from types import SimpleNamespace
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from collect import atomic, digest
from content_identity import source_bound
from blind import check_design, check_pairs, compare_history, paired_interval, annual_summary, check_protocol


class BlindTests(unittest.TestCase):
    def test_cannot_relabel_legacy_results_as_source_bound(self):
        digest = 'f'*64
        self.assertFalse(source_bound('legacy', {}))
        spec = 'rev:src1:'+digest
        self.assertTrue(source_bound(spec, dict(source_sha256=digest)))
        for build, report in ((spec, {}), (spec, dict(source_sha256='a'*64)),
                              ('legacy', dict(source_sha256=digest))):
            with self.assertRaises(ValueError):
                source_bound(build, report)

    def test_independent_seeds_and_horizons(self):
        check_design([1011, 1019], 184, 365, {947})
        for seeds in ([], [1011,1011], [940], [945], [947], [1019,1011], [1011.0]):
            with self.assertRaises(ValueError):
                check_design(seeds, 184, 365, {947})
        for day, days in [(184,364), (365,365), (303,365)]:
            with self.assertRaises(ValueError):
                check_design([1011], day, days, set())

    def test_no_interval_from_small_or_nonfinite_samples(self):
        self.assertIsNone(paired_interval([1.]*29)['ci95'])
        self.assertEqual(paired_interval([.25]*30)['ci95'], [.25,.25])
        for values in ([], [0, float('nan')], [[1.], [0.]]):
            with self.assertRaises(ValueError):
                paired_interval(values)

    def test_prior_divergence_cannot_count_as_zero_or_drop_a_world(self):
        def trial(seed, decision):
            run = dict(decision=decision, evaluated=5, supported=4, switched=1, within_timing_budget=False)
            return dict(seed=seed, **{k:run for k in ('shadow','linear','tiny','small')})
        result = annual_summary([trial(1011, dict(reason='prior_change')),
                                 trial(1019, dict(reason='hybrid', gain_vs_rules=.3, verified_outputs=256))])
        self.assertIsNone(result['tiny']['paired_window_gain'])
        self.assertEqual(result['tiny']['timing_failures'], [1011,1019])
        self.assertEqual(result['tiny']['matched_windows'], 1)

    def test_registration_is_immutable(self):
        with TemporaryDirectory() as folder:
            root = Path(folder)
            path = root/'protocol.json'
            spec = dict(seeds=[1011], day=184, days=365, report_sha256='original')
            atomic(path, spec)
            frozen = digest(path)
            with patch('blind.design', return_value=dict(spec, report_sha256='other')):
                with self.assertRaisesRegex(ValueError, 'model or build changed'):
                    check_protocol(root, root, root, frozen)
            atomic(path, dict(spec, day=34))
            with self.assertRaisesRegex(ValueError, 'registration hash changed'):
                check_protocol(root, root, root, frozen)

    def test_registered_analysis_cannot_change_after_capture(self):
        with TemporaryDirectory() as folder:
            root = Path(folder)
            path = root/'protocol.json'
            base = dict(seeds=[1011], day=184, days=365)
            spec = dict(base, evaluation_sha256={'annual.py':'initial'})
            atomic(path, spec)
            with patch('blind.design', return_value=base.copy()), patch('blind.evaluation_sources', return_value={'annual.py':'changed'}):
                with self.assertRaisesRegex(ValueError, 'changed'):
                    check_protocol(root, root, root, digest(path))

    def test_exact_probe_set(self):
        g = SimpleNamespace(seed=1011, day=184)
        check_pairs([1011], 184, [g])
        for groups in ([], [g,g], [SimpleNamespace(seed=1011, day=183)]):
            with self.assertRaises(ValueError):
                check_pairs([1011], 184, groups)

    def test_no_drift_before_first_change(self):
        rows = [dict(day='2', slot='3'), dict(day='3', slot='2')]
        changed = [rows[0], dict(rows[1], commands_emitted='2')]
        compare_history(rows, changed, 3)
        for bad, day in ((changed,None), (changed,4), (rows[:1],2), (rows[::-1],2)):
            with self.assertRaises(ValueError):
                compare_history(rows, bad, day)