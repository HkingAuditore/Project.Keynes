import argparse
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import numpy as np
from collect import digest
from market_tails import decompose
from stress_plan import choose,verify
from stress_model import basis,check,fit_heads,score
from stress_eval import compare,evaluate
from stress_freeze import freeze
from stress_reference import reference
from stress_safety import endpoints,aggregate
from test_annual import history
from test_food_plan import off
from train import Q,Group,infer,forward


def sample(s,d,k):
    packet=off(s,d)
    for x in packet['actions']:
        x[8]=k
        x[104]=2450
    return packet


def group(s,k,y):
    x=np.array([a[4:] for a in sample(s,88,k)['actions']])
    values=np.zeros((2,32))
    values[:,[10,26]]=np.nan
    values[1,17]=y
    values[1,4]=.01
    return Group(x,values,s,88,0,(0,3))


class StressTests(unittest.TestCase):
    def test_compare_same_country_not_just_same_seed(self):
        # Slot 1 has a smaller range than slot 2; global extrema have different slots.
        items=[sample(940,d,k) for d,k in [(79,920),(89,820),(78,800),(88,400),(93,400),(108,1)]]
        data=dict(days=190,seeds=[940],packets=items)
        picks=choose(data,set())
        self.assertEqual([r['day'] for r in picks],[78,88])
        self.assertEqual(picks,choose(dict(data,packets=items[::-1]),set()))
        for source,seen in [(data,{940}),(dict(data,seeds=[947]),set()),(dict(data,seeds=[945]),set()),
                            (dict(data,packets=items+items),set()),(dict(data,packets=items[1:3]),set()),
                            (dict(data,days=167),set())]:
            with self.assertRaises(ValueError):
                choose(source,seen)

    def test_saturation_is_bounded_and_separate(self):
        model=basis('trend')
        for k in (0,512,768,1024,4096):
            g=group(940,k,0.)
            v=forward(model,g.x/Q)[-2]
            z=v[1]-v[0]
            self.assertAlmostEqual(z[0],-8*1228/Q)
            self.assertAlmostEqual(z[1],2*np.clip(12*k/Q-1.5,0,4*1228/Q))
            self.assertAlmostEqual(z[2],2*np.clip(8.25-12*2450/Q,0,4*1228/Q))
            self.assertFalse(z[3:].any())
        with self.assertRaises(ValueError):
            basis('unsupported')

    def test_integer_model_uses_only_observations(self):
        a,b=group(940,100,0.),group(941,1200,.2)
        q=fit_heads([a,b],'hunger')
        y=infer(q,b.x)
        self.assertTrue((y[0]==0).all())
        self.assertEqual(y[1,10],0)
        self.assertGreater(y[1,17],infer(q,a.x)[1,17])
        for g in [a,b]:
            actual=decompose(g)
            p=score(np.nan_to_num(g.y[1])*Q)
            for key in p:
                self.assertAlmostEqual(actual[key],p[key])
        for bad in [a.x[::-1],a.x.astype(float),a.x[:1],a.x.copy()]:
            if np.array_equal(bad,a.x) and bad.dtype.kind=='i':
                bad[1,122]=50
            with self.assertRaises(ValueError):
                check(bad)
        for invalid in ([a],[a,b,b],[a,b._replace(seed=945)],[a,b._replace(y=np.nan_to_num(b.y))],
                        [a,b._replace(kinds=(0,1))],[a,b._replace(baseline=1)]):
            with self.assertRaises(ValueError):
                fit_heads(invalid,'hunger')

    def test_report_missed_losses_and_cost_of_veto(self):
        def row(g,w,p,v):
            return dict(gain=g,welfare=w,models={'m':dict(gain=p,welfare=v)})
        rows=[row(-10,-50,2,-50),row(3,-1,2,-51),row(0,-50,0,0)]
        v=compare(rows,'m',50)
        self.assertEqual((v['missed'],v['false_alarms'],v['material']),(1,1,2))
        self.assertEqual(v['selected']['material_losses'],1)
        self.assertEqual(v['veto']['changes'],0)
        self.assertEqual(v['veto']['regret'],1)
        self.assertEqual(v['withdraw']['material_losses'],2)
        self.assertAlmostEqual(v['rank'],.5)
        for data,limit in [([],50),(rows,0),([row(2,np.nan,0,0)],1)]:
            with self.assertRaises(ValueError):
                compare(data,'m',limit)

    def test_endpoint_warnings_and_unique_world_counts(self):
        base=[dict(r,food_subsidy_bp=-3000) for r in history() if r['day'] in (88,118,178)]
        changed=[dict(r,food_subsidy_bp=0) for r in base]
        changed[1]['hungry_share_q16']=16384
        g=dict(seed=940,day=88,arms=[base,changed],baseline=0)
        row=dict(seed=940,slot=2,pressure='higher',hunger=900,gain=-10.,models={'m':dict(gain=1)},
                 endpoints=endpoints(g))
        low=dict(row,pressure='lower',hunger=400,gain=6.)
        result=aggregate([row,low])
        self.assertEqual(result['endpoint_counts']['30']['warnings']['severe_hunger']['new'],2)
        self.assertEqual(result['offline_world_gain_q12']['m']['worlds'],1)
        self.assertEqual(result['offline_world_gain_q12']['m']['mean'],-2.)
        self.assertIsNone(result['offline_world_gain_q12']['m']['ci95'])
        self.assertEqual(result['offline_world_gain_q12']['m']['omit_one_world'],{})
        second=aggregate([row,low,dict(row,seed=941,gain=20.),dict(low,seed=941)])
        self.assertEqual(second['offline_world_gain_q12']['m']['omit_one_world'],{'940':13.,'941':-2.})
        for bad in [[row],[row,low]*2,[low,row],[row,dict(low,slot=1)],[row,dict(low,seed=941)]]:
            with self.assertRaises(ValueError):
                aggregate(bad)
        for bad in [dict(g,seed=945),dict(g,arms=[changed,base]),dict(g,arms=[base,changed[:-1]])]:
            with self.assertRaises(ValueError):
                endpoints(bad)
        changed[0]['cash']+=1
        with self.assertRaises(ValueError):
            endpoints(g)

    def test_no_scoring_or_freeze_after_tampering(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            p=root/'plan.json'
            p.write_text('{}')
            args=argparse.Namespace(scan=p,plan=p,roots=[root,root],sha=digest(p),output=p,expected=digest(p))
            with patch('stress_plan.register',return_value={'changed':1}):
                with self.assertRaisesRegex(ValueError,'frozen selection'):
                    verify(args)
            with patch('stress_eval.predict',return_value={'changed':1}):
                with self.assertRaisesRegex(ValueError,'changed withdrawal'):
                    evaluate(args)
            with self.assertRaises(ValueError):
                freeze(p,p,root,root,root,root/'out','invalid',{})
            args.original=args.models=root
            with patch('stress_reference.check_lineage'):
                with self.assertRaisesRegex(ValueError,'prior model'):
                    reference(args)