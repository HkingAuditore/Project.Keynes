import unittest
from batch_vectors import read_browser, expected_rows


class BatchTests(unittest.TestCase):
    def test_only_complete_successful_ordered_results(self):
        rows = ['PKML_OK vectors=8 bytes=5928 hash=111','PKML_OK vectors=8 bytes=14528 hash=222']
        def html(lines):
            return ('<pre id="result">'+'|'.join(lines)+'</pre>').encode()
        ok = html(rows+['EXIT=0'])
        self.assertEqual(read_browser(ok,rows),rows)
        for bad in (ok+ok, html(rows),html([]),html(rows+['EXIT=7']),html(rows[::-1]+['EXIT=0']),
                    html(rows[:1]+['EXIT=0']),html(rows+rows+['EXIT=0']),html(['unexpected',*rows,'EXIT=0'])):
            with self.assertRaises(ValueError):
                read_browser(bad,rows)

    def test_bad_fold_identity_and_changed_export_refused(self):
        from pathlib import Path
        from tempfile import TemporaryDirectory
        from collect import atomic,digest
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            manifest = root/'report.json'
            for held in (['../1',2,3,4],[2,2,3,4],[1,2,4,3],[],[1,2,3]):
                atomic(manifest,dict(training_only=True,release_authorized=False,held_out_scope='whole_network',
                                     folds=[dict(held=i) for i in held]))
                with self.assertRaises(ValueError):
                    expected_rows(root,digest(manifest))
            with self.assertRaises(ValueError):
                expected_rows(root,'bad')
