import unittest
import numpy as np
from land_network import partition, train_models, load_inputs, evaluate, DISABLED
from test_land_head import packet
from train import infer, encode


class CompleteModelTests(unittest.TestCase):
    def setUp(self):
        self.groups = [packet(s) for s in (940,39000,39002,39005)]
        for i, g in enumerate(self.groups):
            g.x[:, 0] = i+1
            g.y[:, 10] = np.nan
            g.y[2, 30] = 1

    def test_grouped_folds_and_refusals(self):
        rows = self.groups + [self.groups[0]._replace(day=22)]
        train, stop, hold = partition(rows, 940)
        self.assertEqual([g.day for g in hold], [17,22])
        self.assertEqual({g.seed for g in stop}, {39000})
        self.assertEqual({g.seed for g in train}, {39002,39005})
        self.assertEqual(partition(rows[::-1],940), (train,stop,hold))
        for invalid in (rows[:3], rows+rows[:1], rows+[packet(945)], rows[1:4]):
            with self.assertRaises(ValueError):
                partition(invalid,940)
        with self.assertRaises(ValueError):
            partition(rows,39009)

    def test_excluded_world_cannot_affect_weights_or_bounds(self):
        fit, stop, hold = partition(self.groups,39005)
        models = train_models(fit, stop)
        self.assertEqual(set(models), {'zero','linear','tiny','small'})
        hold[0].x[:,0] = 32767
        hold[0].y[2,30] = -1
        fresh = train_models(*partition(self.groups[::-1],39005)[:2])
        for key, (net, bounds, margin) in models.items():
            self.assertEqual(margin, DISABLED)
            self.assertEqual(encode(net,bounds,margin), encode(*fresh[key]))
            self.assertEqual(list(bounds[:,0]),[2,3])
            pred = infer(net,hold[0].x)
            self.assertFalse(pred[0].any())
            self.assertFalse(pred[:,10].any())
        with self.assertRaises(ValueError):
            train_models(fit,fit[:1])

    def test_no_publication_from_incomplete_sources(self):
        from tempfile import TemporaryDirectory
        from pathlib import Path
        from collect import digest
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            f = root/'report.json'
            f.write_text('{}')
            for sha in ('0'*64,digest(f)):
                with self.assertRaises(ValueError):
                    load_inputs(f,sha,[],f,digest(f))

    def test_preference_log_and_branch_proof_must_match(self):
        from tempfile import TemporaryDirectory
        from pathlib import Path
        from unittest.mock import patch
        from collect import digest, atomic
        from scoring import AGENDA
        import json
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            report, catalog = root/'report.json', root/'preferences.log'
            seeds = [g.seed for g in self.groups]
            proof = [{'plan':'a'*64}]
            atomic(report, dict(training_only=True, release_authorized=False, worlds=seeds, sources=proof))
            lines = ['AI_PREFERENCES='+json.dumps(dict(agendas=AGENDA, seed=s,
                     personalities={'farmer':[1]*5})) for s in seeds]
            def load(rows, *, mismatch=False):
                catalog.write_text('\n'.join(rows))
                return load_inputs(report,digest(report),[root],catalog,'0'*64 if mismatch else digest(catalog))
            with patch('land_network.combine',return_value=(self.groups, {}, proof)) as combine:
                self.assertEqual(load(lines)[0],self.groups)
                for bad in (lines[:-1],lines+lines[:1],lines[::-1],['SCRIPT ERROR:',*lines],
                            [lines[0].replace('farmer','other'),*lines[1:]]):
                    with self.assertRaises(ValueError):
                        load(bad)
                with self.assertRaises(ValueError):
                    load(lines,mismatch=True)
                combine.return_value = self.groups, {}, [{'plan':'b'*64}]
                with self.assertRaises(ValueError):
                    load(lines)

    def test_platform_proof_requires_ordered_complete_pairs(self):
        from verify_land_network import check_results
        native = [f'PKML_OK vectors=4 bytes={size} hash={h}'
                  for h, size in enumerate((5928,14528,49228), start=1)]
        web = [f'{k} {v}' for k,v in zip(('linear','tiny','small'),native)]
        lines = ['SEED=940',*native,*web]
        check_results('compiler info\n'+'\n'.join(lines), lines)
        for bad in [lines[:-1],lines[1:],lines+web,['SEED=39000',*lines[1:]],
                    [*lines[:-1],web[0]],[*lines[:-1],web[-1]+' unexpected'],
                    [*lines, 'error PKML_OK'],[*lines, 'SEED=940']]:
            with self.assertRaises(ValueError):
                check_results('\n'.join(bad), lines)

    def test_world_results_are_complete_and_never_authorized(self):
        profiles = {(g.seed,g.day):[25,20,15,15,15,10] for g in self.groups}
        report = evaluate(self.groups, profiles)
        self.assertFalse(report['release_authorized'])
        for name, entry in report['models'].items():
            self.assertEqual(entry['full']['worlds'],4)
            self.assertEqual(entry['land']['windows'],4)
            self.assertEqual(entry['land']['gated_changes'],0)
            self.assertEqual(len(entry['cases']),4)
        self.assertEqual(report['models']['zero']['land']['target_accuracy'], .5)
