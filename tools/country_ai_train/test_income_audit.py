import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from collect import atomic,digest
from income_audit import check_models, isolation, opportunity, summarize
from income_response import install
from test_fusion import blank
from train import AccumulatorRelative, DIMS


class AuditTests(unittest.TestCase):
    def test_null_no_triples_and_rule_tie(self):
        self.assertIsNone(summarize([])['mae_q12'])
        row = dict(seed=33004,indices=[2,0,1],actual=[-4,0,2],forecast=[0,0,0])
        result = summarize([row])
        self.assertEqual(result['mae_q12'],3)
        self.assertEqual(result['regret_q12'],2)
        self.assertEqual(result['correct_directions'],0)
        self.assertEqual(summarize([dict(row,forecast=[1,0,1])])['regret_q12'],0)
        for rows in ([row,row],[dict(row,actual=[0,1,2])],[dict(row,forecast=[0,0,np.inf])]):
            with self.assertRaises(ValueError):
                summarize(rows)

    def test_opportunity_distinguishes_regret_and_loss(self):
        from train import Group, Q, utility
        y = np.zeros((3,32))
        y[:,[10,26]] = np.nan
        y[0,4], y[2,4] = .5,-.25
        group = Group(np.zeros((3,160),dtype=int),y,33004,94,1,(0,1,3),
                      ((0,-1,-1),(1,-1,-1),(3,-1,-1)))
        scores = utility(y)*Q
        row = dict(actual=scores,forced=2,forced_gain=scores[2],supported=False,
                   forced_loss=scores[0]-scores[2])
        pred = np.zeros_like(y)
        case = opportunity(group,pred,row)
        self.assertFalse(case['supported'])
        self.assertEqual(case['regret'],3*case['loss_vs_rules'])
        self.assertEqual(case['components']['30d_cash']['actual'],case['regret'])
        with self.assertRaisesRegex(ValueError,'attribution mismatch'):
            opportunity(group,pred,dict(row,forced_loss=0))

    def test_comparison_registration_and_report(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            for k in ('parent','conditioned','constant'):
                (root/k).mkdir()
                atomic(root/k/'report.json',{})
            path = root/'comparison.json'
            atomic(path,{k:digest(root/k/'report.json') for k in ('parent','conditioned','constant')})
            sha = digest(path)
            atomic(root/'constant/report.json',dict(changed=True))
            with self.assertRaisesRegex(ValueError,'comparison report'):
                check_models(root,root/'parent',root,sha)
            atomic(path,{})
            with self.assertRaisesRegex(ValueError,'comparison registration'):
                check_models(root,root/'parent',root,sha)

    def test_refuse_any_non_income_drift(self):
        parent = AccumulatorRelative(blank(DIMS['tiny']))
        q = install(parent,np.ones((32,2),dtype=int))
        x = np.zeros((3,160),dtype=np.int64)
        x[1,122],x[2,123] = 41,41
        self.assertEqual(isolation([x],parent,q),dict(unchanged_zero_step=2,tax_steps=1,changed_tax_steps=1))
        with self.assertRaisesRegex(ValueError,'incomplete'):
            isolation([x[:1]],parent,q)
        q[0][0][0,123] = 120
        with self.assertRaisesRegex(ValueError,'drift'):
            isolation([x],parent,q)
        x[0,122] = 1
        with self.assertRaisesRegex(ValueError,'hold'):
            isolation([x],parent,q)