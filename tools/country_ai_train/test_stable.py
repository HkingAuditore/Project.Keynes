import unittest
from tempfile import TemporaryDirectory
from pathlib import Path
import numpy as np
from collect import atomic,digest
from stable_head import robust_step,stable
from stable_train import EXPORT,NAMES,verify
from test_late import group
from food_context import FoodContext,infer
from test_factorial import model


def channel(y,seeds=None):
    if seeds is None:
        seeds = [37101,37102,37103,37104][:len(y)]
    return robust_step(np.array(seeds),np.zeros(len(y),dtype=int),np.full(len(y),2456),np.array(y))


class StableTests(unittest.TestCase):
    def test_single_world_cannot_drive_correction(self):
        self.assertEqual(channel([0,0,0,30000]),0)
        self.assertEqual(channel([50,50,np.nan,np.nan]),0)
        self.assertEqual(channel([np.nan]*4),0)
        self.assertGreater(channel([50,50,50,-30000]),0)
        self.assertEqual(channel([-50,-50,-50,30000]),-channel([50,50,50,-30000]))

    def test_world_mass_and_domain(self):
        self.assertEqual(channel([45,72,40,75]),channel([75,45,72,40,75],[37104,37101,37102,37103,37104]))
        with self.assertRaises(ValueError):
            channel([1,1,1],[37101,37102,38103])
        with self.assertRaises(ValueError):
            channel([1,1,np.inf])
        with self.assertRaises(ValueError):
            channel([1,2,3],[37101])

    def test_direction_and_missing_labels(self):
        both = [group(s,169+40*k,k) for s in (37101,37102,37103,37104) for k in (0,1)]
        for g in both:
            if g.day==209:
                g.y[1,0] *= -1
        for name in ('tiny','small'):
            parent = FoodContext(model(name))
            net,h = stable(parent,both)
            self.assertGreater(infer(net,both[0].x)[1,0],0)
            self.assertLess(infer(net,both[1].x)[1,0],0)
            self.assertFalse(h[8].any())
            self.assertFalse(h[:,[1,2,4,5]].any())
            np.testing.assert_array_equal(stable(parent,list(reversed(both)))[1],h)
            with self.assertRaises(ValueError):
                stable(parent,both[::2])

    def test_require_matched_policy_comparisons(self):
        from stable_compare import matched
        a = dict(seed=38103,day=197,baseline=0,actual=[0,1],outside=[],margin=430,arms=2,
                 forced_regret=1.,mae=2.,optimism=1.,realized_if_selected=0.,forced=0,gap=0)
        b = dict(a,forced_regret=0.,forced=1,gap=5)
        result = matched([a],[b])
        self.assertEqual(result['regret_reduction']['mean'],1)
        self.assertEqual(result['gated_gain']['mean'],0)
        self.assertIsNone(result['regret_reduction']['ci95'])
        for change in (dict(seed=38110),dict(day=198),dict(actual=[0,2]),dict(outside=[5]),dict(margin=429)):
            with self.assertRaises(ValueError):
                matched([a],[dict(b,**change)])
        with self.assertRaises(ValueError):
            matched([a,a],[b,b])
        with self.assertRaises(ValueError):
            matched([a],[])

    def test_masked_risk_attribution(self):
        from stable_risk import attribution,contrasts
        g = group(38103)
        g.y[1,28] = 1
        p = np.zeros((2,32),dtype=int)
        p[1,8] = 4096
        row,err = attribution(g,p,430)
        self.assertEqual(err[1,8],0)
        self.assertEqual([(r['label'],r['horizon']) for r in row['above_stored_margin']],[('completed',90)])
        self.assertEqual(len(contrasts([g])),1)
        g.x[1,121] = 1
        self.assertFalse(contrasts([g]))
        with self.assertRaises(ValueError):
            attribution(group(),p,430)
        with self.assertRaises(ValueError):
            attribution(g,p[:1],430)

    def test_locked_variants(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            p = root/'protocol.json'
            hashes = {}
            for key in sorted(NAMES):
                f = root/(key+'.pkml')
                f.write_bytes(key.encode())
                hashes[key] = dict(sha=digest(f))
            spec = dict(export=EXPORT,release_authorized=False,models=hashes)
            atomic(p,spec)
            sha = digest(p)
            self.assertEqual(verify(root,sha),spec)
            f.write_bytes(b'corrupt')
            with self.assertRaises(ValueError):
                verify(root,sha)
            f.write_bytes(key.encode())
            for bad in (dict(spec,release_authorized=True),dict(spec,export=EXPORT[:2]),dict(spec,models={})):
                atomic(p,bad)
                with self.assertRaises(ValueError):
                    verify(root,digest(p))
                with self.assertRaises(ValueError):
                    verify(root,sha)