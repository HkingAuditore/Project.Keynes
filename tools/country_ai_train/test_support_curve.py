import unittest
import numpy as np
from test_survey import packet
from support_curve import curve


class CurveTests(unittest.TestCase):
    def setUp(self):
        self.bounds = np.array([a[4:] for a in packet(2,0)['actions']],dtype=np.int16)
        self.bounds.sort(axis=0)
        self.items = [packet(2,10,940),packet(3,20,941),packet(4,30,942),packet(7,100,940)]

    def test_probe_never_contributes_to_envelope(self):
        result = curve(self.items,94,self.bounds,[3,6])
        self.assertEqual(result,curve(self.items[::-1],94,self.bounds,[3,6]))
        self.assertEqual([f['ceiling']['supported'] for f in result['folds']],[1,1,0])
        for f in result['folds']:
            self.assertEqual(f['before']['supported'],0)
            self.assertEqual(f['ceiling']['total'],1)
            for point in f['points']:
                self.assertEqual(point['projected']['supported'],f['ceiling']['supported'])
                self.assertLessEqual(point['spent'],point['budget'])
                self.assertTrue(all(w['seed']!=f['probe'] and w['day']<7 for w in point['selected']))
        self.assertEqual(result['folds'][-1]['ceiling']['outside'],{'population':1})

    def test_exchange_does_not_select_using_probe_features(self):
        def fold(items):
            return curve(items,94,self.bounds,[3],exchange=True)['folds'][0]
        old=fold(self.items)
        new=fold([packet(2,250,940),*self.items[1:]])
        self.assertEqual(old['points'][0]['selected'],new['points'][0]['selected'])
        self.assertNotEqual(old['ceiling']['supported'],new['ceiling']['supported'])
        with self.assertRaises(ValueError):
            fold(self.items[:2])

    def test_no_possible_growth_and_invalid_inputs(self):
        self.bounds[1,0]=50
        self.assertEqual(curve(self.items,94,self.bounds,[3])['folds'][0]['points'][0]['spent'],0)
        for items,budgets in ((self.items,[2]),(self.items,[]),(self.items,[6,3]),
                              (self.items[:1],[3]),(self.items+[packet(3,2,945)],[3]),
                              (self.items*2,[3]),(self.items+[packet(7,2,943)],[3])):
            with self.assertRaises(ValueError):
                curve(items,94,self.bounds,budgets)