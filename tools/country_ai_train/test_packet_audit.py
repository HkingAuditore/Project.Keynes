import unittest
import numpy as np
from train import HoldRelative,quantize
from packet_audit import check_series


class PacketAuditTests(unittest.TestCase):
    def test_unchanged_world_and_every_candidate_output(self):
        x=np.zeros((2,160),dtype=int)
        x[:,120]=[-100,-90]
        actions=[[i,-1,-1,0,*row] for i,row in enumerate(x)]
        packet=dict(day=4,baseline=1,actions=actions)
        base=dict(day='4',slot='1',handle='11',agenda='develop',personality='builder')
        profile={'builder':[10000]*5}
        w=np.zeros((160,32))
        w[120,6]=1
        model=(HoldRelative(quantize([(w,np.zeros(32))])),np.stack((x.min(0),x.max(0))),5)
        zero=' 0'*32
        hold=';0 -1 -1 0'+zero
        trace='1 1 0 5 margin'+hold+';1 -1 -1 0'+' 0'*6+' 10'+' 0'*25
        def check(records):
            return check_series([packet],[base],records,profile,'SHADOW',model)
        row=dict(base,trace=trace)
        self.assertEqual(check([row])['outputs'],64)
        for bad in ([],[row,row],[dict(row,day='5')],[dict(row,handle='12')],
                    [dict(row,trace=trace.replace(' 10',' 9'))],
                    [dict(row,trace=trace.replace(hold,hold[:-1]+'1'))],
                    [dict(row,trace=trace.replace(';1 -1',';1 12'))]):
            with self.assertRaises(ValueError):
                check(bad)