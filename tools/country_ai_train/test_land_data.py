from pathlib import Path
import tempfile
import unittest
from collect import atomic
from completion_data import land_effects
from land_data import freeze, original_windows


class LandDataTests(unittest.TestCase):
    def test_delta_relative_to_rules(self):
        start = dict(territory=1, colonize_started=3, colonize_failures=1)
        launched = dict(start, colonize_started=4)
        settled = dict(launched, territory=2)
        failed = dict(launched, colonize_failures=2)
        group = dict(baseline=1, actions=[[0,-1,-1], [1,-1,22], [5,-1,24]],
                     arms=[[start]*3, [start,launched,settled], [start,launched,failed]])
        self.assertEqual(land_effects(group), dict(targets=[-1,22,24],
                         territory_vs_rules=[[0,-1],[0,0],[0,-1]],
                         colonize_started_vs_rules=[[-1,-1],[0,0],[0,0]],
                         colonize_failures_vs_rules=[[0,0],[0,0],[0,1]]))

    def test_no_overwrite_or_manifest_overlap(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            with self.assertRaisesRegex(ValueError, 'fresh'):
                freeze(path,path,path,path,path,path)
            for added in ({}, {'a':'x'}, {'b':'y'}):
                atomic(path/'extension.json', dict(original={'a':'x'}, added=added))
                with self.assertRaisesRegex(ValueError, 'inconsistent'):
                    original_windows(path)