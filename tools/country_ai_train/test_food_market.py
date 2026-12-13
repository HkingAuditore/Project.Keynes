import argparse
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import numpy as np
from collect import digest
from food_market import Q,analyze,extract
from market_ablation import compare,predict
from market_trial import choose,evaluate
from market_mlp import inject,forecast,COLUMNS,SLOTS,compare as verify_mlp
from market_tails import decompose,profile
from train import Group,utility
from test_completion import timeline
from test_survey import packet
from test_food_plan import off


class FoodMarketTests(unittest.TestCase):
    def setUp(self):
        self.good=dict(id='staple',equivalent=65536,stock=30000,offered_supply_ema=2000,
                       demand_ema=1000,realized_withdrawal_ema=3000,price=10000,
                       market_cell_count=1,shortage_q16=32768)
        self.farm=dict(id='farm',units=4,suspended_units=1,jobs_required=8,jobs_filled=4,
                       utilization_q16=32768,capacity_q16=65536,producer_support_per_day=1000)
        self.x=[0]*160
        self.x[32]=Q

    def test_equivalent_weighting_and_unknowns(self):
        second=dict(self.good,id='produce',equivalent=2*65536,stock=0,shortage_q16=0,price=5000)
        result=extract(dict(markets=[self.good,second],farms=[self.farm]),self.x)
        self.assertEqual(result,dict(stock_30=Q//3,offered=2*Q,withdrawal=3*Q,shortage=Q//6,
                         price_income=Q//20,staffing=Q//2,suspended=Q//4,utilization=Q//2,capacity=Q))
        self.assertTrue(all(v is None for v in extract(dict(markets=[],farms=[]),self.x).values()))
        self.x[32]=0
        self.assertIsNone(extract(dict(markets=[self.good],farms=[]),self.x)['price_income'])

    def test_refuse_corrupt_markets(self):
        for key,value in [('stock',-1),('price',True),('market_cell_count',0),('equivalent',0),
                          ('equivalent',262145),('shortage_q16',65537),('id','')]:
            with self.assertRaises(ValueError):
                extract(dict(markets=[dict(self.good,**{key:value})],farms=[]),self.x)
        for farms in ([self.farm]*2,[dict(self.farm,suspended_units=5)],[dict(self.farm,capacity_q16=65537)]):
            with self.assertRaises(ValueError):
                extract(dict(markets=[],farms=farms),self.x)

    def test_same_country_previous_day_only(self):
        history=timeline()
        samples=[dict(day=r['day']-1,generation=r['day'],handle=r['handle'],markets=[self.good],farms=[])
                 for r in history[3:]]
        self.assertEqual(analyze(940,92,history,samples)['choices'][0]['day'],2)
        for bad in [samples[:-1],samples[::-1],*[ [dict(samples[0],**v)]+samples[1:] for v in
                    [dict(day=2),dict(handle=4),dict(generation=10)]]]:
            with self.assertRaises(ValueError):
                analyze(940,92,history,bad)

    def test_predict_never_reads_probe_labels_or_scales(self):
        x=np.array([[1.,0],[2.,0],[3.,500]])
        train=np.array([True,True,False])
        def score(y):
            return predict(x,np.array(y),train,~train)
        expected=score([1,2,np.nan])
        x[2,1]=-500
        np.testing.assert_array_equal(expected,score([1,2,-1000]))
        with self.assertRaises(ValueError):
            score([1,np.nan,0])
        with self.assertRaises(ValueError):
            predict(x,np.ones(3),train,train)
        for samples in ([],[dict(seed=940,day=2)]*3,[dict(seed=s,day=2) for s in (940,941,945)]):
            with self.assertRaises(ValueError):
                compare(samples)

    def test_diagnostic_columns_are_ephemeral_and_shared(self):
        x=np.zeros((2,160),dtype=np.int64)
        x[1,120]=Q
        obs=dict(zip(COLUMNS,range(1,len(COLUMNS)+1)))
        encoded=inject(x,obs,COLUMNS)
        self.assertFalse(x[:,SLOTS].any())
        for row in encoded:
            np.testing.assert_array_equal(row[list(SLOTS)],list(obs.values()))
        np.testing.assert_array_equal(encoded[:,120:],x[:,120:])
        for bad in [None,True,-1,32768]:
            with self.assertRaises(ValueError):
                inject(x,{**obs,COLUMNS[0]:bad},COLUMNS)
        changed=x.copy()
        changed[1,1]=1
        for data,fields in [(encoded,COLUMNS),(changed,COLUMNS),(x,('unknown',)),(x[:1],COLUMNS)]:
            with self.assertRaises(ValueError):
                inject(data,obs,fields)

    def test_forecast_rejects_leaks_and_mask_changes(self):
        groups=[argparse.Namespace(seed=s,kinds=(0,3),baseline=0,y=np.zeros((2,32))) for s in (940,941,942)]
        for s in (940,945,947):
            with self.assertRaisesRegex(ValueError,'independent'):
                forecast(groups,[(s,None)])
        groups[-1].y[1,0]=np.nan
        with self.assertRaisesRegex(ValueError,'masks'):
            forecast(groups,[(943,None)])
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/'forecasts.json'
            path.write_text('{}')
            with patch('market_mlp.design',return_value={'changed':True}):
                for sha in ('invalid',digest(path)):
                    with self.assertRaisesRegex(ValueError,'frozen forecasts'):
                        verify_mlp(argparse.Namespace(output=path,verify=[tmp,sha]))

    def test_tails_preserve_weights_masks_and_worlds(self):
        x=np.zeros((2,160),dtype=np.int64)
        x[0,120]=-1228
        y=np.zeros((2,32))
        y[:,[10,26]]=np.nan
        y[1,4]=1
        y[1,17]=1
        g=Group(x,y,940,88,0,(0,3))
        row=decompose(g)
        self.assertAlmostEqual(row['gain'],utility(y)[1]*Q)
        self.assertAlmostEqual(row['short'],row['fiscal'])
        self.assertAlmostEqual(row['long'],row['welfare'])
        self.assertLess(row['gain'],0)
        second=decompose(g._replace(seed=941,y=-y))
        self.assertEqual(profile([row,second])['reversals'],2)
        for data in [[row],[row,row,second],[row,dict(second,long=0)],[row,dict(second,direction='on')]]:
            with self.assertRaises(ValueError):
                profile(data)
        for bad in (g._replace(seed=947),g._replace(baseline=1),g._replace(y=np.nan_to_num(y)*np.nan)):
            with self.assertRaises(ValueError):
                decompose(bad)

    def test_refuse_unregistered_or_reused_world(self):
        data=dict(seeds=[940],days=178,packets=[off(940,88),packet(4,1)])
        self.assertEqual([p['day'] for p in choose(data,set())],[4,88])
        for source,seen in [(data,{940}),(dict(data,seeds=[945]),set()),(dict(data,days=177),set()),
                            (dict(data,seeds=[940,940]),set())]:
            with self.assertRaises(ValueError):
                choose(source,seen)
        with tempfile.TemporaryDirectory() as tmp:
            plan=Path(tmp)/'plan.json'
            plan.write_text('{}')
            with patch('market_trial.register',return_value={'changed':True}):
                for sha in ('invalid',digest(plan)):
                    with self.assertRaisesRegex(ValueError,'changed registered'):
                        evaluate(argparse.Namespace(plan=plan,verify=[tmp,sha]))