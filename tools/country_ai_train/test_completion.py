import unittest
from completion_data import verify_rows
from completion_plan import choose, windows
from survey import packets


def timeline():
    x=[0]*160
    for flag in (103,112,116,117):
        x[flag]=4096
    tax=x.copy()
    tax[122]=41
    research=x.copy()
    research[121]=200
    actions=[[0,-1,-1,0,*x],[2,-1,-1,0,*tax],[4,-1,-1,0,*research]]
    trace='0 0 0 0 survey3;'+';'.join(' '.join(map(str,a)) for a in actions)
    rows=[dict(day=1,slot=s,handle=s,commands_rejected=0,population=0,completed=0,trace='') for s in (1,2,3)]
    for day in range(2,93):
        slot=(-day)%5
        if slot in (1,2,3):
            rows.append(dict(day=day,handle=slot,slot=slot,population=40,commands_rejected=0,
                             completed=int(day>=32),trace=trace))
    return rows


class CompletionTests(unittest.TestCase):
    def test_future_reference_never_enters_packet(self):
        rows=timeline()
        frozen=packets(940,92,rows)
        def scan(seed=940,exclude=()):
            return windows(seed,92,rows,frozen,exclude)
        self.assertEqual(scan()[0]['horizon'],30)
        self.assertFalse(scan(exclude={(940,2)}))
        for seed in (945,947):
            with self.assertRaises(ValueError):
                scan(seed)
        end=rows[-1]
        end['completed']=0
        with self.assertRaisesRegex(ValueError,'decreased'):
            scan()
        end['completed']=-1
        self.assertFalse(scan())
        end['completed']=1
        next(r for r in rows if r['day']==32)['completed']=0
        self.assertEqual(scan()[0]['horizon'],90)
        self.assertEqual(frozen,packets(940,92,rows))
        end['trace']=end['trace'].replace(' 41 ',' 42 ')
        with self.assertRaisesRegex(ValueError,'differs'):
            scan()

    def test_no_partial_window_or_repeat_world(self):
        options=[dict(seed=s,day=d,arms=5,stock=stock,horizon=h) for s,d,stock,h in
                 [(940,2,False,30),(940,3,True,90),(941,2,False,90),(942,2,True,90)]]
        with self.assertRaises(ValueError):
            choose(options,5)
        selected=choose(options,17)
        self.assertEqual(selected,choose(options[::-1],17))
        self.assertEqual(selected['planned_processes'],12)
        self.assertEqual([r['seed'] for r in selected['selected']],[940,942])
        self.assertEqual(len(choose(options,100)['selected']),3)

    def test_restored_rules_must_match_all_three_dates(self):
        rows=timeline()
        packet=packets(940,92,rows)[0]
        series=[r for r in rows if r['day'] in (2,32,92)]
        arm=[dict(r,trace='') for r in series]
        group=dict(packet,arms=[arm,arm,arm])
        self.assertEqual(verify_rows(group,packet,series),[[0,0]]*3)
        for i in range(3):
            altered=series.copy()
            altered[i]=dict(series[i],population=41)
            with self.assertRaisesRegex(ValueError,'differs'):
                verify_rows(group,packet,altered)
        with self.assertRaises(ValueError):
            verify_rows(group,packet,series[:2])
        with self.assertRaises(ValueError):
            verify_rows(dict(group,seed=947),dict(packet,seed=947),series)
