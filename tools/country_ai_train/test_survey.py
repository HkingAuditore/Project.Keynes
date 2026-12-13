import tempfile
import unittest
from pathlib import Path
import numpy as np
from collect import atomic, digest, parse_trace, parse_survey, planned_jobs
from benchmark import decision_gaps, check_trace
from audit_survey import check_training_bounds
from risk import unseen_effects
from train import Group
from sample_plan import schedule
from survey import packets


def packet(day,value,seed=940):
    features=[0]*160
    features[0]=value
    features[103]=features[112]=4096
    change=features.copy()
    change[120]=-1228
    return dict(feature_schema=3,seed=seed,day=day,baseline=0,actions=[[0,-1,-1,0,*features],[3,-1,-1,0,*change]])


class SurveyTests(unittest.TestCase):
    def test_observation_is_not_an_intervention(self):
        block=';'.join(' '.join(map(str,row)) for row in packet(2,5)['actions'])
        trace='0 0 0 0 survey3;'+block
        rows=[dict(day=d,slot=s,handle=s,commands_rejected=0,population=40,trace='' if d==1 else trace)
              for d,s in [(1,1),(1,2),(1,3),(2,3),(3,2),(4,1)]]
        self.assertEqual(packets(940,5,rows)[0],packet(2,5))
        for seed,records in [(945,rows),(947,rows),(940,rows[:-1]),(940,rows+[rows[3]]),
                             (940,rows[:-1]+[dict(rows[-1],commands_rejected=1)]),
                             (940,rows[:-1]+[dict(rows[-1],handle=99)])]:
            with self.assertRaises(ValueError):
                packets(seed,5,records)
        with self.assertRaises(ValueError):
            parse_trace(trace)
        for bad in (trace.replace('survey3','survey2'),trace.replace('survey3','branch3'),trace.replace('0 0 0 0','0 1 0 0')):
            with self.assertRaises(ValueError):
                parse_survey(bad)

    def test_vector_export_rebuilds_packet_boundaries_from_survey(self):
        import json
        from packet_vectors import trajectory_inputs
        trace='0 0 0 0 survey3;'+';'.join(' '.join(map(str,r)) for r in packet(2,5)['actions'])
        rows=[dict(day=d,slot=s,handle=s,commands_rejected=0,population=40,trace='' if d==1 else trace)
              for d,s in [(1,1),(1,2),(1,3),(2,3),(3,2),(4,1)]]
        data=dict(seeds=[940],days=5,packets=packets(940,5,rows))
        with tempfile.TemporaryDirectory() as folder:
            path=Path(folder)/'survey.json'
            log=path.parent/'940'/'survey.log'
            log.parent.mkdir()
            text=''.join('AI_SURVEY='+json.dumps(row)+'\n' for row in rows)+'6 checks, 0 failures\n'
            log.write_text(text)
            atomic(path,data)
            x,meta=trajectory_inputs(path)
            self.assertEqual([a.shape for a in x],[(2,160)]*3)
            self.assertEqual(meta['survey_sha256'],digest(path))
            self.assertEqual(meta['logs']['940'],digest(log))
            for bad in (dict(data,seeds=[940,940]),dict(data,packets=data['packets'][:-1]),
                        dict(data,seeds=[]),dict(data,days=7)):
                atomic(path,bad)
                with self.assertRaises(ValueError):
                    trajectory_inputs(path)
            atomic(path,data)
            log.write_text(text+'SCRIPT ERROR: failed')
            with self.assertRaises(ValueError):
                trajectory_inputs(path)

    def test_schedule_uses_only_training_inputs(self):
        data=[packet(2,1),packet(3,2),packet(4,3)]
        ref=np.zeros((2,160))
        result=schedule(data,9,ref)
        self.assertEqual(result['selected'],schedule(data[::-1],9,ref+1)['selected'])
        self.assertEqual(result['projected_unselected_choices']['supported'],1)
        self.assertEqual(result['planned_processes'],6)
        self.assertEqual(schedule(data,5,ref)['planned_processes'],3)
        for bad in ([dict(data[0],feature_schema=2)],data+[data[0]],data+[packet(3,2,945)],data+[packet(2,2,947)],[],
                    [dict(data[0],actions=data[0]['actions'][:1])]):
            with self.assertRaises(ValueError):
                schedule(bad,9,ref)

    def test_rare_effect_discovery_excludes_test_labels(self):
        y=np.zeros((2,32)); y[:,10]=np.nan; y[1,1]=0.1
        train=Group(None,y,940,34,0,(0,4))
        val=train._replace(y=y.copy(),seed=945)
        val.y[1,28]=-1
        self.assertEqual(unseen_effects([train],[val]),[dict(seed=945,day=34,arm=1,kind=4,
                         horizon=90,label='completed',effect=-1.0,train_observed=2)])
        with self.assertRaises(ValueError):
            unseen_effects([train],[val._replace(seed=947)])

    def test_supported_choices_and_strict_margin(self):
        hold=';0 -1 -1 0'+' 0'*32
        alt=';3 -1 -1 5'+' 0'*32
        rows=['0 0 0 0 startup','0 0 0 2 margin'+hold,'0 0 1 2 unsupported'+hold+alt,
              '0 0 1 5 margin'+hold+alt,'0 0 1 4 shadow'+hold+alt]
        checked=[(check_trace(t,'SHADOW'),t) for t in rows]
        self.assertIsNone(decision_gaps(checked[:3])['peak_q12'])
        self.assertEqual(decision_gaps(checked),dict(supported_choices=2,positive=2,above_margin=1,
                                                      peak_q12=5,median_q12=5.0))

    def test_materialized_ranges_are_training_only(self):
        item=packet(2,1)
        jobs={(940,2):item}
        x=np.array([a[4:] for a in item['actions']])
        group=Group(x,None,940,2,0,(0,3),tuple(tuple(a[:3]) for a in item['actions']))
        exact=np.stack([x.min(0),x.max(0)])
        bounds={k:exact for k in ('linear','tiny','small')}
        np.testing.assert_array_equal(check_training_bounds(jobs,[group],bounds),exact)
        for groups in ([],[group,group],[group._replace(x=x+1)],[group._replace(baseline=1)]):
            with self.assertRaises(ValueError):
                check_training_bounds(jobs,groups,bounds)
        wider=exact.copy()
        wider[1,0]+=1
        with self.assertRaisesRegex(ValueError,'exact training range'):
            check_training_bounds(jobs,[group],dict(bounds,tiny=wider))

    def test_plan_refuses_drift(self):
        with tempfile.TemporaryDirectory() as tmp:
            source,plan=Path(tmp)/'survey.json',Path(tmp)/'plan.json'
            data=[packet(2,1)]
            atomic(source,dict(build='a',packets=data))
            spec=dict(build='a',survey_sha256=digest(source),**schedule(data,3,np.zeros((2,160))))
            atomic(plan,spec)
            self.assertEqual(planned_jobs(plan,source,'a'),{(940,2):data[0]})
            for change in (dict(process_budget=2),dict(planned_processes=2),dict(survey_sha256='bad'),
                           dict(build='b'),dict(selected=spec['selected']*2),dict(selected=[]),
                           dict(selected=[dict(seed=940,day=2,arms=3)])):
                atomic(plan,{**spec,**change})
                with self.assertRaises(ValueError):
                    planned_jobs(plan,source,'a')
