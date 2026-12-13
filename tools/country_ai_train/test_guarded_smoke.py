import unittest
from guarded_smoke import TAX,check_guard,verify_step
from scoring import policy_score


class GuardedTests(unittest.TestCase):
    def test_both_horizons_and_no_other_actions(self):
        w=[25,20,15,15,15,10]
        def trace(i=0,value=0,kind=2):
            y=[0,0,0,0,100,100]+[0]*10
            y=y+y
            y[i]=value
            rows=[[0,-1,-1]+[0]*33,[kind,-1,-1,policy_score(y,w),*y]]
            return '0 1 1 0 guarded;'+';'.join(' '.join(map(str,row)) for row in rows)
        self.assertEqual(check_guard(trace(),w),'guarded')
        for offset in (0,16):
            for k,value in enumerate((-1,1,-1,-1,0,0)):
                with self.assertRaises(ValueError): check_guard(trace(offset+k,value),w)
        for t in (trace(kind=4),trace().replace('guarded','unsupported'), '0 1 0 0 guard_closed'):
            with self.assertRaises(ValueError): check_guard(t,w)

    def test_only_one_positive_step_and_same_country(self):
        a=dict.fromkeys(TAX,500)
        a.update(handle=1,day=30,cash_delta_ema=-2,essentials_q16=65000,food_subsidy_bp=0)
        b=dict(a,day=35,tax_income_bp=600)
        self.assertEqual(verify_step(a,b),100)
        for k,v in [('handle',2),('day',30),(TAX[0],601),(TAX[0],400),(TAX[1],510)]:
            with self.assertRaises(ValueError): verify_step(a,dict(b,**{k:v}))
