import unittest
import numpy as np
from channels import action_routes, channel_masks, summarize_routes
from train import DIMS, fit, quantize, HoldRelative, infer, Q


class ChannelTests(unittest.TestCase):
    def setUp(self):
        self.x = np.zeros((7,160))
        self.x[1,138] = 1
        self.x[2,[138,129]] = 1
        self.x[3,129] = 1
        self.x[5,120] = -.3
        self.x[6,122] = .01
        self.y = np.zeros((7,32))
        self.y[[1,2],15] = 1
        self.y[5,12] = 1
        self.y[6,4] = .1
        self.mask = np.ones_like(self.y,dtype=bool)
        self.mask[3,12] = False
        self.y[3,12] = np.nan
        self.anchor = np.array([0,0,0,0,4,4,4])
        self.ref = np.array([1,1,1,1,4,4,4])

    def routes(self):
        return action_routes(self.x,self.y,self.mask,self.anchor)

    def test_joint_change_not_counted_as_isolated_effect(self):
        # An inherited land choice changes expeditions, but changing just the
        # research target does not. Food may still affect a real tech outcome.
        routes,counts = self.routes()
        np.testing.assert_array_equal(routes[:,15],[False,False,False,True])
        np.testing.assert_array_equal(routes[:,12],[True,False,False,False])
        np.testing.assert_array_equal(routes[:,4],[False,True,False,False])
        self.assertFalse(routes[:,28].any())
        self.assertEqual(counts[:,15].sum(),4)
        self.x[1,129]=1
        self.x[3,129]=0
        routes,_ = self.routes()
        np.testing.assert_array_equal(routes[:,15],[False,False,True,True])

    def test_no_cross_window_differences_or_masked_routes(self):
        self.y[4:,10] = 10
        self.y[2,28] = 1
        self.mask[2,28] = False
        routes,_ = self.routes()
        self.assertFalse(routes[:,[10,28]].any())
        self.x[1,138]=0
        routes,counts = self.routes()
        self.assertEqual(counts[0,15],1)
        self.assertEqual(summarize_routes(routes,counts)['indistinguishable_pairs'][15],1)
        self.x[2,4]=1
        with self.assertRaises(ValueError):
            self.routes()

    def test_refuse_invalid_evidence(self):
        for anchor in ([1,1,1,1,4,4,4],[0,0,0,0,5,5,5],[0,0,0,0,4,4,6],[-1]*7):
            with self.assertRaises(ValueError):
                action_routes(self.x,self.y,self.mask,np.array(anchor))
        for x,y,m in [(self.x[:-1],self.y,self.mask),(self.x,self.y,self.mask.astype(int)),
                      (self.x,self.y,np.ones_like(self.mask)),(self.x+np.inf,self.y,self.mask)]:
            with self.assertRaises(ValueError):
                action_routes(x,y,m,self.anchor)

    def test_distinct_worlds_not_pairs(self):
        from train import Group
        from channel_evidence import evidence
        def group(seed,day):
            return Group(self.x[:4],self.y[:4],seed,day,0,(0,5,5,4),
                         ((0,-1,-1),(5,-1,1),(5,8,1),(4,8,-1)))
        groups=[group(940,1),group(940,2),group(941,1)]
        report=evidence(groups)
        self.assertEqual(report['land']['changed_windows'],3)
        self.assertEqual(report['land']['changed_pairs'],6)
        self.assertEqual(report['land']['changed_seeds'],[940,941])
        self.assertEqual(report['land']['worlds_by_output'][15],2)
        self.assertEqual(report['research']['changed_seeds'],[])
        self.assertEqual(report['research']['observed_pairs'],6)
        self.assertEqual(report['research']['observed_worlds_by_output'][12],2)
        self.mask[:4,12]=False
        self.y[:4,12]=np.nan
        self.assertEqual(evidence(groups)['research']['observed_worlds_by_output'][12],0)
        self.assertEqual(evidence(groups)['research']['worlds_by_output'][12],0)
        for bad in ([],groups*2,[group(945,1)]):
            with self.assertRaises(ValueError):
                evidence(bad)

    def test_factored_requires_strict_validation_win(self):
        from train import select_mlp
        from unittest.mock import patch
        x=np.zeros((2,160))
        x[1,120]=1
        y=np.zeros((2,32))
        y[1,0]=1
        t=x,y,np.ones_like(y,bool)
        ref=np.zeros(2,int)
        for gains,winner in [((0,0,0,1),'factored'),((0,0,1,1),'contrast'),((1,1,1,1),'hold')]:
            models=[[(gain*np.eye(160,32,k=-120),np.zeros(32))] for gain in gains]
            with patch('train.fit',side_effect=models) as call:
                q,result=select_mlp(DIMS['tiny'],t,t,ref,ref,factored=True)
                self.assertTrue(call.call_args.kwargs['factored'])
                self.assertEqual(result['selected'],winner)
                self.assertEqual(isinstance(q,HoldRelative),winner!='hold')

    def test_move_challenger_cannot_replace_validation_winner_on_tie(self):
        from train import select_mlp
        from unittest.mock import patch
        x=np.zeros((2,160))
        x[1,129]=1
        y=np.zeros((2,32))
        y[1,12]=-1
        t=x,y,np.ones_like(y,bool)
        ref=np.zeros(2,int)
        for gains,winner in [((0,0,0,0,1),'move_paths'),((0,0,0,1,1),'factored')]:
            models=[[(-gain*np.eye(160,32,k=-117),np.zeros(32))] for gain in gains]
            with patch('train.fit',side_effect=models) as call:
                q,result=select_mlp(DIMS['tiny'],t,t,ref,ref,move_paths=True)
                self.assertTrue(call.call_args.kwargs['move_paths'])
                self.assertEqual(result['selected'],winner)
                self.assertIsInstance(q,HoldRelative)

    def test_other_target_alias_is_not_single_instrument_evidence(self):
        from train import Group
        from channel_evidence import evidence
        group=Group(self.x[:2],self.y[:2],940,1,0,(0,5),((0,-1,-1),(5,8,1)))
        self.assertEqual(evidence([group])['land']['observed_pairs'],0)

    def test_queue_initializer_separates_four_domains_only_on_move(self):
        from channels import initialize_moves
        from train import forward
        for dims in DIMS.values():
            weights=[(np.zeros((a,b)),np.zeros(b)) for a,b in zip(dims,dims[1:])]
            masks=channel_masks(dims,np.ones((4,32),bool))
            indices=initialize_moves(weights,masks)
            x=np.zeros((12,160))
            x[:,129:133]=np.tile(np.eye(4),(3,1))
            x[:,159]=np.repeat([0,.5,1],4)
            hidden=forward(weights,x)[-2][:,indices]
            np.testing.assert_array_equal(hidden[:8],np.zeros((8,4)))
            np.testing.assert_array_equal(hidden[8:],4*np.eye(4))
            for (w,_),mask in zip(weights,masks):
                self.assertFalse(w[~mask].any())
            t=self.x,np.nan_to_num(self.y),self.mask
            with self.assertRaises(ValueError):
                fit(dims,t,t,train_ref=self.ref,val_ref=self.ref,contrast=True,move_paths=True)

    def test_invalid_channel_graph(self):
        for dims,routes in (((160,4,32),np.zeros((4,32),bool)),(DIMS['tiny'],np.ones((4,31),bool))):
            with self.assertRaises(ValueError):
                channel_masks(dims,routes)
        t=self.x,self.y,self.mask
        with self.assertRaises(ValueError):
            fit(DIMS['tiny'],t,t,train_ref=self.ref,val_ref=self.ref,factored=True)

    def test_forbidden_paths_stay_zero_after_optimization_and_int8(self):
        t=self.x,np.nan_to_num(self.y),self.mask
        routes,_=self.routes()
        for dims in DIMS.values():
            layers=fit(dims,t,t,train_ref=self.ref,val_ref=self.ref,contrast=True,robust=True,factored=True)
            q=HoldRelative(quantize(layers))
            for (w,b,s),allowed in zip(q,channel_masks(dims,routes)):
                self.assertFalse(w.T[~allowed].any())
            y=infer(q,self.x*Q,self.ref)
            self.assertEqual(y[1,15],y[2,15])
            self.assertEqual(y[3,15],0)
            self.assertEqual(y[5,15],0)
            self.assertEqual(y[6,12],0)
            self.assertTrue(y[:,12].any())
            self.assertFalse(y[:,28].any())