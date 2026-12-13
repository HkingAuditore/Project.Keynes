import unittest
from head_audit import match,compare


class HeadTests(unittest.TestCase):
    def test_head_is_from_last_day_and_matches_state(self):
        row=dict(head=37,cost=0,length=2,weight=10000,progress=0)
        x=[0]*160
        x[71]=1024
        x[75]=x[117]=4096
        sample=dict(day=12,handle=7,heads=[row,None,None,None])
        self.assertEqual(match(sample,13,7,x),[0])
        for bad in [dict(sample,day=13),dict(sample,handle=6),dict(sample,heads=[row]*4),
                    *[dict(sample,heads=[dict(row,**change),None,None,None])
                      for change in (dict(cost=-1),dict(progress=1),dict(length=1),dict(weight=1))]]:
            with self.assertRaises(ValueError):
                match(bad,13,7,x)

    def test_explain_only_guarded_changes(self):
        hold=[0,-1,-1,0]+[0]*160
        move=[4,5,-1,0]+[0]*160
        move[148]=1024
        move[-1]=4096
        other=move.copy();other[148]=2048;other[1]=6
        self.assertEqual(compare([hold,move,other],[hold,other],[0]),([1],0))
        for changed in ([hold,move,other],[hold],[hold,move],[hold,other,move]):
            with self.assertRaises(ValueError):
                compare([hold,move,other],changed,[0])