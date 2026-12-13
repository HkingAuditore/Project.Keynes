import unittest
from unittest.mock import patch
import numpy as np
from survey_gaps import decision, summarize, observed_scale
from train import Group
from test_survey import packet


class SurveyGapTests(unittest.TestCase):
    def test_opportunity_scale_uses_rules_not_hold_and_common_labels(self):
        y=np.zeros((2,32))
        y[1,0]=-1
        y[0,10]=np.nan
        g=Group(None,y,940,2,1,(0,1))
        with patch('survey_gaps.infer',return_value=np.nan_to_num(y)*4096):
            result=observed_scale([g],300,None)
        self.assertEqual(result['alternatives'],1)
        self.assertAlmostEqual(result['max_predicted_gain'],204.8)
        self.assertAlmostEqual(result['peak']['gain'],204.8)
        self.assertEqual(result['peak']['excluded'],[10])
        self.assertEqual(result['above_margin'],0)
        for groups in ([],[g._replace(seed=945)]):
            with self.assertRaises(ValueError):
                observed_scale(groups,1,None)

    def test_entire_packet_checks_strict_gain_and_range(self):
        p=packet(2,1)
        for a in p['actions']:
            a[120]=a[121]=4096
        row=dict(day=2,personality='one',agenda='develop')
        table={'one':[10000]*5}
        bounds=np.array([[-32768]*160,[32767]*160])
        def predict(margin,live=None):
            return decision(p,row,table,(None,bounds,margin),live)
        with patch('survey_gaps.infer',return_value=[[0]*32,[4]*32]):
            peak=predict(0)
            self.assertEqual(peak['reason'],'hybrid')
            self.assertEqual(predict(peak['gap'])['reason'],'margin')
            bounds[0,120]=-1
            missed=predict(0)
            self.assertEqual(missed['reason'],'unsupported')
            self.assertEqual(summarize([peak,missed])['positive'],1)
            self.assertIsNone(summarize([missed])['peak'])
            with self.assertRaisesRegex(ValueError,'trajectory'):
                predict(0,dict(day='3'))
            row['agenda']='expand'
            with self.assertRaisesRegex(ValueError,'agenda'):
                predict(0)
            row['agenda']='develop'
            p['actions'][0][120]=0
            with self.assertRaisesRegex(ValueError,'research'):
                predict(0)