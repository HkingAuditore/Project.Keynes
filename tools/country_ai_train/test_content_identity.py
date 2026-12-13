import tempfile
import unittest
from pathlib import Path
from content_identity import check_content, fingerprint, require_source


class ContentIdentityTests(unittest.TestCase):
    def test_stale_catalog_cannot_hide_source_edits(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            with self.assertRaises(ValueError):
                fingerprint(root)
            (root/'scripts').mkdir()
            (root/'data/loading_catalog_v1').mkdir(parents=True)
            (root/'data/loading_catalog_v1/sources.json').write_text('{}')
            with self.assertRaises(ValueError):
                fingerprint(root)
            source = root/'scripts/sim.gd'
            source.write_text('a')
            initial = fingerprint(root)
            check_content(root, initial)
            source.write_text('b')
            with self.assertRaises(ValueError):
                check_content(root, initial)
            source.write_text('a')
            (root/'data/economy.tres').write_text('resource')
            with self.assertRaises(ValueError):
                check_content(root, initial)

    def test_no_legacy_or_partial_source_matches(self):
        h = 'a'*64
        require_source('build:src1:'+h, h)
        require_source('build:src1:'+h+':rv1:probe', h)
        for bad in ('legacy', 'build:src1:'+h+'a', 'build:src1:'+h+':src1:'+h,
                    'build:src1:'+'b'*64):
            with self.assertRaises(ValueError):
                require_source(bad, h)