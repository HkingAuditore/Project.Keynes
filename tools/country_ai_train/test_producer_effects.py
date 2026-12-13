import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from collect import digest
from producer_effects import common_rows, schedule, verify_source


class EffectTests(unittest.TestCase):
    def test_registration_needs_complete_training_dates(self):
        pair=dict(seed=942,slot=3,event=42,prior=12,lead=0)
        spec=dict(training_only=True,release_authorized=False,pairs=[pair])
        actions=[[0,-1,-1,0]+[0]*160]+[[4,t,-1,0]+[0]*159+[4096] for t in (1,2)]
        data=dict(build='guard',days=132,packets=[dict(seed=942,day=d,baseline=0,actions=actions) for d in (12,42)])
        with TemporaryDirectory() as tmp:
            plan,scan=Path(tmp)/'plan',Path(tmp)/'scan'
            def check(original=spec,current=data):
                plan.write_text(json.dumps(original))
                scan.write_text(json.dumps(current))
                return schedule(plan,scan)
            self.assertEqual(check()['planned_processes'],4)
            for bad in (dict(spec,release_authorized=True),dict(spec,training_only=1),dict(spec,pairs=[pair,pair]),
                        *[dict(spec,pairs=[dict(pair,**v)]) for v in (dict(slot=1),dict(prior=13),dict(lead=10))]):
                with self.assertRaises(ValueError):
                    check(bad)
            for bad in (dict(data,days=131),dict(data,packets=data['packets'][1:])):
                with self.assertRaises(ValueError):
                    check(current=bad)

    def test_reject_group_or_parent_drift(self):
        with TemporaryDirectory() as tmp:
            root=Path(tmp)
            plan=root/'plan'
            plan.write_text(json.dumps(dict(original={},selected=[dict(seed=942,day=42)])))
            group=root/'942-42'/'group.json'
            group.parent.mkdir()
            group.write_text('initial')
            (root/'extension.json').write_text(json.dumps(dict(plan_sha256=digest(plan),original={},
                added={'942-42':digest(group)},release_authorized=False)))
            verify_source(plan,root)
            for path in (group,plan):
                original=path.read_text()
                path.write_text(original+' ')
                with self.assertRaises(ValueError):
                    verify_source(plan,root)
                path.write_text(original)

    def test_match_by_action_including_hold_and_missing_outcomes(self):
        arm=[dict(cash=11,progress=-1,trace='old')]*3
        left=dict(actions=[[0],[4],[5]],arms=[arm]*3)
        right=dict(actions=[[0],[5],[6]],arms=[[dict(r,trace='new') for r in arm] for _ in range(3)])
        self.assertEqual(common_rows(left,right),2)
        for i in (0,1):
            for k in ('cash','progress'):
                right['arms'][i][2][k]+=1
                with self.assertRaises(ValueError):
                    common_rows(left,right)
                right['arms'][i][2][k]-=1
        for actions in ([[1],[5],[6]],[[0],[5],[5]]):
            with self.assertRaises(ValueError):
                common_rows(left,dict(right,actions=actions))