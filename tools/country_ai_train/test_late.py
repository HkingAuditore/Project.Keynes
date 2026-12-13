import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from collect import atomic,digest
from late_audit import read_lock
import numpy as np
from food_context import FoodContext,infer
from late_plan import alternative
from late_data import envelope
from late_head import install,fit
from late_train import measure,summary
from train import Group
from test_factorial import model


def group(seed=37101,day=169,withdraw=False):
    x = np.zeros((2,160),dtype=np.int64)
    x[int(not withdraw),120] = -1228
    y = np.zeros((2,32))
    y[:,8] = np.nan
    y[1,0] = .02
    return Group(x,y,seed,day,0,(0,3),((0,-1,-1),(3,-1,-1)))


class LateTests(unittest.TestCase):
    def test_component_masks(self):
        from late_influence import components
        y = group().y
        y[1,1] = .03
        y[1,2] = np.nan
        y[0,2] = .9
        values = components(y)
        self.assertFalse(values[:,2].any())
        self.assertGreater(values[1,0],0)
        self.assertLess(values[1,1],0)
        with self.assertRaises(ValueError):
            components(np.full_like(y,np.nan))

    def test_external_lock(self):
        with TemporaryDirectory() as folder:
            root = Path(folder)
            p = root/'protocol.json'
            keys = ['linear_parent','tiny_economic','small_economic']
            models = {}
            for key in keys:
                f = root/(key+'.pkml')
                f.write_bytes(key.encode())
                models[key] = dict(sha=digest(f))
            spec = dict(models=models,export=keys,release_authorized=False)
            atomic(p,spec)
            sha = digest(p)
            self.assertEqual(read_lock(root,sha),spec)
            f.write_bytes(b'changed')
            with self.assertRaises(ValueError):
                read_lock(root,sha)
            atomic(p,dict(spec,release_authorized=True))
            with self.assertRaises(ValueError):
                read_lock(root,sha)
            with self.assertRaises(ValueError):
                read_lock(root,digest(p))

    def test_support_excludes_whole_world(self):
        b = np.zeros((2,160),dtype=np.int64)
        g,h,i = group(),group(day=209),group(37102)
        h.x[:,4] = 17
        self.assertEqual(envelope(b,[g,h,i],37101)[1,4],0)
        self.assertEqual(envelope(b,[g,h,i],37102)[1,4],17)
        for rows in ([g,g],[group(37200)],[]):
            with self.assertRaises(ValueError):
                envelope(b,rows)
        g.x[:,119] = 1
        with self.assertRaises(ValueError):
            envelope(b,[g])

    def test_isolated_contrast(self):
        for side in (True,False):
            g = group(withdraw=side)
            a = [[k,-1,-1,0,*row] for k,row in zip(g.kinds,g.x)]
            self.assertEqual(alternative(dict(actions=a,baseline=0)),1)
            self.assertIsNone(alternative(dict(actions=a,baseline=1)))
            with self.assertRaises(ValueError):
                alternative(dict(actions=a+a[1:],baseline=0))
            for j in (2,42,124,159):
                a[1][j] += 1
                self.assertIsNone(alternative(dict(actions=a,baseline=0)))
                a[1][j] -= 1

    def test_spare_paths(self):
        for name in ('tiny','small'):
            p = FoodContext(model(name))
            h = np.zeros((32,6),dtype=int)
            h[0,0],h[1,3] = 50,-50
            q,_ = install(p,h)
            for side in (True,False):
                y = infer(q,group(withdraw=side).x)
                self.assertFalse(y[0].any())
                self.assertEqual(np.flatnonzero(y[1]).tolist(),[int(side)])
            p.layers[0][0][:] = 1
            with self.assertRaises(ValueError):
                install(p,h)
            h[0,0] = -128
            with self.assertRaises(ValueError):
                install(FoodContext(model(name)),h)

    def test_fit(self):
        p = FoodContext(model())
        rows = [group(s,169+40*k,k) for s in (37101,37102) for k in (0,1)]
        q,h = fit(p,rows,'economic')
        self.assertTrue(h[0].any())
        self.assertFalse(h[8].any())
        for bad in (rows[:2],rows+[group(37200)],rows+[rows[0]]):
            with self.assertRaises(ValueError):
                fit(p,bad,'economic')

    def test_margin_and_summary(self):
        h = np.zeros((32,6),dtype=int)
        h[0,0] = 100
        q,_ = install(FoodContext(model()),h)
        g = group(37200)
        bounds = np.stack([g.x.min(0),g.x.max(0)])
        def score(m):
            return measure(g,(q,bounds,m),[25,20,15,15,15,10])
        r = score(0)
        self.assertEqual(r['reason'],'hybrid')
        self.assertEqual(score(r['gap'])['reason'],'margin')
        bounds[0,120] += 1
        self.assertEqual(score(0)['reason'],'unsupported')
        self.assertIsNone(summary([r],True)['validation_bound'])
        with self.assertRaises(ValueError):
            summary([r])
        with self.assertRaises(ValueError):
            summary([r,r],True)
        rows = [dict(r,seed=s,day=d,mae=v) for s,d,v in [(37101,169,0),(37101,209,2),(37102,169,5)]]
        self.assertEqual(summary(rows)['mae'],3)