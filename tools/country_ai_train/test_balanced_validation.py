import unittest
from types import SimpleNamespace
from balanced_freeze import final_split
from balanced_validation import calibration, check_protocol


class FrozenTests(unittest.TestCase):
    def test_stop_excluded_across_all_dates(self):
        anchors=[SimpleNamespace(seed=s,day=392) for s in range(40100,40104)]
        extra=[SimpleNamespace(seed=s,day=397) for s in range(40100,40104)]
        training,stopping=final_split(anchors[::-1],extra)
        self.assertEqual(stopping,anchors[:1])
        self.assertEqual(len(training),6)
        self.assertNotIn(40100,[g.seed for g in training])
        for bad in ([],extra+extra,extra+anchors[:1],extra+[SimpleNamespace(seed=40104,day=397)]):
            with self.assertRaises(ValueError): final_split(anchors,bad)

    def test_protocol_requires_validation_worlds_only(self):
        from collect import split
        seeds=[s for s in range(1060000,1060300) if split(s)=='validation'][:19]
        data=dict(seeds=seeds,day=394,diagnostic_only=True,release_authorized=False,calibration=None,
                  models={n:'a'*64 for n in ('zero','linear','tiny','small','tiny_tight','small_tight')},
                  stop=40100,fit_dates=[[40101,392],[40102,393]])
        check_protocol(data)
        for k,v in [('seeds',seeds[:-1]),('seeds',seeds+[40103]),('seeds',seeds[::-1]),
                    ('stop',40101),('models',{}),('calibration',3),('release_authorized',True)]:
            with self.assertRaises(ValueError): check_protocol(dict(data,**{k:v}))

    def test_bound_accounts_for_unselected_and_unsupported_competitors(self):
        rows=[dict(seed=s,baseline=1,actual=[1.,2.,-1.],scores=[0,1,1],outside=[]) for s in range(19)]
        rows[0].update(outside=[2],scores=[0,1,100])
        result=calibration(rows)
        self.assertEqual(result['gap_bound'],102)
        self.assertIsNone(result['supported_gap_bound'])
        self.assertEqual(result['supported'],18)
        for bad in (rows[:-1],rows+[rows[0]],rows[:-1]+[dict(rows[-1],actual=[0,1])],
                    rows[:-1]+[dict(rows[-1],actual=[0,1,float('nan')])]):
            with self.assertRaises(ValueError): calibration(bad)

    def test_vector_registration_rejects_missing_pairs_and_wrong_report(self):
        from batch_vectors import run_corpus
        from balanced_vectors import corpus
        from collect import atomic,digest,split
        from tempfile import TemporaryDirectory
        from pathlib import Path
        for files,rows in [([],[]),([b'a'],['one']),([b'a',b'b'],['one','two'])]:
            with self.assertRaises(ValueError): run_corpus(files,rows,None,None)
        with TemporaryDirectory() as tmp:
            root=Path(tmp)
            seeds=[s for s in range(1060000,1060300) if split(s)=='validation'][:19]
            models={n:'a'*64 for n in ('zero','linear','tiny','small','tiny_tight','small_tight')}
            atomic(root/'protocol.json',dict(seeds=seeds,day=394,diagnostic_only=True,
                   release_authorized=False,calibration=None,models=models,stop=40100,
                   fit_dates=[[40101,392],[40102,393]]))
            sha=digest(root/'protocol.json')
            data=dict(protocol=sha,release_authorized=False,validation_only=True,models=models)
            for k,v in [('protocol','bad'),('release_authorized',True),('models',{}),('validation_only',False)]:
                atomic(root/'report.json',dict(data,**{k:v}))
                with self.assertRaises(ValueError):
                    corpus(root,sha,root,root,digest(root/'report.json'))

    def test_module_against_rules_not_against_hold(self):
        from balanced_validation import module_scores
        row = dict(full=dict(seed=10,day=394,baseline=1,actual=[0.,-2.,3.,4.,8.],scores=[0,5,8,7,2],
                             outside=[]),targets=[[0,-1,-1],[1,-1,-1],[2,-1,-1],[2,-1,-1],[3,-1,-1]])
        result=module_scores([row])
        self.assertEqual(result['tax']['mean_gain'],5)
        self.assertEqual(result['tax']['mean_regret'],1)
        self.assertEqual(result['food']['mean_gain'],0)
        self.assertEqual(result['food']['mean_regret'],10)
        self.assertIsNone(result['research']['mean_gain'])
        self.assertEqual(result['land']['windows'],0)
        self.assertEqual(result['tax']['arms'],2)
        with self.assertRaises(ValueError): module_scores([row,row])
        with self.assertRaises(ValueError): module_scores([dict(row,targets=[])])
