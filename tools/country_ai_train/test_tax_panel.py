import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from collect import atomic, digest
from tax_panel import choose, freeze, triple
from tax_audit import attribution, coverage
from train import AccumulatorRelative, Group, Q, utility, quantize
from tax_signal import inspect
import numpy as np


def packet(seed=32100, day=62):
    rows = [[kind,-1,-1,0]+[0]*160 for kind in (0,1,2,2)]
    rows[2][126], rows[3][126] = 41,-41
    return dict(seed=seed,day=day,actions=rows,baseline=1)


class TaxPanelTests(unittest.TestCase):
    def test_require_matching_non_tax_dimensions(self):
        self.assertEqual(triple(packet()), [3,1,2])
        for index in (0,1,2,3,4,124,125,126,127,128,163):
            p = packet()
            p['actions'][3][index] += 1
            self.assertIsNone(triple(p))
        p = packet()
        p['actions'].append(p['actions'][2])
        with self.assertRaisesRegex(ValueError,'ambiguous'):
            triple(p)
        p = packet()
        p['actions'][1][126] = 41
        self.assertIsNone(triple(p))

    def test_independent_complete_windows(self):
        items = [packet(day=63),packet(),packet(32101),packet(32102,64)]
        expected = [(32100,62),(32101,62)]
        for seq in (items,items[::-1]):
            self.assertEqual([(r['seed'],r['day']) for r in choose(seq,153,2)], expected)
        for count in (True,0,3):
            with self.assertRaises(ValueError):
                choose(items,153,count)
        for seed in (1102,1122):
            with self.assertRaises(ValueError):
                choose(items+[packet(seed)],153,1)

    def test_contributions_preserve_mask_and_score(self):
        y = np.arange(96,dtype=float).reshape(3,32)/Q
        y[:,[10,26]] = np.nan
        pred = np.arange(96).reshape(3,32)*-2
        data = attribution(y,pred,[2,1,0])
        for k,i in [('cut',2),('rise',0)]:
            self.assertNotIn('30d_production',data[k])
            for label,values in [('actual',y*Q),('forecast',np.where(np.isfinite(y),pred,np.nan))]:
                scores = utility(values)
                self.assertAlmostEqual(sum(r[label] for r in data[k].values()),scores[i]-scores[1])
        self.assertLess(data['cut']['30d_hunger']['actual'],0)
        y[0,0] = np.inf
        with self.assertRaises(ValueError):
            attribution(y,pred,[2,1,0])

    def test_survey_never_counts_selected_world(self):
        scan = dict(packets=[packet(),packet(day=63),packet(32101)])
        bounds = np.zeros((2,160),dtype=int)
        bounds[1,122] = 41
        before = coverage(scan,{32100},bounds)
        self.assertEqual(before,dict(packets=1,supported=0,cut_packets=1,supported_cuts=0))
        bounds[0,122] = -41
        self.assertEqual(coverage(scan,{32100},bounds)['supported_cuts'],1)

    def test_signal_separates_fit_from_rounding(self):
        x = np.zeros((3,160),dtype=np.int64)
        x[:,122] = [0,41,-41]
        y = np.zeros((3,32))
        y[2,1] = .25
        g = Group(x,y,32100,62,0,(0,2,2))
        layers = [(np.zeros((160,64)),np.zeros(64)),(np.zeros((64,32)),np.zeros(32)),
                  (np.zeros((32,32)),np.zeros(32))]
        q = AccumulatorRelative(quantize(layers))
        d = inspect([g],[[2,0,1]],layers,q)
        self.assertGreater(d['actual_to_fit'],0)
        self.assertEqual(d['fit_to_quantized_weights'],0)
        self.assertEqual(d['quantized_to_integer'],0)
        for group in (g._replace(seed=1122),g._replace(baseline=2)):
            with self.assertRaises(ValueError):
                inspect([group],[[2,0,1]],layers,q)
        x[1,123] = 41
        with self.assertRaises(ValueError):
            inspect([g],[[2,0,1]],layers,q)

    def test_registration_is_bound_before_freeze(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            path = root/'plan.json'
            atomic(path,dict(worlds=1))
            sha = digest(path)
            atomic(path,dict(worlds=2))
            with patch('tax_panel.design',return_value=dict(worlds=1)):
                for expected in (sha,digest(path)):
                    with self.assertRaisesRegex(ValueError,'registration changed'):
                        freeze(root,root,root,path,root,root,expected)