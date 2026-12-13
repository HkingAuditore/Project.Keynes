import unittest
import numpy as np
from diverse_windows import choose


class DiverseTests(unittest.TestCase):
    def test_no_probe_world_can_affect_selection(self):
        seeds=[1100000,1100001,1100004,1100006,1100008,1100009,1100010,1100013,1100014,1100015,1100017,1100019]
        def packet(seed,day,v):
            arms=[[k,-1,-1,0,v]+[0]*159 for k in (0,2,3,4)]
            return dict(seed=seed,day=day,actions=arms)
        rows=[packet(s,d,v) for s in seeds for d,v in ((392,1),(393,5),(394,2),(472,100))]
        bounds=np.zeros((2,160),dtype=int)
        result=choose(seeds,560,rows,bounds)
        self.assertEqual(len(result['selected']),8)
        self.assertEqual({r['seed'] for r in result['selected']},set(seeds[:8]))
        self.assertEqual(result['selected'][0]['day'],393)
        self.assertEqual(result['supported_after'],24)
        for r in rows[-12:]:
            for a in r['actions']: a[4]=-2000
        self.assertEqual(result,choose(seeds,560,rows[::-1],bounds))
        for bad in (rows[4:],rows+rows[:1],rows+[packet(945,394,2)]):
            with self.assertRaises(ValueError): choose(seeds,560,bad,bounds)
        with self.assertRaises(ValueError): choose(seeds[::-1],560,rows,bounds)

    def test_envelope_uses_complete_fit_groups_and_never_probes(self):
        from types import SimpleNamespace
        from diverse_fit import extend,coverage
        def group(seed,value):
            return SimpleNamespace(seed=seed,day=393,x=np.full((2,160),value,dtype=int))
        old=[group(40101,1),group(40102,2)]
        extra=[group(1100000,3),group(1100001,5)]
        probes=[1100014,1100015,1100017,1100019]
        plan=dict(probes=probes,selected=[dict(seed=g.seed,day=g.day) for g in extra])
        full=extend(old,40100,extra,plan)
        self.assertEqual(len(full),4)
        for bad in (extra[:1],extra+extra[:1],extra+[group(1100014,6)],extra+[group(40100,9)]):
            with self.assertRaises(ValueError): extend(old,40100,bad,plan)
        for s in (40100,1100014,945):
            with self.assertRaises(ValueError): extend(old+[group(s,4)],40100,extra,plan)
        packets=[(s,393,group(s,v).x) for s,v in zip(probes,[0,2,4,6])]
        report=coverage(packets,old,full)
        self.assertEqual(report['before']['supported'],1)
        self.assertEqual(report['after']['supported'],2)
        self.assertEqual(report['after']['missing'],320)
        with self.assertRaises(ValueError): coverage(packets,full,old)
        with self.assertRaises(ValueError): coverage(packets+packets[:1],old,full)

    def test_refuse_wrong_model_set_and_mismatched_probe_lengths(self):
        from verify_diverse import corpus
        from collect import atomic,digest
        from tempfile import TemporaryDirectory
        from pathlib import Path
        with TemporaryDirectory() as tmp:
            folder=Path(tmp);file=folder/'report.json'
            data=dict(release_authorized=False,training_only=True,calibration=None,models={},coverage={'probe':{'arms':2}})
            atomic(file,data)
            with self.assertRaises(ValueError): corpus(folder,digest(file))
            for key in ('zero','linear','tiny','small','tiny_tight','small_tight','tiny_both','small_both'):
                model=folder/(key+'.pkml');vec=folder/(key+'.vectors')
                model.write_bytes(b'123');vec.write_bytes(b'x')
                data['models'][key]=dict(sha=digest(model),vectors=digest(vec),bytes=3)
            atomic(file,data)
            with self.assertRaises(ValueError): corpus(folder,digest(file))
            with self.assertRaises(ValueError): corpus(folder,'bad')

    def test_training_fold_omits_every_date_of_held_world(self):
        from types import SimpleNamespace
        from diverse_fit import fold
        def g(s,d): return SimpleNamespace(seed=s,day=d)
        full=[g(40101,392),g(40102,394),g(1100000,393),g(1100000,453),g(1100001,393)]
        self.assertEqual(fold(full,1100000,40100),[full[0],full[1],full[4]])
        for bad in (full+[g(40100,392)],full+[g(945,392)],full+full[:1],full[:2]):
            with self.assertRaises(ValueError): fold(bad,1100000,40100)
