import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
import numpy as np
from collect import atomic,digest
from fiscal_rank import add_food,loss,prune,train
from rank_matched import first,observe,register
from rank_panel import lock,verified
from rank_strategy import replay
from rank_probe import compare,decompose
from test_factorial import model
from test_survey import packet
from train import DIMS,infer


class RankingTests(unittest.TestCase):
    def test_prune_only_unreachable(self):
        rng = np.random.default_rng(7)
        x = rng.integers(-32768,32768,size=(16,160),dtype=np.int64)
        x[:,:120] = x[0,:120]
        for name in DIMS:
            q = model(name)
            for w,b,s in q:
                w[:] = rng.integers(-127,128,w.shape)
                w[:,0] = 0
                b[:] = 31
            before = infer(q,x)
            clean = prune(q)
            self.assertEqual(q[0][1][0],31)
            self.assertEqual(clean[0][1][0],0)
            np.testing.assert_array_equal(before,infer(clean,x))
            with self.assertRaises(ValueError):
                add_food(clean,np.ones(32,dtype=np.int64))

    def test_trapezoid_and_forbidden_weights(self):
        for name in DIMS:
            q = model(name)
            head = np.full(32,20,dtype=np.int64)
            p = add_food(q,head)
            x = np.zeros((3,160),dtype=np.int64)
            x[:2,120] = -1228
            x[1,124] = -82
            for hunger,relief in [(0,100),(82,100),(245,100),(4096,100),(140,0)]:
                x[:,4],x[:,21] = hunger,relief
                self.assertFalse(infer(p,x).any())
            x[:,4],x[:,21] = 150,600
            self.assertFalse(infer(p,x)[:2].any())
            self.assertTrue((infer(p,x)[2]>0).all())
            for bad in (head[:-1],head*9,head.astype(float)):
                with self.assertRaises(ValueError):
                    add_food(q,bad)

    def test_rank_includes_nonfiscal_arm(self):
        y = np.zeros((9,32))
        y[6,0] = .01
        y[:,10] = np.nan
        g = SimpleNamespace(seed=34101,x=np.zeros((9,160)),y=y)
        pred = np.zeros_like(y)
        pred[4,0] = 45
        costs,case = loss(g,pred)
        self.assertEqual((case['pick'],case['best']),(4,6))
        self.assertGreater(case['rank_loss'],0)
        self.assertGreater(case['regret'],0)
        self.assertEqual(costs[10],0)
        for bad in (pred[:-1],np.full_like(y,np.inf)):
            with self.assertRaises(ValueError):
                loss(g,bad)
        for s in (34101,35109):
            with self.assertRaises(ValueError):
                train(model(),[(g,[]),(SimpleNamespace(seed=s),[])])

    def test_replay_respects_threshold_support_and_hold(self):
        x = np.zeros((3,160),dtype=np.int64)
        x[:,116:118] = 4096
        y = np.zeros((3,32))
        y[2,0] = 1
        g = SimpleNamespace(seed=35109,day=122,x=x,y=y,baseline=1,kinds=[0,1,4],
                            targets=[(0,-1,-1),(1,-1,-1),(4,1,-1)])
        bounds = np.stack((x.min(0),x.max(0)))
        with patch('rank_strategy.infer',return_value=x[:,:32]),patch('rank_strategy.policy_score',side_effect=[0,0,0,0,0,8,0,0,8,0,0,8]):
            tied = replay(g,(None,bounds,0),[])
            self.assertEqual((tied['winner'],tied['pick']),(0,1))
            self.assertEqual(replay(g,(None,bounds,8),[])['reason'],'margin')
            self.assertEqual(replay(g,(None,bounds,7),[])['pick'],2)
            x[2,124] = -82
            self.assertEqual(replay(g,(None,bounds,7),[])['reason'],'unsupported')
        x[:,116] = 0
        with self.assertRaises(ValueError):
            replay(g,(None,bounds,0),[])

    def test_refuse_invalid_validation_evidence(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root/'protocol.json'
            spec = dict(seeds=[35109],day=122,release_authorized=False,models={},tools={})
            atomic(path,spec)
            for sha in ('x',digest(path)):
                with self.assertRaises(ValueError):
                    lock(root,sha)
            with self.assertRaises(ValueError):
                verified(root,spec)
            with patch('rank_matched.lock',return_value=dict(spec,groups={},build='fixture')):
                for seeds in ([35109,35111,35121],[34100,35111,35121],[35111,35121],[35111,35111,35121]):
                    with self.assertRaises(ValueError):
                        register(root,'x',seeds,154)

    def test_decomposition_of_population_gap(self):
        y = np.zeros((4,32))
        y[:,10] = np.nan
        y[1,16] = 1/41
        group = SimpleNamespace(y=y,x=np.zeros((4,160),dtype=np.int64))
        report = decompose(group,model(),3)
        self.assertEqual(report['best'],1)
        self.assertAlmostEqual(report['forced_regret'],4096*.075/41)
        self.assertEqual(report['terms']['90d_population']['forecast'],0)
        self.assertNotIn('30d_production',report['terms'])

    def test_native_probe_requires_same_scoring_and_decision(self):
        common = dict(scores=[0,1,1],reason='margin',baseline=0,margin=5,day=122)
        case = dict(common,winner=1,pick=0,unsupported=[])
        live = dict(common,best=1,selected=0,outside=[])
        compare(case,live)
        for key in live:
            with self.assertRaises(ValueError):
                compare(case,dict(live,**{key:None}))

    def test_marker_and_exact_schedule(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            args = SimpleNamespace(root=root,godot='godot',project='.',days=5)
            def inspect(cmd,**kwargs):
                self.assertTrue((Path(kwargs['env']['PK_SAVE_DIR'])/'.ai-experiment').is_file())
            with patch('rank_matched.subprocess.run',side_effect=inspect):
                observe(args,35111)
                with self.assertRaises(FileExistsError):
                    observe(args,35111)
        trace = '0 0 0 0 survey3;'+';'.join(' '.join(map(str,r)) for r in packet(2,5)['actions'])
        rows = [dict(day=d,slot=s,handle=s,commands_rejected=0,population=40,trace='' if d==1 else trace)
                for d,s in [(1,1),(1,2),(1,3),(2,3),(3,2),(4,1)]]
        self.assertIsNone(first(35111,5,rows))
        for bad in (rows[:-1],rows+[rows[-1]],rows[:-1]+[dict(rows[-1],commands_rejected=1)]):
            with self.assertRaises(ValueError):
                first(35111,5,bad)