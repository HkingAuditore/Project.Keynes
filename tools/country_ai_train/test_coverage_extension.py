import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy as np

from collect import atomic
from coverage_extension import audit, choose, freeze, plan, recheck_windows, freeze_events
from survey import packets
from test_completion import timeline
from test_survey import packet


class CoverageExtensionTests(unittest.TestCase):
    def setUp(self):
        self.bounds = np.array([row[4:] for row in packet(2, 5)['actions']], dtype=np.int16)
        self.bounds.sort(axis=0)
        self.bounds[0, 0] = 0

    def test_marginal_gain_uses_existing_bounds_and_excludes_future_packets(self):
        items = [packet(2, 0), packet(3, 6), packet(4, 9), packet(7, 999)]
        result = choose(items, 94, self.bounds, 3)
        self.assertEqual(result, choose(items[::-1], 94, self.bounds, 3))
        self.assertEqual(result['selected'], [dict(seed=940, day=4, arms=2)])
        self.assertEqual(result['before']['total'], 2)
        self.assertEqual(result['before']['supported'], 1)
        self.assertEqual(result['projected']['supported'], 2)
        self.assertEqual(result['planned_processes'], 3)
        self.assertEqual(choose([packet(2, 5), packet(3, -32768)], 94, self.bounds, 3)
                         ['selected'][0]['day'], 3)

    def test_no_fallback_to_incomplete_or_heldout_windows(self):
        for items in ([], [packet(2, 5)], [packet(7, 6)], [packet(3, 6, 945)],
                      [packet(3, 6, 947)], [packet(3, 6)] * 2):
            with self.assertRaises(ValueError):
                choose(items, 94, self.bounds, 3)
        with self.assertRaises(ValueError):
            choose([packet(2, 10)], 94, self.bounds, 2)

    def test_post_freeze_observation_tampering(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            log = root/'940'/'survey.log'
            log.parent.mkdir()
            rows = timeline()
            p = packets(940, 92, rows)[0]
            jobs = {(940, 2): p}
            window = [r for r in rows if r['day'] in (2, 32, 92)]
            scan = root/'survey.json'
            with self.assertRaisesRegex(ValueError, 'missing frozen'):
                recheck_windows(scan, root, jobs)
            atomic(log.parent/'group.json', dict(p, arms=[window]*3))
            for value in (1, 2):
                rows[-1]['completed'] = value
                log.write_text(''.join('AI_SURVEY='+json.dumps(r)+'\n' for r in rows))
                if value == 1:
                    recheck_windows(scan, root, jobs)
                else:
                    with self.assertRaisesRegex(ValueError, 'continuous RULES'):
                        recheck_windows(scan, root, jobs)

    @patch('coverage_extension.check_lineage')
    def test_raw_log_and_build_must_match(self, _):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            log = root / '940' / 'survey.log'
            log.parent.mkdir()
            rows = timeline()
            data = dict(seeds=[940], days=92, build='rev', packets=packets(940, 92, rows))
            scan = root / 'survey.json'
            atomic(scan, data)
            log.write_text('SCRIPT ERROR: failed\n1 checks, 0 failures')
            with self.assertRaisesRegex(ValueError, 'invalid survey log'):
                plan(scan, root, root, 3)
            log.write_text(''.join('AI_SURVEY='+json.dumps(r)+'\n' for r in rows)+'1 checks, 0 failures')
            atomic(scan, dict(data, packets=data['packets'][:-1]))
            with self.assertRaisesRegex(ValueError, 'packet differs'):
                plan(scan, root, root, 3)
            atomic(scan, data)
            atomic(log.parent/'group.json', dict(build='other:hash'))
            with patch('coverage_extension.dataset', return_value={'train': []}):
                with self.assertRaisesRegex(ValueError, 'build differs'):
                    plan(scan, root, root, 3)

    @patch('coverage_extension.audit')
    @patch('coverage_extension.schedule', return_value={'process_budget': 28})
    def test_nested_event_freeze_requires_exact_schedule(self, schedule, audit):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root/'events.json'
            atomic(path, dict(process_budget=28, selected=[]))
            with self.assertRaisesRegex(ValueError, 'research plan changed'):
                freeze_events(root, root, root, root, root, root, path, root, root/'out')
            audit.assert_called_once()
            schedule.assert_called_once_with(root, root, 28)

    @patch('coverage_extension.plan', return_value={'process_budget': 9})
    def test_freeze_and_audit_refuse_plan_drift(self, _):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root / 'plan.json'
            atomic(path, dict(process_budget=9, selected=[]))
            for fn in (freeze, audit):
                with self.assertRaisesRegex(ValueError, 'changed'):
                    fn(root, root, root, path, root, root/'absent')