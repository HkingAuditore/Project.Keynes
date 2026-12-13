import unittest
import json
from pathlib import Path
import tempfile
import numpy as np
from continuity import proof
from benchmark import PERF_FILES, perf_identity, check_perf_identity, check_origins, check_trace, check_run, compare_cost
from compare_runs import compare
from research_views import check_view, check_series, compare_views
from research import measure
from risk import axes, explain
from feature_spec import validate_packet, cross_world_coverage
from discover import discover, opportunities
from collect import publish_group, parse_trace, split, target_slot, check_origin, check_reference
from audit import audit, check_lineage, decode, verify
from scoring import preferences, policy_score, weights, AGENDA
from train import select_mlp, rule_indices, paired_gradient, paired_error, effects_vs_rules, fit, Group, observed_errors, DIMS, dataset, encode, infer, quantize, outcomes


class Tests(unittest.TestCase):
    def test_perf_driver_drift(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            scripts = root/'tests/game'
            scripts.mkdir(parents=True)
            for name in PERF_FILES:
                (scripts/name).write_text('original')
            for name in PERF_FILES:
                locked = perf_identity(root)
                check_perf_identity(root, locked)
                (scripts/name).write_text('changed')
                with self.assertRaisesRegex(ValueError, 'driver changed'):
                    check_perf_identity(root, locked)

    def test_equivalence_includes_unselected_predictions(self):
        with tempfile.TemporaryDirectory() as d:
            roots=[Path(d)/side for side in ('old','new')]
            trial=dict(seed=11,preferences={})
            for root in roots:
                for name in ('rules','shadow','linear','tiny','small'):
                    folder=root/'11'/name
                    folder.mkdir(parents=True)
                    trial[name]=dict(model='fixed',records=1,mean_ms=1,p95_ms=1)
                    path=folder/'country_ai_record_test.csv'
                    path.write_text('day,slot,trace\n6,1,prediction\n')
                (root/'paired.json').write_text(json.dumps(dict(days=365,trials=[trial])))
            self.assertEqual(len(compare(*roots)['results']),5)
            report=dict(days=365,trials=[trial],source_sha256='3'*64,
                        native_build='A'*64+':catalog-'+'B'*64,waterfall=False)
            (roots[0]/'paired.json').write_text(json.dumps(report))
            for source in ({},dict(report,source_sha256='f'*64),dict(report,waterfall=True),
                           dict(report,source_sha256=int('3'*64)),dict(report,waterfall=0),
                           dict(report,native_build='bad'),dict(report,native_build='A'*64+':catalog-'+'C'*64)):
                (roots[1]/'paired.json').write_text(json.dumps(dict(dict(days=365,trials=[trial]),**source)))
                with self.assertRaisesRegex(ValueError,'inputs'):
                    compare(*roots)
            other=dict(report,native_build='C'*64+':catalog-'+'B'*64)
            (roots[1]/'paired.json').write_text(json.dumps(other))
            self.assertTrue(compare(*roots)['content_bound'])
            self.assertFalse(compare(*roots)['perf_bound'])
            files = dict.fromkeys(PERF_FILES, 'a'*64)
            for root in roots:
                (root/'paired.json').write_text(json.dumps(dict(report, perf_driver=files)))
            self.assertTrue(compare(*roots)['perf_bound'])
            for invalid in ({}, {'perf_driver':None}, {'perf_driver':{}},
                            {'perf_driver':dict.fromkeys(PERF_FILES, 'b'*64)},
                            {'perf_driver':dict.fromkeys(PERF_FILES, 'a'*63)}):
                (roots[1]/'paired.json').write_text(json.dumps(dict(report, **invalid)))
                with self.assertRaisesRegex(ValueError, 'performance driver'):
                    compare(*roots)
            (roots[0]/'paired.json').write_text(json.dumps(dict(days=365,trials=[trial])))
            (roots[1]/'paired.json').write_text(json.dumps(dict(days=365,trials=[trial])))
            path.write_text('day,slot,trace\n6,1,changed\n')
            with self.assertRaisesRegex(ValueError,'recording mismatch'):
                compare(*roots)
            trial['tiny']['model']='other'
            (roots[1]/'paired.json').write_text(json.dumps(dict(days=365,trials=[trial])))
            with self.assertRaisesRegex(ValueError,'model mismatch'):
                compare(*roots)

    def test_paired_origin_drift(self):
        with tempfile.TemporaryDirectory() as folder:
            d=Path(folder)/'819-32'
            d.mkdir()
            ref=dict(slot=3,day=32,frontier=2,trace='')
            daily=[dict(day=i) for i in range(32,123)]
            window=[ref,dict(ref,day=62),dict(ref,day=122)]
            (d/'group.json').write_text(json.dumps(dict(seed=819,day=32,schema=5,reference=ref,
                                                       window=window,continuity=proof(daily,daily,32))))
            row=dict(slot='3',day='32',frontier='2')
            self.assertEqual(check_origins(d.parent,819,[row]),[32])
            for rows in ([],[row,row],[dict(row,frontier='6')],[row,dict(row,day='62',frontier='3')]):
                with self.assertRaises(ValueError):
                    check_origins(d.parent,819,rows)

    def test_discovery_and_hold_only(self):
        hold = '0 0 0 0 margin;0 -1 -1 0' + ' 0'*32
        records = [dict(day=5-i,slot=i,population=40,territory=1,completed=0,progress=300,trace=hold)
                   for i in (3,2,1)]
        records[0]['trace'] += ';1 -1 10 0'+' 0'*32
        result = opportunities(records)
        self.assertEqual(result['candidate_days'], {'land_target':[2]})
        self.assertEqual(result['countries'][1]['hold_only'], 1)
        research=hold+';4 12 -1 0'+' 0'*32
        timeline=records+[dict(r,day=30+r['day'],trace=research,progress=301 if r['slot']==2 else 300)
                          for r in records]
        self.assertEqual(opportunities(timeline)['research_with_recent_progress'],[33])
        for bad in (records[:1], records+records, records+[dict(records[0],day=8)]):
            with self.assertRaises(ValueError):
                opportunities(bad)
        for seed in (721,722):
            with self.assertRaisesRegex(ValueError,'training worlds'):
                discover(None,None,seed,365)
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            publish_group(path, dict(actions=[0]))
            self.assertTrue((path/'no_choice.json').exists())
            self.assertFalse((path/'group.json').exists())
            with self.assertRaises(ValueError):
                publish_group(path, dict(actions=[0,1]))

    def test_reject_unpaired_world_or_conservation_error(self):
        line = ('[headless-perf/result] label=tiny days=95 seed=722 map=40x28 foreign_count=3 '
                'population_scale=0 formal_start=true saved_setup=false trade_scenario=false '
                'economy_configured=true ledger_failures=0 fatal=false population_error=0 '
                'goods_error=0 money_error=0')
        line += ('\n[headless-perf/auth] warmup_days=5 measured_days=95 committed_days=95 '
                 'observed=100 checkpoint_ok=true')
        check_run(line,'tiny',95,722)
        annual = line.replace('days=95','days=365').replace('observed=100','observed=370')
        ack = '\n[headless-perf/annual] day=365 id=1'
        check_run(annual+ack,'tiny',365,722)
        boundary=annual.replace('days=365','days=360').replace('observed=370','observed=365')
        check_run(boundary+ack,'tiny',360,722)
        double=annual.replace('days=365','days=725').replace('observed=370','observed=730')
        second='\n[headless-perf/annual] day=730 id=2'
        check_run(double+ack+second,'tiny',725,722)
        for bad in (double+ack,double+ack+second.replace('730','732'),double+second+ack):
            with self.assertRaises(ValueError): check_run(bad,'tiny',725,722)
        for bad in (annual, annual+ack*2, annual+ack.replace('365','366'),
                    (annual+ack).replace('checkpoint_ok=true','checkpoint_ok=false')):
            with self.assertRaises(ValueError):
                check_run(bad,'tiny',365,722)
        for s in (line.replace('seed=722','seed=722 seed=722'),line+'\n'+line, line.replace('722','721'),
                  line.replace('money_error=0','money_error=1'),line.replace('40x28','80x40')):
            with self.assertRaises(ValueError):
                check_run(s,'tiny',95,722)
        rules = dict(mean_ms=10,p95_ms=20)
        self.assertTrue(compare_cost(rules,dict(mean_ms=10.5,p95_ms=22))['within_timing_budget'])
        for t in (dict(mean_ms=10.51,p95_ms=20),dict(mean_ms=10,p95_ms=22.01)):
            self.assertFalse(compare_cost(rules,t)['within_timing_budget'])
        with self.assertRaises(ValueError):
            compare_cost(rules,dict(mean_ms=0,p95_ms=0))

    def test_probe_is_not_training_or_evaluation(self):
        from unittest.mock import patch
        parts = dict(train=[object()],validation=[],test=[])
        with patch('train.paired_groups',return_value=parts), self.assertRaises(ValueError):
            dataset(None)
        for key in ('test','validation'):
            with patch('audit.paired_groups',return_value={**parts,key:[object()]}), self.assertRaises(ValueError):
                audit(None,None,None,training_probe=True)

    def test_refuse_partial_audit(self):
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as directory, patch('audit.dataset',return_value={}):
            root=Path(directory)
            (root/'819').mkdir()
            for trials in ([],[{'seed':819},{'seed':819}]):
                (root/'paired.json').write_text(json.dumps(dict(trials=trials)))
                with self.assertRaisesRegex(ValueError,'unfinished'):
                    audit(root,root,root)

    def test_integer_model_rejects_malformed_payloads(self):
        q=quantize([(np.zeros((160,32)),np.zeros(32))])
        blob=encode(q,np.zeros((1,160)),10)
        self.assertEqual(decode(blob)[2],10)
        from unittest.mock import patch
        for obsolete in (1,2):
            with patch('train.SCHEMA',obsolete):
                old=encode(q,np.zeros((1,160)),10)
            with self.assertRaisesRegex(ValueError,'noncanonical'):
                decode(old)
        for offset in (0,4,8,12,19,21,660,664,668,830,len(blob)-1):
            bad=bytearray(blob)
            bad[offset]^=128
            with self.assertRaises(ValueError):
                decode(bad)
        for data in (blob[:-1],blob[:660],blob+bytes(1),bytes(65537)):
            with self.assertRaises(ValueError):
                decode(data)

    def test_predictions_and_support_are_verified_separately(self):
        x=np.zeros((2,160),dtype=int)
        q=quantize([(np.zeros((160,32)),np.zeros(32))])
        model=decode(encode(q,x,5))
        group=Group(x,np.zeros((2,32)),819,32,1,(0,1),((0,-1,-1),(1,52,-1)))
        trace='1 1 0 5 margin;0 -1 -1 0'+' 0'*32+';1 52 -1 0'+' 0'*32
        def check(s):
            return verify(group,dict(trace=s),[1]*6,'HYBRID',model)
        self.assertEqual(check(trace)['verified_outputs'],64)
        for bad in (trace.replace('52','51'),trace[:-1]+'1',trace.replace('margin','unsupported')):
            with self.assertRaises(ValueError):
                check(bad)
        x[1,122]=1
        with self.assertRaisesRegex(ValueError,'support decision'):
            check(trace)
        self.assertEqual(check(trace.replace('margin','unsupported'))['outside'],[122])

    def test_native_preferences_and_scores(self):
        raw = dict(agendas=AGENDA,personalities={'a':[10000]*5})
        line='AI_PREFERENCES='+json.dumps(raw)
        table=preferences(line)
        for bad in ('',line+'\n'+line, 'AI_PREFERENCES={}',
                    'AI_PREFERENCES='+json.dumps(dict(raw,personalities={'a':[10000]*4})),
                    'AI_PREFERENCES='+json.dumps(dict(raw,agendas=AGENDA[::-1]))):
            with self.assertRaises(ValueError):
                preferences(bad)
        for key,agenda in [('b','expand'),('a','unknown')]:
            with self.assertRaises(ValueError):
                weights(table,key,agenda)
        w=weights(table,'a','stabilize')
        self.assertEqual(w[:2],[3000000,2400000])
        y=[0]*32
        y[0]=-19
        self.assertEqual(policy_score(y,w),0)  # -9 * 0.4 * 30/109, truncate twice
        y[0]=-20
        self.assertEqual(policy_score(y,w),-1)
        trace='0 0 0 17 margin;0 -1 -1 -1 '+' '.join(map(str,y))
        self.assertEqual(check_trace(trace,'HYBRID',w,17),'margin')
        with self.assertRaisesRegex(ValueError,'integer policy'):
            check_trace(trace.replace('-1 -20','0 -20'),'HYBRID',w,17)
        with self.assertRaisesRegex(ValueError,'threshold'):
            check_trace(trace,'HYBRID',w,18)

    def test_negative_ranking_and_fallback(self):
        # 722, slot 1, day 54: baseline is scored after the no-change arm.
        blocks = ''.join(';' + str(i) + ' -1 -1 ' + str(score) + ' 0'*32
                         for i,score in enumerate((-1,-18,-36)))
        for head in ('1 1 1 131 unsupported','1 0 0 131 unsupported','1 0 0 17 hybrid',
                     '1 1 0 16 margin','1 1 0 16 unknown','1 1 0 16 shadow'):
            with self.assertRaises(ValueError):
                check_trace(head+blocks,'HYBRID')
        self.assertEqual(check_trace('1 1 0 131 unsupported'+blocks,'HYBRID'),'unsupported')
        self.assertEqual(check_trace('1 0 0 16 hybrid'+blocks,'HYBRID'),'hybrid')
        self.assertEqual(check_trace('1 1 0 16 shadow'+blocks,'SHADOW'),'shadow')
        tied = blocks.replace(' -18 ', ' -1 ')
        with self.assertRaises(ValueError):
            check_trace('1 1 1 0 margin'+tied,'HYBRID')
        self.assertEqual(check_trace('1 1 0 0 margin'+tied,'HYBRID'),'margin')

    def test_cold_restore_requires_continuous_reference(self):
        # An empty water mask used to turn a coastal frontier of 2 into 6.
        cold=dict(day=32,trace='branch')
        with self.assertRaisesRegex(ValueError,'continuous rules'):
            check_reference(None,cold,True)
        fields = 'slot handle population personality cash territory tax_paid household_income expense progress completed hungry_share_q16 essentials_q16 satisfaction_q16 tax_income_bp tax_consumption_bp tax_business_bp subsidy frontier families'
        live = dict.fromkeys(fields.split(),0)
        live.update(day=32,slot=3,frontier=2,trace='',queued_techs=8)
        with self.assertRaisesRegex(ValueError,'frontier'):
            check_reference(live,dict(live,frontier=6),False)
        changed=dict(live,queued_techs=5,trace='branch')
        check_reference(live,changed,False)
        with self.assertRaisesRegex(ValueError,'restored rules'):
            check_reference(live,changed,True)

    def test_reject_malformed_trace(self):
        row = '0 -1 -1 0' + ' 0'*160
        parse_trace('0 0 0 0 branch3;'+row)
        for s in ['0 0 0 0 branch;'+row, '0 1 0 0 branch3;'+row, '0 0 0 0 shadow;'+row,
                  '0 0 0 0 branch3;', '0 0 0 0 branch3;'+row+';'+row,
                  '0 0 0 0 branch3;7'+row[1:], '0 0 1 0 branch3;'+row,
                  '0 0 0 0 branch3;'+row+';2 -1 -1 0 1'+' 0'*159,
                  '0 0 0 0 branch3;'+row[:-2], '0 0 0 0 branch3;'+row[:-2]+' 32768']:
            with self.assertRaises(ValueError):
                parse_trace(s)

    def test_intervention_schedule_and_origin(self):
        self.assertEqual([target_slot(day) for day in (92,93,94)], [3,2,1])
        for day in (-1,0,1,90,91):
            with self.assertRaises(ValueError):
                target_slot(day)
        with self.assertRaisesRegex(ValueError,'origin drift: cash'):
            origin=dict(slot=1,handle=100,population=20,personality='builder',cash=500)
            check_origin(origin,dict(origin,cash=501))

    def test_dataset_reject_incomplete(self):
        with tempfile.TemporaryDirectory() as path:
            with self.assertRaises(ValueError):
                dataset(Path(path))
        self.assertEqual([split(i) for i in [721,722,723]],['validation','test','train'])

    def test_missing_labels_are_not_observed_zeroes(self):
        row = dict.fromkeys(['population','hungry_share_q16','satisfaction_q16','essentials_q16',
                             'cash','cash_delta_ema','tax_paid','subsidy','household_income',
                             'expense','completed_milestones','territory','colonize_started',
                             'colonize_failures'],0)
        row.update(progress=-1,completed=-1)
        labels = outcomes(row,1)
        self.assertTrue(np.isnan(labels[10:13]).all())
        self.assertEqual(int(np.isfinite(labels).sum()),13)

    def test_effects_are_compared_to_rules_not_only_control(self):
        y = np.zeros((3,32))
        y[1:,4] = 0.5
        y[2,11] = 0.25
        y[:,10] = np.nan
        group = Group(np.zeros((3,160)),y,812,33,1,(0,1,4))
        counts = effects_vs_rules([group])
        self.assertNotIn('1', counts)
        self.assertEqual(counts['4']['changed'][4],0)
        self.assertEqual(counts['4']['changed'][11],1)
        self.assertEqual(counts['4']['observed'][10],0)
        self.assertEqual(counts['0']['changed'][4],1)

    def test_effect_log_masks_unobserved_outcomes(self):
        x,y = np.zeros((2,160)), np.zeros((2,32))
        y[:,[10,26]] = np.nan
        y[1,18] = 0.25
        group = Group(x,y,819,33,1,(0,4))
        q = quantize([(np.zeros((160,32)),np.zeros(32))])
        row = observed_errors([group],q)[1]
        self.assertEqual((row['slot'],row['kind']), (2,4))
        self.assertEqual(row['error'][18], -0.25)
        self.assertIsNone(row['actual'][10])
        self.assertIsNone(row['error'][26])

    def test_published_research_refuses_stale_or_corrupt_queue(self):
        row=dict(day=44,handle=17,queue_offsets=[0,1,1,2,2],queue_technology_indices=[1,2],
                 technology_states=[5,3,3],technology_progress=[0,100,200],domain_weights_bp=[5000,0,5000,0],
                 technology_points_stock=0,purchased_total=300,consumed_total=300,progress_total=300,completed_total=1)
        self.assertEqual(check_view(row,44,17),[1,-1,2,-1])
        views=[dict(row,day=d) for d in (44,74,134)]
        check_series(views,44,17,1,2048)
        for wrong in (views[:2],views[::-1],views[:2]+[dict(views[-1],consumed_total=299)]):
            with self.assertRaises(ValueError):
                check_series(wrong,44,17,1,2048)
        with self.assertRaises(ValueError):
            check_series(views,44,17,3,2048)
        with self.assertRaises(ValueError):
            compare_views(views[0],views[1],1)
        other=dict(views[0],technology_progress=[0,200,100])
        effect=compare_views(views[0],other,1)
        self.assertEqual(effect['progress_total_delta'],0)
        self.assertEqual(effect['changed_progress'],2)
        self.assertEqual(effect['target_progress'],[100,200])
        for bad in [dict(day=43),dict(handle=16),dict(queue_offsets=[0,2,1,2,2]),
                    dict(queue_technology_indices=[1,1]),dict(technology_states=[5,4,3]),
                    dict(technology_progress=[1,2]),dict(technology_points_stock=-1),
                    dict(domain_weights_bp=[1,1,1,1])]:
            with self.assertRaises(ValueError):
                check_view({**row,**bad},44,17)

    def test_research_move_does_not_add_work(self):
        x=np.zeros((3,160),dtype=np.int64)
        x[:,71]=1024
        x[:,116]=4096
        x[1:,137]=512
        x[1:,159]=[2048,4096]
        group=Group(x,None,901,22,1,(0,1,4))
        start=dict(queued_techs=2,slot=3,research_share_bp=50,progress=50,completed=1,completed_milestones=0)
        end=dict(start,progress=80)
        arms=[[start,start,end],[dict(start,queued_techs=3),start,end],
              [start,dict(start,progress=-1),dict(end,progress=100,completed=2)]]
        result=measure(group,arms)
        alt=result['alternatives'][0]
        self.assertFalse(result['stock_available'])
        self.assertEqual(alt['operation'],'move')
        self.assertIsNone(alt['endpoints'][0]['progress'])
        self.assertEqual(alt['endpoints'][1]['progress'],dict(rules=30,candidate=50,difference=20))
        self.assertEqual(alt['endpoints'][1]['completed']['difference'],1)
        arms[2][0]=dict(start,queued_techs=3)
        with self.assertRaisesRegex(ValueError,'staged research'):
            measure(group,arms)
        arms[2][0]=start
        arms[2][2]=dict(end,progress=49)
        with self.assertRaisesRegex(ValueError,'regressed'):
            measure(group,arms)

    def test_risk_is_recomputed_from_validation_only(self):
        x = np.zeros((2,160),dtype=int)
        y = np.zeros((2,32))
        y[:,10] = np.nan
        y[1,22] = .125  # large tax residual, not a direct fiscal score input
        g = Group(x,y,904,94,0,(0,2))
        q = quantize([(np.zeros((160,32)),np.zeros(32))])
        case = explain([g],q,973)['cases'][0]
        self.assertEqual((case['horizon'],case['label'],case['residual_q12']),(90,'tax_paid',512))
        self.assertIsNone(case['paired_axis_errors_q12']['economy'])
        self.assertEqual(case['paired_axis_errors_q12']['fiscal'],0)
        with self.assertRaises(ValueError):
            explain([g],q,972)
        for seed in (901,903):
            with self.assertRaises(ValueError):
                explain([g._replace(seed=seed)],q,973)
        v = np.arange(-16,16).reshape(1,32)
        for i in range(6):
            profile = [int(i==j) for j in range(6)]
            self.assertEqual(int(axes(v,True)[0,i]),policy_score(v[0],profile))

    def test_audit_requires_original_groups_and_models(self):
        from collect import digest
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root/'901-22').mkdir()
            group = root/'901-22/group.json'
            group.write_text('test')
            report = dict(input_sha256={'901-22':digest(group)})
            for name in ('linear','tiny','small'):
                path = root/(name+'.pkml')
                path.write_text(name)
                report[name] = dict(sha256=digest(path))
            (root/'report.json').write_text(json.dumps(report))
            check_lineage(root,root)
            group.write_text('changed')
            with self.assertRaisesRegex(ValueError,'groups changed'):
                check_lineage(root,root)
            group.write_text('test')
            path.write_text('changed')
            with self.assertRaisesRegex(ValueError,'model changed'):
                check_lineage(root,root)

    def test_hold_and_paired_selection(self):
        from unittest.mock import patch
        x = np.zeros((2,160))
        x[1,0] = 1
        y = np.zeros((2,32))
        y[1,0] = .5
        batch = (x,y,np.ones_like(y,dtype=bool))
        ref = np.array([0,0])
        def linear(gain):
            w = np.zeros((160,32))
            w[0,0] = gain
            return [(w,np.zeros(32))]
        for a,b,expected in [(0,.5,'paired'),(.5,0,'hold'),(.5,.5,'hold')]:
            with patch('train.fit',side_effect=[linear(a),linear(b)]):
                q,record = select_mlp(None,batch,batch,ref,ref)
                self.assertEqual(record['selected'],expected)
                self.assertEqual(record['validation_losses'][expected],0)
                self.assertEqual(infer(q,x*4096)[1,0],2048)

    def test_research_market_observation_contract(self):
        from feature_spec import SCHEMA
        self.assertEqual(SCHEMA,3)
        x=np.zeros((1,160),dtype=np.int64)
        x[0,[103,112,118]]=4096
        targets=[(0,-1,-1)]
        validate_packet(x,targets)
        x[0,38:45]=[2048,1024,4096,2048,10240,1024,2048]
        validate_packet(x,targets)
        for i,value in [(118,0),(118,1),(38,-1),(41,4097),(44,4097),(43,0),(43,1)]:
            bad=x.copy();bad[0,i]=value
            with self.assertRaises(ValueError):
                validate_packet(bad,targets)
        row='0 -1 -1 0'+' 0'*160
        with self.assertRaises(ValueError):
            parse_trace('0 0 0 0 branch2;'+row)

    def test_semantic_feature_contract(self):
        x = np.zeros((2,160),dtype=np.int64)
        x[:,[103,112,115,116,117]] = 4096
        targets = [(0,-1,-1),(4,52,9)]
        x[1,[129,137,138,144]] = [4096,512,4096,1024]
        validate_packet(x,targets)
        for i,value in [(0,1),(6,1),(103,0),(116,0),(137,513),(138,0),(144,1),(159,1)]:
            bad = x.copy()
            bad[1,i] = value
            with self.assertRaises(ValueError):
                validate_packet(bad,targets)
        x[1,159] = 4096
        with self.assertRaisesRegex(ValueError,'research features'):
            validate_packet(x,targets)
        x[:,71] = 1024
        validate_packet(x,targets)
        for idx,value in [(159,1),(144,32767),(144,-32768)]:
            bad=x.copy(); bad[1,idx]=value
            with self.assertRaisesRegex(ValueError,'research features'):
                validate_packet(bad,targets)
        groups = [Group(x.copy(),None,seed,day,0,()) for seed,day in ((901,22),(901,94),(902,22))]
        groups[2].x[:,2] = 10
        report = cross_world_coverage(groups)
        self.assertEqual(report['outside_by_feature'],{'satisfaction':3})
        self.assertIsNone(cross_world_coverage(groups[:2])['supported'])
        with self.assertRaises(ValueError):
            cross_world_coverage(groups+[groups[0]._replace(seed=903)])

    def test_paired_training_compares_only_within_snapshot(self):
        groups = [Group(np.zeros((n,160)),np.zeros((n,32)),901,day,b,())
                  for n,day,b in ((3,22,1),(2,94,0))]
        ref = rule_indices(groups)
        self.assertEqual(ref.tolist(), [1,1,1,3,3])
        err = np.array([[.03,.8],[.04,.1],[.02,-.4],[.5,.6],[.5,.1]])
        mask = np.ones_like(err,dtype=bool)
        mask[1,1] = False  # missing on baseline: no paired term on this axis
        grad, baseline_grad = paired_gradient(err,err[ref],mask,mask[ref])
        total = grad.copy()
        np.add.at(total,ref,baseline_grad)
        def objective(e):
            huber = lambda r: np.where(abs(r)<.1, .5*r*r, .1*abs(r)-.005)
            return .5*(np.sum(huber(e)*mask)+np.sum(huber(e-e[ref])*mask*mask[ref]))/len(e)
        for i,j in np.ndindex(err.shape):
            delta = np.zeros_like(err)
            delta[i,j] = 1e-6
            self.assertAlmostEqual(total[i,j], (objective(err+delta)-objective(err-delta))/2e-6)
        before = paired_error(err,mask,ref)
        err[1,1] = -9999
        self.assertEqual(paired_error(err,mask,ref),before)
        self.assertFalse(np.any(baseline_grad[:3,1]))
        self.assertFalse(np.any(baseline_grad[3:,0]))

    def test_no_random_effect_on_constant_or_masked_labels(self):
        x=np.eye(4,160)
        y=np.zeros((4,32))
        mask=np.ones_like(y,dtype=bool)
        mask[:,1]=False
        y[:,1]=99
        y[1,0]=0.03
        inputs=(x,y,mask)
        for dims in DIMS.values():
            q=quantize(fit(dims,inputs,inputs))
            pred=infer(q,np.full((2,160),4096))
            self.assertFalse(pred[:,1:].any())

    def test_round_ties_and_saturation(self):
        self.assertEqual(infer([(np.array([[1]]),np.array([0]),1)],[[1],[-1],[90000]]).tolist(),
                         [[1],[-1],[32767]])
        with self.assertRaises(ValueError):
            quantize([(np.array([[128.]]),np.zeros(1))])
        for sizes in DIMS.values():
            q = quantize([(np.zeros((a,b)),np.zeros(b)) for a,b in zip(sizes,sizes[1:])])
            self.assertLessEqual(len(encode(q,np.zeros((1,160)),0)),65536)


if __name__=='__main__':
    unittest.main()
