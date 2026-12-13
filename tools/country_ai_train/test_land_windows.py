import tempfile
import json
import unittest
from pathlib import Path
from collect import atomic, planned_jobs
from land_windows import describe, report
from continuity import check_packet, verify_replay
from unittest.mock import patch
from survey import packets
from test_completion import timeline


class LandWindowsTests(unittest.TestCase):
    def test_restore_checks_every_candidate_and_endpoint(self):
        records = timeline()
        rows = [dict(r, trace=r['trace'].replace('survey3','branch3') if r['day']==2 else '')
                for r in records if r['day'] in (2,32,92)]
        self.assertEqual(check_packet(940,2,records,rows)['features'],480)
        for seed, samples in [(945,rows),(940,rows[:-1]),
                              (940,[dict(rows[0],trace=rows[0]['trace'].replace(' 41 ',' 42 ')),*rows[1:]]),
                              (940,[*rows[:2],dict(rows[2],population=41)])]:
            with self.assertRaises(ValueError):
                check_packet(seed,2,records,samples)

    def test_packet_failure_does_not_hide_hash_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root/'continuous').mkdir()
            (root/'continuous/run.log').write_text('')
            with patch('continuity.sample_log', return_value=[]), patch('continuity.compare') as compare:
                with self.assertRaises(ValueError):
                    verify_replay(root, 2, 940, True)
                compare.assert_called_once_with(root, 2)
                self.assertFalse(json.loads((root/'packet.json').read_text())['ok'])
                compare.side_effect = ValueError('domain failed')
                with self.assertRaisesRegex(ValueError, 'domain failed'):
                    verify_replay(root, 2, 940, True)

    def test_targets_include_rules_and_count_cells_once(self):
        records = timeline()
        for row in records[3:]:
            x = [0]*160
            x[103] = x[112] = x[115] = 4096
            actions = [[0,-1,-1,0,*x]]
            x[138] = 4096
            actions.append([1,-1,5,0,*x])
            x[139] = 4096
            actions.append([5,-1,7,0,*x])
            row['trace'] = '1 1 1 0 survey3;' + ';'.join(' '.join(map(str, a)) for a in actions)
        expected = packets(940, 92, records)
        with tempfile.TemporaryDirectory() as tmp:
            survey = Path(tmp)/'survey.json'
            log = Path(tmp)/'940'/'survey.log'
            log.parent.mkdir()
            log.write_text(''.join('AI_SURVEY='+json.dumps(r)+'\n' for r in records)+'2 checks, 0 failures')
            atomic(survey, dict(build='rev', seeds=[940], days=92, packets=expected))
            plan = Path(tmp)/'plan.json'
            self.assertFalse(report(survey, 3)['selected'])
            self.assertEqual(len(report(survey, 100)['selected']), 1)
            data = report(survey, 4)
            self.assertEqual(data['selected'], [dict(seed=940, day=2, arms=3, expand=1, reinforce=1)])
            atomic(plan, data)
            self.assertEqual(planned_jobs(plan, survey, 'rev'), {(940,2):expected[0]})
            with self.assertRaises(ValueError):
                report(survey, 2)
            log.write_text('SCRIPT ERROR: bad, 0 failures')
            with self.assertRaises(ValueError):
                report(survey, 4)
        for seed, items in ((945, expected), (947, expected), (940, expected[:-1])):
            with self.assertRaises(ValueError):
                describe(seed, 92, records, items)
        records[3]['trace'] = records[3]['trace'].replace('5 -1 7 ', '5 -1 5 ')
        with self.assertRaisesRegex(ValueError, 'territory'):
            describe(940, 92, records, packets(940, 92, records))