import unittest
import numpy as np
from lane_plan import added
from lane_audit import weight_delta
from research import measure
from train import Group


def fixture():
    a,b = [6667,3333,0,0],[5001,4999,0,0]
    x = [0]*160
    x[37] = x[116] = x[117] = 4096
    x[71:73] = [512,512]
    x[75:79] = [v*4096//10000 for v in a]
    y = x.copy()
    y[125:129] = [v*4096//10000 for v in b]
    return x,y,dict(domain_weights_bp=a),dict(domain_weights_bp=b)


class AllocationTests(unittest.TestCase):
    def test_no_old_candidate_may_disappear(self):
        x,y,_,_ = fixture()
        actions = [[0,-1,-1,0,*x],[3,-1,-1,0,*x]]
        old = dict(seed=39000,day=133,actions=actions,baseline=0)
        new = dict(old,actions=actions+[[4,-1,-1,0,*y]])
        self.assertIsNone(added(old,old))
        self.assertEqual(added(old,new),2)
        for bad in (dict(new,actions=new['actions'][::-1]),dict(new,baseline=1),dict(new,day=134)):
            with self.assertRaises(ValueError):
                added(old,bad)
        for i in (1,2,4,124,125,129,141):
            new['actions'][2][i] += 100
            with self.assertRaises(ValueError):
                added(old,new)
            new['actions'][2][i] -= 100

    def test_published_delta(self):
        _,y,a,b = fixture()
        self.assertEqual(weight_delta(a,b,y),dict(delta_bp=[-1666,1666,0,0],recipient=1))
        for v in ([5001,4998,0,0],[4900,5100,0,0],[5001,4998,1,0],[6667,3333,0,0]):
            y[125:129] = [x*4096//10000 for x in v]
            with self.assertRaises(ValueError):
                weight_delta(a,dict(domain_weights_bp=v),y)
        with self.assertRaises(ValueError):
            weight_delta(a,b,y)

    def test_follow_same_target_without_subtracting_completed_progress(self):
        from lane_audit import head_path
        row = dict(heads=[1],day=20,technology_states=[3,3],technology_progress=[0,17])
        changed = dict(row,technology_progress=[0,22])
        done = dict(row,heads=[0],technology_states=[3,5],technology_progress=[1,0])
        out = head_path([row,row],[changed,done],0)
        self.assertEqual(out['observations'][0]['queued_progress_delta'],5)
        self.assertIsNone(out['observations'][1]['queued_progress_delta'])
        self.assertIsNone(head_path([row],[done],0))

    def test_weights_not_append_or_funding(self):
        x,y,_,_ = fixture()
        g = Group(np.array([x,y]),None,39000,133,0,(0,4))
        r = dict(queued_techs=2,slot=2,research_share_bp=50,progress=0,completed=1,completed_milestones=0)
        self.assertEqual(measure(g,[[r]*3,[r]*3])['alternatives'][0]['operation'],'weights')
        self.assertEqual(measure(g,[[r]*3,[dict(r,research_share_bp=60)]*3])['alternatives'][0]['operation'],'budget')

from lane_head import fit,install,check,PIVOT,OUTPUT,Q
from food_context import FoodContext,infer
from test_factorial import model


def move(seed,day=1):
    x = np.zeros((2,160),dtype=np.int64)
    x[:,82] = 3900
    x[1,[131,137,144,159]] = Q,512,3072,Q
    y = np.zeros((2,32))
    y[1,OUTPUT] = -1
    return Group(x,y,seed,day,0,(0,4))


class MoveTests(unittest.TestCase):
    def test_response_scope(self):
        for name in ('tiny','small'):
            parent = FoodContext(model(name))
            net,info = fit(parent,[move(39000),move(39003)])
            self.assertEqual(info,dict(domain=2,coefficient=-256,worlds=[39000,39003]))
            x = move(39011).x
            self.assertEqual(check(parent,net,x,2),1)
            self.assertEqual(infer(net,x)[1,OUTPUT],-Q)
            x[:,82] = PIVOT
            self.assertEqual(check(parent,net,x,2),0)
            x[:,82] = Q
            x[1,159] = Q//2
            self.assertEqual(check(parent,net,x,2),0)
            x[1,[159,131,130]] = Q,0,Q
            self.assertEqual(check(parent,net,x,2),0)

    def test_world_weight_and_split(self):
        p = FoodContext(model())
        a,b = move(39000),move(39003)
        b.y[1,OUTPUT] = 0
        self.assertEqual(fit(p,[a,b])[1],fit(p,[b,a,move(39000,2)])[1])
        for rows in ([a,b,a],[a,move(39000,2)],[a,b,move(40010)]):
            with self.assertRaises(ValueError):
                fit(p,rows)
        for k in (382,-382,True):
            with self.assertRaises(ValueError):
                install(p,2,k)

    def test_reject_invalid_observations(self):
        p = FoodContext(model())
        for col,value in ((82,Q+1),(81,-1),(130,Q),(159,1),(137,0)):
            g = move(39011)
            g.x[:,col] = value
            with self.subTest(col=col),self.assertRaises(ValueError):
                fit(p,[move(39000),move(39003),g])
        g = move(39011)
        g.y[1,OUTPUT] = np.nan
        with self.assertRaises(ValueError):
            fit(p,[move(39000),move(39003),g])

    def test_metrics_keep_errors_and_exclude_hold(self):
        from lane_train import completion_metrics
        case = dict(completion90=[0,0,-Q,0],predicted90=[0,-Q,0,0],parent90=[0]*4,moves=[1,2])
        result = completion_metrics([case])
        self.assertEqual(result['move'],dict(arms=2,losses=1,predicted_losses=1,false_losses=1,
                         missed_losses=1,mae_q12=Q,parent_mae_q12=Q/2))
        self.assertEqual(result['other']['arms'],1)
        for bad in ([0,0,-Q],[0,np.nan,-Q,0]):
            with self.assertRaises(ValueError):
                completion_metrics([dict(case,completion90=bad)])

    def test_frozen_validation_identity(self):
        from pathlib import Path
        from tempfile import TemporaryDirectory
        from lane_validation import locked
        from collect import atomic,digest
        with TemporaryDirectory() as t:
            d = Path(t)
            p = d/'validation.json'
            hashes = {}
            for key in ('linear','tiny','small'):
                file = d/(key+'.pkml')
                file.write_text(key)
                hashes[key] = digest(file)
            atomic(d/'report.json',dict(groups={'39000-803':'proof'},release_authorized=False,
                revision='a',models={k:dict(sha=v) for k,v in hashes.items()}))
            spec = dict(models=hashes,release_authorized=False,diagnostic_only=True,
                        training_revision='a',report=digest(d/'report.json'),seeds=[871100],day=803)
            atomic(p,spec)
            sha = digest(p)
            self.assertEqual(locked(p,sha,d)[0],spec)
            for bad in (dict(spec,seeds=[39000]),dict(spec,release_authorized=True),dict(spec,report='')):
                atomic(p,bad)
                for h in (sha,digest(p)):
                    with self.assertRaises(ValueError):
                        locked(p,h,d)
            atomic(p,spec)
            file.write_text('different')
            with self.assertRaises(ValueError):
                locked(p,sha,d)
