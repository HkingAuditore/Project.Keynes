import unittest
from collect import split
from progress_panel import first,eligible,THRESHOLD,Q


def actions(progress):
    state = [0]*160
    state[73] = 1024
    state[82] = progress
    for i in (103,112,116,117):
        state[i] = Q
    move = state.copy()
    move[131],move[137],move[144],move[159] = Q,512,3072,Q
    return [[0,-1,-1,0,*state],[4,10,-1,0,*move]]


def history():
    result = []
    for day,slot in ((1,1),(1,2),(1,3),(2,3),(3,2),(4,1)):
        trace = ''
        if day>1:
            a = actions(THRESHOLD+day-3)
            trace = '0 0 0 0 survey3;'+ ';'.join(' '.join(map(str,r)) for r in a)
        result.append(dict(day=day,slot=slot,handle=slot+10,population=40,trace=trace,commands_rejected=0))
    return result


class ProgressTests(unittest.TestCase):
    def test_threshold_and_operation(self):
        self.assertTrue(eligible(actions(THRESHOLD),0))
        self.assertFalse(eligible(actions(THRESHOLD-1),0))
        self.assertFalse(eligible(actions(Q),1))
        for op in (0,Q//2):
            a = actions(Q)
            a[1][163] = op
            self.assertFalse(eligible(a,0))
        with self.assertRaises(ValueError):
            eligible(actions(Q+1),0)

    def test_first_hit_independent_of_later_outcomes(self):
        r = history()
        selected = first(891003,5,r)
        self.assertEqual(selected['day'],3)
        r[-1].update(completed=999,progress=10000000,population=999)
        self.assertEqual(first(891003,5,r),selected)
        for row in r[3:]:
            row['trace'] = r[3]['trace']
        self.assertIsNone(first(891003,5,r))

    def test_refuse_wrong_split_gaps_and_rejection(self):
        for part in ('train','test'):
            with self.assertRaises(ValueError):
                first(next(i for i in range(1,200) if split(i)==part),5,history())
        r = history()
        for bad in (r[:-1],r+r[-1:],r[::-1]):
            with self.assertRaises(ValueError):
                first(891003,5,bad)
        r[3]['commands_rejected'] = 1
        with self.assertRaises(ValueError):
            first(891003,5,r)
    def test_only_current_and_previous_observations_select_the_window(self):
        r = history()
        r[3]['trace'],r[4]['trace'] = r[4]['trace'],r[3]['trace']
        self.assertEqual(first(891003,5,r)['day'],2)
        r[3]['handle'] += 1
        with self.assertRaises(ValueError):
            first(891003,5,r)

    def test_reject_intervention_and_endpoint_drift(self):
        from progress_audit import verify_reference
        p = first(891003,5,history())
        window = [dict(day=d,cash=3,trace='') for d in (3,33,93)]
        g = dict(p,window=window)
        rows = [dict(r,trace='survey') for r in window]
        self.assertEqual(verify_reference(p,g,rows,100),[3,33,93])
        for bad in (dict(g,actions=p['actions'][::-1]),dict(g,seed=891005),dict(g,baseline=1),
                    dict(g,window=window[:2])):
            with self.assertRaises(ValueError):
                verify_reference(p,bad,rows,100)
        for bad in (rows[:-1],rows[::-1],rows+[rows[0]],rows[:2]+[dict(rows[2],cash=2)]):
            with self.assertRaises(ValueError):
                verify_reference(p,g,bad,100)

    def test_reject_scripted_player_input(self):
        from progress_panel import read
        from tempfile import TemporaryDirectory
        from pathlib import Path
        import json
        with TemporaryDirectory() as t:
            p = Path(t)/'survey.log'
            text = ''.join('AI_SURVEY='+json.dumps(r)+'\n' for r in history())+'2 checks, 0 failures'
            p.write_text(text)
            self.assertEqual(read(p.parent,891003,5)['day'],3)
            for bad in ('SCRIPT ERROR:', 'SOAK_FAMILY day=2'):
                p.write_text(bad+'\n'+text)
                with self.assertRaises(ValueError):
                    read(p.parent,891003,5)
