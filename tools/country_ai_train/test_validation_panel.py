import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from collect import atomic, digest
import numpy as np
from train import Group, quantize
from validation_panel import check_seeds, sensitivity, check_windows, verify, freeze


def sample(seed, amount, day=184):
    x = np.zeros((2,160), dtype=np.int64)
    y = np.zeros((2,32))
    y[:, 10] = np.nan
    y[1, 4] = amount
    return Group(x,y,seed,day,0,(0,2))


class PanelTests(unittest.TestCase):
    def test_seeds_are_new_and_validation_only(self):
        check_seeds([1122,1123],184,{1105})
        for seeds in ([],[1102],[1100],[1105],[1122,1122],[1123,1122],[1122.0]):
            with self.assertRaises(ValueError):
                check_seeds(seeds,184,{1105})
        with self.assertRaises(ValueError):
            check_seeds([1122],180,set())

    def test_pre_registration_and_live_capture_required(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            spec = dict(original={'1100-34':'a'},build='b',seeds=[1122],day=184)
            path = root/'protocol.json'
            atomic(path,spec)
            expected = digest(path)
            with patch('validation_panel.design', return_value=spec):
                folder = root/'branches/1122-184'
                folder.mkdir(parents=True)
                with self.assertRaisesRegex(ValueError, 'non-live'):
                    verify(root,root,root,expected)
                (folder/'.ai-experiment').touch()
                atomic(folder/'group.json',dict(seed=1122,day=184,build='other'))
                parts = dict(train=[],test=[],validation=[sample(1122,0)])
                with patch('validation_panel.paired_groups', return_value=parts):
                    with self.assertRaisesRegex(ValueError, 'revision'):
                        verify(root,root,root,expected)
                atomic(path, dict(spec, day=34))
                with self.assertRaisesRegex(ValueError, 'registration changed'):
                    verify(root,root,root,expected)
            (root/'combined').mkdir()
            with self.assertRaisesRegex(ValueError, 'already frozen'):
                freeze(root,root,root,expected)

    def test_registered_collection_rejects_drift_before_launch(self):
        from collect import registered_tasks
        with TemporaryDirectory() as tmp:
            path = Path(tmp)/'protocol.json'
            atomic(path,dict(build='rev',seeds=[1122,1123],day=184,release_authorized=False))
            expected = digest(path)
            self.assertEqual(registered_tasks(path,expected,'rev'),{(1122,184):None,(1123,184):None})
            with self.assertRaisesRegex(ValueError,'revision'):
                registered_tasks(path,expected,'changed')
            atomic(path,dict(build='rev',seeds=[1102],day=184,release_authorized=False))
            with self.assertRaisesRegex(ValueError,'registration'):
                registered_tasks(path,expected,'rev')
            with self.assertRaisesRegex(ValueError,'validation'):
                registered_tasks(path,digest(path),'rev')

    def test_registered_collection_requires_diagnostic_only_and_typed_windows(self):
        from collect import registered_tasks
        with TemporaryDirectory() as tmp:
            path = Path(tmp)/'protocol.json'
            for override in (dict(release_authorized=True),dict(release_authorized=0),
                             dict(seeds=[[1122]]),dict(day=True),dict(seeds=None)):
                spec = dict(build='rev',seeds=[1122],day=184,release_authorized=False)
                atomic(path,{**spec,**override})
                with self.assertRaises(ValueError):
                    registered_tasks(path,digest(path),'rev')

    def test_exact_window_set(self):
        a, b = sample(1122,0), sample(1123,0)
        check_windows([a,b], [1122,1123],184)
        for bad in ([a],[b,b],[a,b,a],[a,b._replace(day=183)]):
            with self.assertRaises(ValueError):
                check_windows(bad,[1122,1123],184)

    def test_leave_one_world_out_removes_all_its_arms_and_dates(self):
        q = quantize([(np.zeros((160,32)),np.zeros(32))])
        small = [sample(1122,0),sample(1123,0)]
        panel = small+[sample(1124,1),sample(1124,1,34)]
        stats = sensitivity(panel,q)
        self.assertEqual(stats['all_q12'],8192)
        self.assertEqual(stats['omit_q12']['1124'],0)
        self.assertEqual(stats['omit_q12']['1123'],8192)
        self.assertEqual(stats['worlds'],3)
        self.assertEqual(stats['omitted_arms']['1124'], dict(arms=4, above_half_margin=2))
        self.assertEqual(stats['omitted_arms']['1123'], dict(arms=2, above_half_margin=0))
        unknown = sample(1124,0)
        unknown.y[0,:] = np.nan
        with self.assertRaisesRegex(ValueError,'missing all'):
            sensitivity(small+[unknown],q)
        for bad in ([],small[:1],small+[small[0]],small+[sample(1102,1)],small+[sample(1100,1)]):
            with self.assertRaises(ValueError):
                sensitivity(bad,q)