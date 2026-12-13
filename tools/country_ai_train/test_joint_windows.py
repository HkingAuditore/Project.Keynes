import unittest
import numpy as np
from joint_windows import instruments,select,timeline
from joint_audit import evaluate
from train import Group


def packet():
    a = [[k,-1,-1,0]+[0]*160 for k in (0,2,3,4)]
    for r in a:
        r[124] = -1228
    a[1][128] = -82
    a[2][124] = 0
    return dict(actions=a,baseline=0,seed=34116,day=94,
                arms=[[dict(completed=v) for v in (1,1,2)]])


def series():
    return {d:dict(handle=42,slot=1,population=10,completed=1+int(d>=184))
            for d in range(94,185,5)}


class JointTests(unittest.TestCase):
    def test_isolate_single_instruments(self):
        self.assertEqual(instruments(packet()),dict(business=1,food=2))
        for i,j in [(1,1),(2,2),(2,128),(1,124),(1,126),(2,159),(1,128),(2,124)]:
            p = packet()
            p['actions'][i][j] += 1
            self.assertIsNone(instruments(p))
        p = packet()
        p['actions'].append(p['actions'][1])
        with self.assertRaises(ValueError):
            instruments(p)
        self.assertIsNone(instruments(dict(packet(),baseline=1)))

    def test_complete_horizon_and_valid_identity(self):
        self.assertEqual(timeline(packet(),series(),184)['first_observed'],90)
        self.assertIsNone(timeline(packet(),series(),183))
        for key in ('slot','handle','completed','missing'):
            rows = series()
            if key=='missing':
                rows.pop(144)
            else:
                rows[144][key] = 9
            with self.assertRaises(ValueError):
                timeline(packet(),rows,184)
        with self.assertRaises(ValueError):
            timeline(dict(packet(),seed=1122),series(),184)

    def test_independent_training_worlds(self):
        opts = [dict(seed=s,day=d,first_observed=t) for s,d,t in
                [(34116,94,90),(34116,154,30),(34114,94,25),(34101,152,65)]]
        self.assertEqual([r['seed'] for r in select(opts[::-1])],[34116,34114,34101])
        with self.assertRaises(ValueError):
            select(opts[:-1])

    def test_distinguish_research_loss_and_baseline_drift(self):
        p = packet()
        window = timeline(p,series(),184)
        x = np.asarray(p['actions'])[:,4:]
        y = np.zeros((4,32))
        y[:,[10,26]] = np.nan
        y[1,28] = -1
        g = Group(x,y,34116,94,0,(0,2,3,4),tuple(tuple(r[:3]) for r in p['actions']))
        pred = np.zeros_like(y,dtype=int)
        pred[1,4] = 10
        result = evaluate(g,window,p,pred)
        self.assertAlmostEqual(result['forced_loss'],122.88)
        self.assertAlmostEqual(result['arms'][1]['research_contribution'],-122.88)
        p['arms'][0][-1]['completed'] = 1
        with self.assertRaisesRegex(ValueError,'drift'):
            evaluate(g,window,p,pred)