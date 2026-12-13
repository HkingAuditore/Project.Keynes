import json
from pathlib import Path
import tempfile
import unittest
from collect import check_window, sample_log
from continuity import DOMAINS, TRADE, read, proof, check_proof, check_capture_set
from train import paired_groups


class ContinuityTests(unittest.TestCase):
    def test_early_planner_drift_is_not_hidden_by_matching_outcomes(self):
        rows=[dict(day=d,trade_plan_phase='ROUTE',whole_economy='42') for d in range(63,154)]
        evidence=proof(rows,rows,63)
        check_proof(evidence,63)
        bad=rows.copy()
        bad[0]=dict(bad[0],trade_plan_phase='SCAN')
        with self.assertRaisesRegex(ValueError,'day 63.*trade_plan_phase'):
            proof(rows,bad,63)
        with self.assertRaises(ValueError):
            proof(rows,rows[:-1],63)
        for invalid in (None,{},dict(evidence,start=64),dict(evidence,restored=evidence['restored'][1:]),
                        dict(evidence,restored=['a'*64]*91,continuous=['a'*64]*91)):
            with self.assertRaises(ValueError):
                check_proof(invalid,63)

    def test_legacy_and_partial_groups_are_not_training_data(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder=Path(tmp)/'940-17'
            folder.mkdir()
            raw=dict(seed=940,day=17,split='train',arms=[[],[]],actions=[[],[]],build='a')
            for schema,message in ((3,'incompatible'),(4,'incompatible'),(5,'missing replay')):
                (folder/'group.json').write_text(json.dumps(dict(raw,schema=schema)))
                with self.assertRaisesRegex(ValueError,message):
                    paired_groups(folder.parent)

    def test_unfinished_experiments_are_not_silently_excluded(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            folder = root/'947-184'
            folder.mkdir()
            (folder/'snapshot.json').touch()
            with self.assertRaisesRegex(ValueError, 'markers'):
                check_capture_set(root)
            (folder/'.ai-experiment').touch()
            with self.assertRaisesRegex(ValueError, 'incomplete'):
                paired_groups(root)
            (folder/'no_choice.json').write_text('{"actions":[[],[]]}')
            with self.assertRaisesRegex(ValueError, 'misclassified'):
                check_capture_set(root)
            (folder/'group.json').touch()
            with self.assertRaisesRegex(ValueError, 'ambiguous'):
                check_capture_set(root)

    def test_checkpoint_cannot_replace_observations(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'arm2.json'
            log = path.with_suffix('.log')
            rows = [dict(day=d, cash=1) for d in (34, 64, 124)]
            lines = ['AI_SAMPLE=' + json.dumps(row) for row in rows]
            lines.append('starter settlement soak: 1 checks, 0 failures')
            log.write_text('\n'.join(lines))
            path.write_text(json.dumps(rows))
            self.assertEqual(sample_log(log, path), rows)
            path.write_text(json.dumps([*rows[:2], dict(rows[2], cash=2)]))
            with self.assertRaises(ValueError):
                sample_log(log, path)
            for bad in (lines[1:], lines[:-1], lines + lines[:1], ['SCRIPT ERROR:'] + lines):
                log.write_text('\n'.join(bad))
                with self.assertRaises(ValueError):
                    sample_log(log)

    def test_reference_includes_both_horizons(self):
        a=[dict(day=d,trace='',expense=2) for d in (63,93,153)]
        b=[dict(r,trace='branch') for r in a]
        check_window(a,b)
        for index in range(3):
            bad=b.copy()
            bad[index]=dict(b[index],expense=1)
            with self.assertRaises(ValueError):
                check_window(a,bad)

    def test_replay_needs_daily_domains_and_trade(self):
        with tempfile.TemporaryDirectory() as tmp:
            log=Path(tmp)/'run.log'
            lines=['starter settlement soak: 92 checks, 0 failures']
            for d in range(63,154):
                domains={k:dict(hash='1',scope='committed',state_day=d) for k in DOMAINS}
                lines.append('AI_CONTINUITY='+json.dumps(dict(day=d,ai='1',economy='1',domains=domains)))
                lines.append('AI_TRADE='+json.dumps(dict(day=d,trade=dict(
                    dict.fromkeys(TRADE,1), investment_sparse_runtime_disabled=False))))
            log.write_text('\n'.join(lines))
            self.assertEqual(len(read(log,63)),91)
            for change in (lines[:-1],lines+[lines[-1]],['SCRIPT ERROR:']+lines,
                           [line.replace('owner_working_capital_reserved','missing') for line in lines],
                           [line.replace('approximation_cooldown_epochs_left','missing') for line in lines],
                           [line.replace('investment_sparse_runtime_disabled','missing') for line in lines],
                           [line.replace('false','0') for line in lines],
                           [line.replace('trade_plan_phase','unknown_field') for line in lines],
                           [line.replace('"state_day": 74','"state_day": 75') for line in lines]):
                log.write_text('\n'.join(change))
                with self.assertRaises(ValueError):
                    read(log,63)
