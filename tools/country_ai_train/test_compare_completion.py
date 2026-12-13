import unittest
from types import SimpleNamespace
import numpy as np
from compare_completion import check_extension, completion_errors, coverage
from feature_spec import Q


class ComparisonTests(unittest.TestCase):
    def test_strict_training_extension(self):
        old = {'x': 'first'}
        new = dict(old, y='second')
        manifest = dict(original=old, added={'y': 'second'})
        parts = dict(validation=[SimpleNamespace(seed=945, day=34)], test=[])
        check_extension(old, new, manifest, parts, parts)
        for bad in (old, dict(new, x='changed'), dict(new, z='extra')):
            with self.assertRaises(ValueError):
                check_extension(old, bad, manifest, parts, parts)
        for split in parts:
            changed = dict(parts)
            changed[split] = [SimpleNamespace(seed=947, day=184)]
            with self.assertRaises(ValueError):
                check_extension(old, new, manifest, parts, changed)
        with self.assertRaises(ValueError):
            check_extension(old, new, dict(manifest, added=new), parts, parts)

    def test_whole_packet_coverage(self):
        groups = [SimpleNamespace(seed=945, day=d, x=np.array([[0, 1], [v, 0]]))
                  for d, v in enumerate([1, 2, -1])]
        result = coverage(groups, np.array([[0, 0], [1, 1]]))
        self.assertEqual(result, dict(total_groups=3, supported_groups=1, supported_windows=[[945, 0]]))

    def test_reference_and_missing_values(self):
        group = SimpleNamespace(x=None, baseline=1, y=np.array([[0.], [1.], [1.], [np.nan]]))
        def predict(x):
            return np.array([[.25], [.75], [.25], [2.]])
        result = completion_errors([group], predict, 0, True)
        self.assertEqual(result['event'], dict(n=1, mae=.5))
        self.assertEqual(result['unchanged'], dict(n=1, mae=.5))
        self.assertEqual(result['correct_direction_events'], 1)
        self.assertEqual(result['false_positives'], 1)
        self.assertEqual(result['max_error_q12'], Q // 2)
        hold = completion_errors([group], predict, 0, False)
        self.assertEqual(hold['event'], dict(n=2, mae=.75))
        self.assertIsNone(hold['unchanged']['mae'])
        group.y[1] = np.nan
        self.assertIsNone(completion_errors([group], predict, 0, True)['max_error_q12'])