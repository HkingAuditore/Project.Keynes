import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import numpy as np
from collect import digest
from packet_vectors import export
from train import DIMS, Group, encode, infer, quantize


class PacketVectorTests(unittest.TestCase):
    def test_export_real_arms_and_extreme_inputs_without_modifying_models(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            models,out = root/'models',root/'export'
            models.mkdir()
            x = np.zeros((2,160),dtype=np.int64)
            x[1,120] = -1
            g = Group(x,np.zeros((2,32)),940,2,0,(0,3))
            q = {}
            for key,dims in dict(linear=(160,32),**DIMS).items():
                q[key] = quantize([(np.eye(a,b),np.zeros(b)) for a,b in zip(dims,dims[1:])])
                (models/(key+'.pkml')).write_bytes(encode(q[key],x,100))
            def signatures():
                return {p.name:digest(p) for p in models.iterdir()}
            initial = signatures()
            groups = dict(train=[g],validation=[],test=[])
            with patch('packet_vectors.dataset',return_value=groups),patch('packet_vectors.check_lineage') as check:
                check.side_effect=[None, ValueError('hash changed')]
                with self.assertRaisesRegex(ValueError,'hash changed'):
                    export(root,models,out)
                self.assertFalse(out.exists())
                check.side_effect=None
                export(root,models,out)
                with self.assertRaisesRegex(ValueError,'fresh'):
                    export(root,models,out)
                self.assertEqual(signatures(),initial)
            manifest = json.loads((out/'packets.json').read_text())
            self.assertEqual((manifest['real_packets'],manifest['real_arms'],manifest['stress_rows']),(1,2,17))
            for key in q:
                rows = np.loadtxt(out/(key+'.vectors'),dtype=np.int64)
                self.assertEqual(rows.shape,(19,192))
                np.testing.assert_array_equal(rows[:2,:160],x)
                self.assertTrue((rows[2:18,:120]==-32768).all())
                self.assertTrue((rows[-1,:160]==32767).all())
                np.testing.assert_array_equal(rows[:,160:],infer(q[key],rows[:,:160]))