import unittest
from research_panel import compare, read_arm, required
from types import SimpleNamespace
from tempfile import TemporaryDirectory
from pathlib import Path
import json
import numpy as np


def views():
    return [dict(day=d,handle=2,heads=[0,-1,-1,-1],queue_offsets=[0,2,2,2,2],
                 queue_technology_indices=[0,1],technology_states=[3,3],technology_progress=[n,0],
                 domain_weights_bp=[2500]*4,technology_points_stock=0,purchased_total=n,
                 consumed_total=n,progress_total=n,completed_total=0) for n,d in enumerate((394,424,484))]


class ResearchPanelTests(unittest.TestCase):
    def test_progress_distribution_not_total_and_completion_not_regression(self):
        a,b=views(),views()
        for r in b:
            r.update(heads=[1,-1,-1,-1],queue_technology_indices=[1,0])
            r['technology_progress'].reverse()
        diff=compare(a,b,1)
        self.assertTrue(diff[0]['changed_heads'])
        self.assertFalse(diff[0]['changed_progress'])
        self.assertEqual(diff[1]['target_delta'],1)
        self.assertEqual(diff[1]['progress_total_delta'],0)
        b[2].update(technology_states=[3,4],technology_progress=[0,0],completed_total=1)
        self.assertIsNone(compare(a,b,1)[2]['target_delta'])
        with self.assertRaises(ValueError): compare(a,b[:-1],1)

    def test_exact_inventory(self):
        g=SimpleNamespace(baseline=1,kinds=(0,1,4,2,4))
        self.assertEqual(required(g),[1,2,4])
        for kinds in [(0,1,2),(0,4,4)]:
            with self.assertRaises(ValueError): required(SimpleNamespace(baseline=1,kinds=kinds))

    def test_replay_must_match_raw_samples_and_published_vectors(self):
        g=SimpleNamespace(day=394,targets=((0,-1,-1),),x=np.zeros((1,160),int))
        rows=[dict(handle=2,day=d) for d in (394,424,484)]
        with TemporaryDirectory() as tmp:
            root=Path(tmp);log=root/'arm0.log';file=root/'arm0.json'
            file.write_text(json.dumps(views()))
            text=''.join('AI_SAMPLE='+json.dumps(r)+'\n' for r in rows)+''.join(
                'AI_RESEARCH='+json.dumps(r)+'\n' for r in views())+'soak: 2 checks, 0 failures\n'
            log.write_text(text)
            self.assertEqual(read_arm(root,g,0,rows),views())
            for bad in (text+'SCRIPT ERROR:',text.replace('394','395',1),text.replace('424','425'),
                        text.replace('0 failures','1 failures'),text+'AI_RESEARCH={}\n'):
                log.write_text(bad)
                with self.assertRaises(ValueError): read_arm(root,g,0,rows)
            log.write_text(text);file.write_text('[]')
            with self.assertRaises(ValueError): read_arm(root,g,0,rows)
