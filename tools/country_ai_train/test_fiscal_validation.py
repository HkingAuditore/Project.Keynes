import unittest
from collect import split
from fiscal_freeze import check_fiscal


class FiscalValidationTests(unittest.TestCase):
    def setUp(self):
        seeds=[s for s in range(1090000,1090300) if split(s)=='validation'][:19]
        self.spec=dict(seeds=seeds,day=394,diagnostic_only=True,release_authorized=False,
            calibration=None,stop=40100,fit_dates=[[40101,392],[40102,392]],
            models={n:'a'*64 for n in ('zero','linear','tiny','small','tiny_tight','small_tight','tiny_both','small_both')},
            excluded=[1060002],objective='both',previous='c'*64,training_report='d'*64)

    def test_excludes_previous_and_requires_both_controls(self):
        d=self.spec
        check_fiscal(d)
        for key,value in [('excluded',d['seeds'][:1]),('excluded',[]),('objective','tax'),
                           ('calibration',0),('models',dict(d['models'],extra='a'*64)),
                           ('models',{k:v for k,v in d['models'].items() if k!='tiny_tight'}),
                           ('models',dict(d['models'],tiny_both='bad')),('release_authorized',True)]:
            with self.assertRaises(ValueError): check_fiscal(dict(d,**{key:value}))

    def test_paired_world_losses_and_no_unsupported_substitution(self):
        from fiscal_validation import compare
        def case(s, pick):
            a=[0.,1.,-2.]
            return dict(targets=[[0,-1,-1],[2,-1,-1],[3,-1,-1]],
                        full=dict(seed=s,day=394,baseline=0,actual=a,forced=pick,
                                  forced_gain=a[pick],outside=[1] if s==2 else []))
        left=[case(s,0) for s in (1,2,3)]
        right=[case(s,i) for s,i in [(1,1),(2,2),(3,0)]]
        result=compare(left,right)
        self.assertEqual(result['supported']['worlds'],2)
        self.assertEqual(result['supported']['mean_gain'],.5)
        self.assertAlmostEqual(result['all']['mean_gain'],-1/3)
        self.assertEqual(result['all']['losses'],1)
        self.assertEqual(result,compare(left,right))
        self.assertIsNone(compare(left[1:2],right[1:2])['supported'])
        for bad in (right[:-1],right[::-1],left[:1]*3):
            with self.assertRaises(ValueError): compare(left,bad)
        for k,v in [('outside',[1]),('forced_gain',2.),('actual',[0,2,-2]),('day',400)]:
            changed=dict(right[0],full=dict(right[0]['full'],**{k:v}))
            with self.assertRaises(ValueError): compare(left,[changed,*right[1:]])
