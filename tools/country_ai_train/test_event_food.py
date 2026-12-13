import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from collect import atomic,digest
from event_food import candidates,select
from event_head import install,fit,features,RAMPS
from event_train import verify,KEYS,EXPORT,check_unchanged
from food_context import FoodContext,infer
from test_factorial import model
from test_late import group


SEEDS = [39000,39001,39002,39003,39004,39005,39006,39009,39010,39011,39012,39017]


def packet(day=17):
    g = group(39000,day)
    return dict(seed=g.seed,day=g.day,baseline=0,actions=[[k,-1,-1,0,*row] for k,row in zip(g.kinds,g.x)])


class TransitionTests(unittest.TestCase):
    def test_research_timing_and_right_censoring(self):
        records = [dict(day=d,handle=7,population=40+int(d>=47),completed=int(d>=112),
                        hungry_share_q16=0,progress=100) for d in range(17,138,5)]
        selected, = candidates([packet()],records,137)
        self.assertEqual(selected['events'],[95])
        self.assertEqual(selected['population30'],1)
        self.assertFalse(candidates([packet()],records,106))
        records[-1]['completed'] = 0
        with self.assertRaises(ValueError):
            candidates([packet()],records,137)

    def test_sampling(self):
        options = [dict(seed=s,day=d,events=[d],population30=int(d==40),direction='activate',hunger=0,progress=0)
                   for s in SEEDS for d in (40,95,100)]
        result = select(options,18)
        self.assertEqual(result,select(options[::-1],18))
        self.assertEqual([r['day'] for r in result],[95]*12+[40]*6)
        for bad in (options[:-3],options+[options[0]],[dict(r,seed=40010) if r['seed']==39000 else r for r in options]):
            with self.assertRaises(ValueError):
                select(bad,18)

    def test_saturation_and_isolation(self):
        h = np.zeros((32,len(RAMPS)),dtype=int)
        h[:5] = np.eye(5,dtype=int)*100
        for name in ('tiny','small'):
            q = FoodContext(model(name))
            net,_ = install(q,h)
            g = group()
            for col,pivot,slope in RAMPS:
                g.x[:,col] = 32767 if slope>0 else -32768
            self.assertTrue((infer(net,g.x)[1,:5]==120).all())
            self.assertEqual(check_unchanged(q,net,[g.x,group(withdraw=True).x]),dict(unchanged=3,activation=1))
            for col,pivot,slope in RAMPS:
                g.x[:,col] = -32768 if slope>0 else 32767
            self.assertFalse(infer(net,g.x).any())
            q.layers[0][0][:] = 1
            with self.assertRaises(ValueError):
                install(q,h)
        h[0,0] = 128
        with self.assertRaises(ValueError):
            install(FoodContext(model()),h)

    def test_missing_channels_and_world_exclusion(self):
        q = FoodContext(model())
        groups = [group(s) for s in SEEDS[:4]]
        for g in groups:
            g.x[:,35] = 120
        _,h = fit(q,groups)
        self.assertTrue(h[0,0]>0)
        self.assertFalse(h[8].any())
        self.assertFalse(fit(q,groups[:2])[1].any())
        for bad in ([],[group(40010)],groups+[groups[0]],[group(withdraw=True)]):
            with self.assertRaises(ValueError):
                features(q,bad)

    def test_strata_do_not_confuse_timing_with_effects(self):
        from event_data import transition_report
        case = dict(seed=39000,day=38,events=[95],population30=1,gain=-2,
                    pop_delta=[0,0],completed_delta=[0,0],progress_delta=[0,42],
                    food_bp=[[0,0,-3000],[-3000,0,-3000]])
        rows = transition_report([case,dict(case,day=129,events=[],population30=0)])
        self.assertEqual(rows['near90']['90']['completed_changed'],0)
        self.assertEqual(rows['population30']['30']['population_changed'],0)
        self.assertEqual(rows['all']['90']['progress_changed'],2)
        self.assertEqual(rows['all']['worlds'],1)
        with self.assertRaises(ValueError):
            transition_report([case,case])

    def test_regression_requires_identical_bounds(self):
        from event_replay import compare
        q = FoodContext(model())
        b = np.zeros((2,160),dtype=int)
        with self.assertRaises(ValueError):
            compare((q,b,430),(q,b+1,430),[],{})
        with self.assertRaises(ValueError):
            compare((q,b,430),(q,b,429),[],{})

    def test_reversal_requires_both_observations(self):
        from event_safety import contrast
        def arm(rate,hunger,pop):
            return [dict(day=39+t,handle=7,food_subsidy_bp=rate,hungry_share_q16=h,population=n)
                    for t,h,n in zip((0,30,90),hunger,pop)]
        hold = arm(0,[0,1000,400],[40,41,42])
        change = arm(-3000,[0,0,500],[40,41,40])
        group = dict(seed=40044,day=39,baseline=0,arms=[hold,change])
        r = contrast(group)
        self.assertTrue(r['relief_then_population_loss'])
        self.assertTrue(r['relief_then_more_hunger'])
        change[1]['hungry_share_q16'] = 1000
        self.assertFalse(contrast(group)['relief_then_population_loss'])
        for bad in (dict(group,seed=39000),dict(group,arms=[change,hold]),dict(group,arms=[hold,change[:2]])):
            with self.assertRaises(ValueError):
                contrast(bad)
        change[2]['handle'] = 8
        with self.assertRaises(ValueError):
            contrast(group)

    def test_model_identity(self):
        with TemporaryDirectory() as folder:
            path = Path(folder)
            p = path/'protocol.json'
            models = {}
            for k in sorted(KEYS):
                f = path/(k+'.pkml')
                f.write_bytes(k.encode())
                models[k] = dict(sha=digest(f))
            spec = dict(export=EXPORT,release_authorized=False,models=models)
            atomic(p,spec)
            sha = digest(p)
            self.assertEqual(verify(path,sha),spec)
            f.write_bytes(b'bad model')
            with self.assertRaises(ValueError):
                verify(path,sha)
            f.write_bytes(k.encode())
            atomic(p,dict(spec,release_authorized=True))
            with self.assertRaises(ValueError):
                verify(path,sha)
            with self.assertRaises(ValueError):
                verify(path,digest(p))