import unittest
import numpy as np
from food_audit import impact,summarize
from train import Group
from food_plan import choose,stratum
from test_survey import packet


def off(seed,day=3):
    p=packet(day,1,seed)
    a,b=p['actions']
    a[124],b[124]=b[124],a[124]
    a[8]=b[8]=900
    return p


class FoodPlanTests(unittest.TestCase):
    def test_no_labels_or_repeated_world_in_cell(self):
        items=[off(940),off(940,4),off(941),packet(2,1,940),packet(2,1,942)]
        result=choose(items,94,{(940,3)},2)
        self.assertEqual(choose(items[::-1],94,{(940,3)},2),result)
        self.assertEqual(len(result),4)
        self.assertEqual({(s['seed'],s['day']) for s in result if s['stratum']==['off',2,0]},
                         {(940,4),(941,3)})
        for bad in (items[:3],items[:2]+items[3:],items+[off(945)],items*2):
            with self.assertRaises(ValueError):
                choose(bad,94,set(),2)
        with self.assertRaises(ValueError):
            choose(items,92,set(),2)

    def test_intervention_sign_and_missing_markers(self):
        p=off(940)
        x=np.array([a[4:] for a in p['actions']])
        y=np.zeros((2,32))
        y[:,10]=np.nan
        y[1,17]=.25
        g=Group(x,y,940,3,0,(0,3))
        r=impact(g,p,{})
        self.assertEqual(r['actual']['day90']['hunger_pp'],25)
        self.assertLess(r['actual']['gain_q12'],0)
        with self.assertRaises(ValueError):
            summarize([])
        for bad in (g._replace(seed=945),g._replace(baseline=1),g._replace(x=x+1)):
            with self.assertRaises(ValueError):
                impact(bad,p,{})
        y[1,17]=np.nan
        with self.assertRaises(ValueError):
            impact(g,p,{})

    def test_only_isolated_food_rate(self):
        for idx in (125,126,142,163):
            p=off(940)
            p['actions'][1][idx]=1
            self.assertIsNone(stratum(p))
        for idx,value in ((124,-600),(0,1),(2,10)):
            p=off(940)
            p['actions'][1][idx]=value
            self.assertIsNone(stratum(p))
        p=off(940)
        p['actions'][0][37]=1
        p['actions'][1][37]=1
        self.assertEqual(stratum(p),('off',2,1))