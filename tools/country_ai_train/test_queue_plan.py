import unittest
from queue_plan import opportunities, choose
from test_completion import timeline
from survey import packets


class QueuePlanTests(unittest.TestCase):
    def test_only_before_completion_with_different_moves(self):
        rows=timeline()
        x=[0]*160
        x[103]=x[112]=x[116]=x[117]=4096
        x[71]=x[72]=1024
        actions=[[0,-1,-1,0,*x]]
        for i in (0,1):
            a=x.copy()
            a[129+i]=a[159]=4096
            a[137]=512
            a[144]=1024*(1+i)
            actions.append([4,8+i,-1,0,*a])
        rows[3]['trace']='0 0 0 0 survey3;'+';'.join(' '.join(map(str,a)) for a in actions)
        scan=packets(940,92,rows)
        def options():
            return opportunities(940,92,rows,scan)
        self.assertEqual(options(),[dict(seed=940,day=2,arms=3,domains=2,lead=30)])
        rows[-1]['completed']=0
        with self.assertRaises(ValueError):
            options()
        for r in rows:
            r['completed']=0
        self.assertEqual(options(),[])
        anchors=[dict(scan[0],day=7)]
        controls=opportunities(940,92,rows,scan,anchors)
        self.assertEqual(controls,[dict(seed=940,day=2,arms=3,domains=2,lead=5)])
        self.assertFalse(opportunities(940,92,rows,scan,[dict(scan[0],day=3,actions=[])]))
        self.assertFalse(opportunities(940,92,rows,scan,[scan[0]]))
        rows[-1]['completed']=1
        self.assertFalse(opportunities(940,92,rows,scan,anchors))
        self.assertEqual(options(),[])
        rows[3]['trace']=rows[3]['trace'].replace('4 9 -1','4 8 -1')
        with self.assertRaises(ValueError):
            options()

    def test_controls_only_extend_registered_events(self):
        from queue_plan import verify_parent
        previous={'a':'a'}
        manifest=dict(plan_sha256='event',original=previous,added={'b':'b'},release_authorized=False)
        current={'a':'a','b':'b'}
        verify_parent(previous,current,manifest,'event')
        for bad in (dict(manifest,added={}),dict(manifest,plan_sha256='other'),
                    dict(manifest,added={'a':'a','b':'b'}),dict(manifest,release_authorized=True),
                    dict(manifest,original={}),dict(manifest,added={'b':'changed'})):
            with self.assertRaises(ValueError):
                verify_parent(previous,current,bad,'event')

    def test_process_budget_and_world_balance(self):
        options=[dict(seed=s,day=d,lead=lead,domains=n,arms=5) for s,d,lead,n in
                 [(940,2,10,1),(940,12,15,2),(941,8,10,2),(941,3,20,2)]]
        expected=choose(options,12)
        self.assertEqual([o['day'] for o in expected['selected']],[8,12])
        self.assertEqual(choose(options[::-1],12),expected)
        self.assertEqual(choose(options,11)['planned_processes'],6)
        with self.assertRaises(ValueError):
            choose(options,5)