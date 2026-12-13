import unittest
from producer import analyze, summarize
from test_completion import timeline


def fixture():
    history=timeline()
    data=[]
    for day in range(2,93):
        for handle in range(1,4):
            rows=[]
            if handle==3 and day>=6:
                rows=[dict(id='school',units=int(day>=7),suspended_units=0,pending_units=int(day==6),
                           ready=7 if day==6 else None,jobs_filled=int(day>=7),jobs_required=int(day>=7),
                           output_per_day=1700 if day>=8 else 0)]
            data.append(dict(day=day,economy_day=day,handle=handle,cells=[handle+4],generation=day+1,
                             period=30,investment_start=day//30*30,rows=rows))
    return history,data


class ProducerTests(unittest.TestCase):
    def test_only_previous_commit_can_predict_current_choice(self):
        history,data=fixture()
        result=analyze(940,92,history,data)
        self.assertEqual(result['countries'][2]['first_pending'],6)
        self.assertEqual(result['countries'][2]['first_active'],7)
        self.assertEqual(result['countries'][2]['first_output'],8)
        self.assertTrue(result['countries'][2]['ordinary_phase'])
        row=next(w for w in result['choices'] if w['day']==7)
        self.assertEqual((row['lead'],row['pending'],row['active'],row['first_output_days']),(0,1,0,1))
        self.assertNotIn('cells',row)
        self.assertFalse(any(w['day']==2 or w['day']>82 for w in result['choices']))
        self.assertGreater(summarize([result])['due']['no_output'],0)

    def test_refuse_incomplete_wrong_country_and_wrong_date(self):
        history,data=fixture()
        for bad in (data[1:],data+[data[-1]],data[::-1]):
            with self.assertRaises(ValueError):
                analyze(940,92,history,bad)
        for field,value in [('day',3),('economy_day',3),('generation',0),('handle',2),('period',0),
                            ('cells',[5,5]),('investment_start',3),('cells',[-1])]:
            with self.assertRaises(ValueError):
                analyze(940,92,history,[dict(data[0],**{field:value})]+data[1:])
        for field,value in [('pending_units',0),('ready',None),('jobs_filled',-1),('units',-1)]:
            history,data=fixture()
            data[14]['rows'][0][field]=value
            with self.assertRaises(ValueError):
                analyze(940,92,history,data)
        with self.assertRaises(ValueError):
            analyze(945,92,history,data)