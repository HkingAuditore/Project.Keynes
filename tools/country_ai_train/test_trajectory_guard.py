import unittest
from trajectory_guard import compare_timeline


class TimelineTests(unittest.TestCase):
    def test_unsampled_slot_must_match_between_origins(self):
        ref = [dict(day=d,slot=s,cash=10,trace='survey') for d,s in ((788,2),(789,1),(792,3))]
        actual = [dict(day=str(r['day']),slot=str(r['slot']),cash='10') for r in ref]
        self.assertEqual(compare_timeline(39000,ref,actual),3)
        for bad in ([],actual[:2],actual[::-1],actual+actual[:1]):
            with self.assertRaises(ValueError):
                compare_timeline(39000,ref,bad)
        for changed in (dict(actual[1],cash='11'),dict(actual[1],extra='1'),dict(day='789',slot='1')):
            with self.assertRaisesRegex(ValueError,'39000.*789.*1'):
                compare_timeline(39000,ref,[actual[0],changed,actual[2]])

    def test_require_matching_control_driver(self):
        from trajectory_guard import check_driver
        expected = 'native:branch:soak:continuity:map:src1:src'
        probe = '1'*64
        for good in (expected,expected+':rv1:'+probe):
            check_driver(good,expected,probe)
        for bad in ('native:old:soak:continuity:map:src1:src',expected+':',
                    expected+':rv1:',expected+':rv1:'+'0'*64,expected+':rv1:'+probe+':x'):
            with self.assertRaises(ValueError):
                check_driver(bad,expected,probe)

    def test_reject_changed_survey_and_log(self):
        from pathlib import Path
        from tempfile import TemporaryDirectory
        from collect import digest
        from trajectory_guard import verify
        with TemporaryDirectory() as t:
            scan = Path(t)/'survey.json'
            log = Path(t)/'39000/survey.log'
            log.parent.mkdir()
            scan.write_bytes(b'{}')
            log.write_bytes(b'AI_SURVEY={"day":789,"slot":1,"trace":"survey"}')
            proof = dict(logs={'39000':digest(log)},survey_sha256=digest(scan))
            rows = [dict(day='789',slot='1')]
            self.assertEqual(verify(scan,proof,39000,rows),1)
            for path in (scan,log):
                original = path.read_bytes()
                path.write_bytes(original+b' ')
                with self.assertRaises(ValueError):
                    verify(scan,proof,39000,rows)
                path.write_bytes(original)
