import unittest
from economy_windows import choose


class EconomyWindowsTests(unittest.TestCase):
    def test_objective_matrix_rejects_mismatched_folds_labels_and_controls(self):
        import copy
        from objective_matrix import compare
        from land_network import OBJECTIVES
        from test_land_head import packet
        from land_network import evaluate
        groups = [packet(s) for s in (940,39000,39002,39005)]
        profiles = {(g.seed,g.day):[25,20,15,15,15,10] for g in groups}
        base = evaluate(groups,profiles)
        base.update(evidence='capture',source_sha='manifest',catalog_sha='catalog',tools={'fit':'a'})
        matrix = {o:dict(copy.deepcopy(base),objective=o) for o in OBJECTIVES}
        result = compare(matrix)
        self.assertFalse(result['release_authorized'])
        self.assertEqual(result['objectives']['combined']['tiny']['changes_vs_huber'],0)
        with self.assertRaises(ValueError):
            compare({'huber':base})
        for mutation in ('fold','outcome','control','report','window','authorization','weights'):
            trial = copy.deepcopy(matrix)
            bad = trial['combined']
            entry = bad['models']['tiny']
            if mutation=='fold': bad['folds'][0]['stop']=940
            if mutation=='outcome': entry['cases'][0]['full']['actual'][0]=7
            if mutation=='control': bad['models']['linear']['full']['mae']=1
            if mutation=='report': entry['full']['forced_regret']=-1
            if mutation=='window': entry['cases'].pop()
            if mutation=='authorization': bad['release_authorized']=True
            if mutation=='weights': bad['folds'][0]['models']['linear']['sha']='different'
            with self.assertRaises(ValueError):
                compare(trial)

    def test_incomplete_or_wrong_source_is_never_fit(self):
        from tempfile import TemporaryDirectory
        from pathlib import Path
        from unittest.mock import patch
        from collect import atomic, digest
        from economy_windows import load
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root/'plan.json'
            atomic(path,dict(build='original',revision='original:driver'))
            with self.assertRaises(ValueError):
                load(root,'other',{})
            with patch('economy_windows.register',return_value={'build':'changed'}):
                with self.assertRaises(ValueError):
                    load(root,digest(path),{})
            (root/'branches').mkdir()
            with patch('economy_windows.register',return_value=dict(build='original',revision='original:driver')), \
                    patch('economy_windows.planned_jobs',return_value={(40100,393):{}}):
                with self.assertRaises(ValueError):
                    load(root,digest(path),{})

    def test_mixed_packet_training_is_explicit(self):
        import numpy as np
        from train import Group
        from land_network import train_models, evaluate
        groups = []
        for s in (40100,40101,40102,40103):
            x = np.zeros((4,160),dtype=np.int64)
            x[:,[103,112,116,117]] = 4096
            x[1,122], x[2,120], x[3,121] = 41,-1228,20
            y = np.zeros((4,32))
            y[1,1],y[2,4],y[3,11] = .1,-.1,.2
            kinds = (0,2,3,4)
            groups.append(Group(x,y,s,392,0,kinds,tuple((a,-1,-1) for a in kinds)))
        profiles = {(g.seed,g.day):[25,20,15,15,15,10] for g in groups}
        with self.assertRaises(ValueError):
            evaluate(groups,profiles)
        result = evaluate(groups,profiles,objective='combined',domain='economy')
        self.assertNotIn('land',result['models']['tiny'])
        self.assertEqual(result['models']['tiny']['full']['arms'],16)
        g = groups[0]
        for bad in (g._replace(seed=945),g._replace(kinds=(0,2,2,4)),g._replace(day=1)):
            with self.assertRaises(ValueError):
                train_models([bad,groups[1]],groups[2:3],domain='economy')
        for mode in ('bad','selection','combined'):
            with self.assertRaises(ValueError):
                train_models(groups[:2],groups[2:3],objective=mode,domain='economy',stop_profiles=profiles)

    def test_require_every_world_full_horizon_and_three_policies(self):
        def packet(seed,day,stress):
            actions = [[k,-1,-1,0]+[0]*160 for k in [0,2,3,4]]
            for row in actions:
                row[8] = stress
            return dict(seed=seed,day=day,actions=actions,baseline=0)
        seeds = [40100,40101,40102,40103]
        ps = [packet(s,d,h) for s in seeds for d,h in [(367,35),(369,10),(372,35),(412,90)]]
        selected = choose(seeds,500,ps[::-1])
        self.assertEqual([p['day'] for p in selected],[367,369,367,369])
        for bad in (ps+ps[:1],ps[4:],ps[:1],ps[3::4]):
            with self.assertRaises(ValueError):
                choose(seeds,500,bad)
        for bad in (seeds[::-1],seeds+[945],seeds[:3]):
            with self.assertRaises(ValueError):
                choose(bad,500,ps)
        for p in ps[:4]:
            p['actions'].pop()
        with self.assertRaises(ValueError):
            choose(seeds,500,ps)
