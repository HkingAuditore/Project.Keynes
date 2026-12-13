import unittest
import numpy as np
from population_plan import window,select
from population_data import summarize
from population_head import attach,features,fit,OUTPUTS,RAMPS
from population_eval import aggregate,impact,forecast
from test_factorial import actions,model
from train import Group,DIMS,infer


def fixture(seed=36101):
    p = actions()
    p.update(seed=seed,day=64)
    x = np.array(p['actions'])[:,4:]
    x[:,[4,5,21,32]] = [200,3800,600,550]
    y = np.zeros((len(x),32))
    y[[2,4],16] = -1/41
    g = Group(x,y,seed,64,0,tuple(a[0] for a in p['actions']))
    rows = {d:dict(slot=1,handle=71,population=41+int(d>=119)) for d in range(64,155,5)}
    p['arms'] = [[dict(population=v,food_subsidy_bp=0 if i in (2,4) else -3000)
                  for v in [41,41,41 if i in (2,4) else 42]] for i in range(len(x))]
    return p,rows,g


class PopulationTests(unittest.TestCase):
    def test_window_requires_complete_world_and_identity(self):
        p,rows,_ = fixture()
        self.assertEqual(window(p,rows,154)['growth'],1)
        self.assertIsNone(window(p,rows,153))
        for k,v in [('population',1.5),('population',-1),('handle',72),('slot',2)]:
            broken = {**rows,99:dict(rows[99],**{k:v})}
            with self.assertRaises(ValueError):
                window(p,broken,154)
        with self.assertRaises(ValueError):
            window(dict(p,seed=35109),rows,154)
        rows.pop(99)
        with self.assertRaises(ValueError):
            window(p,rows,154)

    def test_unique_sampling_order(self):
        opts = []
        for i,seed in enumerate([36101,36102,36104,36105,36106,36107,36109,36110,36111]):
            p,rows,_ = fixture(seed)
            if i>=4:
                p['actions'].pop()
            opts.append(window(p,rows,154))
        self.assertEqual(select(opts),select(opts[::-1]))
        self.assertEqual(len({p['seed'] for p in select(opts+opts)}),9)
        for bad in (opts[2:],opts[:-1]+opts[:1]):
            with self.assertRaises(ValueError):
                select(bad)

    def test_relative_population_not_absolute_decline(self):
        p,rows,g = fixture()
        w = dict(window(p,rows,154),role="joint_growth")
        self.assertEqual(summarize(p,g,w)['food_delta'],[0,-1])
        p['arms'][2][2]['food_subsidy_bp'] = -3000
        self.assertEqual(summarize(p,g,w)['subsidy_bp']['withdraw'],[0,0,-3000])
        for k in ('population','food_subsidy_bp'):
            bad,_,_ = fixture()
            bad['arms'][2][0][k] += 1
            with self.assertRaises(ValueError):
                summarize(bad,g,w)
        p['arms'][2][2]['population'] = 42
        with self.assertRaises(ValueError):
            summarize(p,g,w)

    def test_exact_population_only_and_constant_world_weight(self):
        groups = [fixture(s)[2] for s in (36101,36102,36104)]
        for name in DIMS:
            parent = model(name)
            x = groups[0].x.copy()
            phi,acc,y,w = features(parent,groups)
            self.assertTrue((w==.5).all())
            self.assertTrue((phi[:,0]==2048).all())
            for variant in ('constant','conditioned','cautious'):
                trained,head = fit(parent,groups,variant)
                pred = infer(trained,x)
                self.assertTrue((pred[[2,4],16]<0).all())
                self.assertFalse(np.delete(pred,16,axis=1).any())
                self.assertFalse(pred[[0,1,3]].any())
                self.assertFalse(infer(parent,x).any())
            x[:,21] = 0
            self.assertFalse(infer(trained,x).any())
            x[:,21] = 600
            x[:,120] = 0
            x[1,120] = -1228
            self.assertTrue((infer(trained,x)[1,16]>0))

    def test_reports_activation_side_effect_and_unseen_losses(self):
        g = fixture()[2]
        q = model()
        h = np.ones((2,len(RAMPS)),dtype=int)
        trained,_ = attach(q,h)
        x = g.x.copy()
        x[:,120] = 0
        x[1,120] = -1228
        self.assertEqual(impact([x,g.x],q,trained),dict(arms=10,changed=3,activation=1,withdrawal=2))
        case = dict(strategy=dict(seed=36101,reason='margin',forced_regret=5),truth=[0,-97],estimate=[-1,0])
        summary = aggregate([case])
        self.assertEqual(summary['missed_loss'],[0,1])
        self.assertEqual(summary['false_alarm'],[1,0])
        with self.assertRaises(ValueError):
            aggregate([case,case])
        with self.assertRaises(ValueError):
            forecast(g,(q,None,430),(trained,None,429),[])

    def test_refuse_split_leakage_missing_labels_and_bad_paths(self):
        parent = model()
        g,h = [fixture(s)[2] for s in (36101,36102)]
        for other in (g,h._replace(seed=35109),h._replace(baseline=1),h._replace(y=g.y+np.nan)):
            with self.assertRaises(ValueError):
                features(parent,[g,other])
        with self.assertRaises(ValueError):
            fit(parent,[g,h],'other')
        good = np.ones((2,len(RAMPS)),dtype=int)
        for bad in (good*128,good.astype(float),good[:1]):
            with self.assertRaises(ValueError):
                attach(parent,bad)
        for w,_,_ in parent:
            w[:] = 1
        with self.assertRaises(ValueError):
            attach(parent,good)