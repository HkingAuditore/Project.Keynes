import unittest
from coverage_windows import choose


class CoverageWindowTests(unittest.TestCase):
    def test_fit_only_extras_never_enter_stopping_or_evaluation(self):
        import numpy as np
        from train import Group
        from land_network import evaluate
        from coverage_windows import augment
        groups = []
        for s in (40100,40101,40102,40103):
            x = np.zeros((4,160),dtype=np.int64)
            x[:,[103,112,116,117]] = 4096
            x[1,122], x[2,120], x[3,121] = 41,-1228,20
            x[:,0] = 10 if s==40100 else 1
            y = np.zeros((4,32))
            y[1,1],y[2,4],y[3,11] = .1,-.1,.2
            kinds = (0,2,3,4)
            groups.append(Group(x,y,s,392,0,kinds,tuple((a,-1,-1) for a in kinds)))
        profiles = {(g.seed,g.day):[25,20,15,15,15,10] for g in groups}
        extra = [g._replace(x=g.x.copy(),day=397,y=g.y.copy()) for g in groups]
        for g in extra: g.x[:,0] = 20
        for bad in ([groups[0]],extra+extra[:1],[extra[0]._replace(seed=40104)]):
            with self.assertRaises(ValueError):
                augment(groups,bad,40100)
        result = evaluate(groups,profiles,domain='economy',extra=extra)
        self.assertEqual(result['models']['tiny']['full']['windows'],4)
        self.assertEqual(result['models']['tiny']['full']['supported'],4)
        first = result['folds'][0]
        self.assertEqual(first['fit_dates'],[[40102,392],[40102,397],[40103,392],[40103,397]])
        from copy import deepcopy
        from land_network import OBJECTIVES
        from objective_matrix import compare
        evidence = {k:{f'{g.seed}-{g.day}':'group' for g in rows}
                    for k,rows in [('original',groups),('added',extra)]}
        matrix = {o:dict(deepcopy(result),objective=o,domain='coverage',evidence=evidence,
                         source_sha='plan',catalog_sha='catalog',tools={}) for o in OBJECTIVES}
        compare(matrix)
        for dates in (first['fit_dates'][:-1],first['fit_dates'][::-1],
                      [[40100,397],*first['fit_dates']],[[40101,397],*first['fit_dates']]):
            bad = deepcopy(matrix)
            bad['combined']['folds'][0]['fit_dates'] = dates
            with self.assertRaises(ValueError):
                compare(bad)
        for g in extra[:2]:
            g.x[:,0] = 99
            g.y[1,1] = 5
        repeated = evaluate(groups,profiles,domain='economy',extra=extra)
        self.assertEqual(first,repeated['folds'][0])
        self.assertEqual(result['models']['tiny']['cases'][0],repeated['models']['tiny']['cases'][0])

    def test_never_borrow_from_held_or_stopping_world(self):
        seeds = [40100,40101,40102,40103]
        anchors = [dict(seed=s,day=392) for s in seeds]
        def packet(s,d,v):
            actions = [[kind,-1,-1,0]+[0]*160 for kind in [0,2,3,4]]
            for a in actions:
                a[4]=v
            return dict(seed=s,day=d,actions=actions,baseline=0)
        rows = [packet(s,392,20 if s==40100 else 0) for s in seeds]
        rows.extend(packet(s,397,30) for s in seeds[:2])
        rows.append(packet(40102,417,30))
        with self.assertRaises(ValueError):
            choose(anchors,500,rows,5)
        rows.append(packet(40103,402,20))
        result = choose(anchors,500,rows,5)
        self.assertEqual(result['supported_after'],4)
        self.assertEqual(result['supported_before'],3)
        self.assertEqual(result['selected'][0]['seed'],40103)
        self.assertEqual(result,choose(anchors,500,rows[::-1],5))
        for bad in (rows[1:],rows+rows[:1],rows+[packet(945,392,9)]):
            with self.assertRaises(ValueError):
                choose(anchors,500,bad,5)
        with self.assertRaises(ValueError):
            choose(anchors,500,rows,4)
