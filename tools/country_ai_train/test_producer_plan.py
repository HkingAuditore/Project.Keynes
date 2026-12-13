import unittest
from producer_plan import choose


class ProducerPlanTests(unittest.TestCase):
    def test_budget_requires_both_windows_and_identical_move_targets(self):
        states=[dict(day=day,slot=3,active=0,pending=0,lead=3,move=True,
                     first_output_days=4 if day==42 else None) for day in (12,42)]
        results=[dict(seed=940,choices=states)]
        hold=[0,-1,-1,0]+[0]*160
        def move(tech):
            return [4,tech,-1,0]+[0]*159+[4096]
        packets={(940,d):dict(baseline=0,actions=[hold.copy(),move(7),move(8)]) for d in (12,42)}
        def pick(budget=8,existing=()):
            return choose(results,packets,set(existing),92+40,budget)
        self.assertEqual(pick()['planned_processes'],8)
        self.assertEqual(pick(4,[(940,42)])['selected'],[dict(seed=940,day=12,arms=3)])
        for cost in (0,4,7):
            with self.assertRaises(ValueError):
                pick(cost)
        for key,value in [('slot',1),('lead',2),('pending',1),('first_output_days',2)]:
            old=states[0][key]
            states[0][key]=value
            with self.assertRaises(ValueError):
                pick()
            states[0][key]=old
        # Within-window changes to funding, weights or the land goal cannot
        # be called pure queue priority interventions, even on both dates.
        for idx in (124,125,129,142):
            for packet in packets.values():
                packet['actions'][1][idx]=1
            with self.assertRaises(ValueError):
                pick()
            for packet in packets.values():
                packet['actions'][1][idx]=0
        packets[940,42]['actions'][1][1]=71
        with self.assertRaises(ValueError):
            pick()