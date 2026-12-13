import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from validation_checkpoint import layout,copy_verified
from verify_land_network import inventory


class CheckpointTests(unittest.TestCase):
    def test_only_contiguous_complete_arm_pairs_are_reusable(self):
        base={'.ai-experiment','manual_3.pksv','snapshot.json','reference.json','save.log'}
        arms={'arm0.log','arm0.json','arm1.log','arm1.json'}
        self.assertEqual(layout(base|arms|{'arm2.log'}),(2,'arm2.log'))
        self.assertEqual(layout(base|arms|{'group.json'}),(2,None))
        for bad in (base-{'save.log'},base|{'arm2.log'},base|{'arm1.json','arm1.log'},
                    base|arms|{'arm3.log'},base|{'arm0.json'},base|arms|{'no_choice.json'},
                    base|arms|{'group.json','arm2.log'},base|arms|{'arm2.part'}):
            with self.assertRaises(ValueError): layout(bad)

    def test_copy_never_reuses_interrupted_log_or_changes_source(self):
        with TemporaryDirectory() as tmp:
            source=Path(tmp)/'old'; key='1090000-394';folder=source/key;folder.mkdir(parents=True)
            for name in ['arm0.log','arm0.json','arm1.log']:
                (folder/name).write_text(name)
            snapshot=inventory(source)
            spec=dict(files=snapshot,interrupted=[key+'/arm1.log'])
            new=Path(tmp)/'fresh'
            copy_verified(source,new,spec)
            self.assertEqual(inventory(source),snapshot)
            self.assertFalse((new/key/'arm1.log').exists())
            self.assertTrue((new/key/'arm0.json').exists())
            with self.assertRaises(ValueError): copy_verified(source,new,spec)
            with self.assertRaises(ValueError): copy_verified(source,source/'bad',spec)
            (folder/'arm0.json').write_text('changed')
            with self.assertRaises(ValueError): copy_verified(source,Path(tmp)/'bad',spec)

    def test_never_resume_failed_simulation_or_unregistered_world(self):
        from collect import atomic,digest
        from validation_checkpoint import seal
        with TemporaryDirectory() as tmp:
            root=Path(tmp);source=root/'source';folder=source/'1090000-394'
            folder.mkdir(parents=True);(folder/'.ai-experiment').touch()
            spec=root/'protocol.json';log=root/'end.log';tail=folder/'save.log'
            atomic(spec,dict(build='build',day=394,seeds=[1090000],release_authorized=False))
            tail.write_text('started')
            for text in ('','ValueError: bad results','CalledProcessError: failed'):
                log.write_text(text)
                with self.assertRaises(ValueError): seal(source,spec,digest(spec),log)
            log.write_text('TimeoutError: save')
            result=seal(source,spec,digest(spec),log)
            self.assertEqual(result['remaining'],[folder.name])
            self.assertEqual(result['interrupted'],[folder.name+'/save.log'])
            with self.assertRaises(ValueError): seal(source,spec,'changed',log)
            for text in ('SCRIPT ERROR:','[FAIL] simulation','soak: 1 checks, 0 failures'):
                tail.write_text(text)
                with self.assertRaises(ValueError): seal(source,spec,digest(spec),log)
            tail.write_text('started');(source/'other').mkdir()
            with self.assertRaises(ValueError): seal(source,spec,digest(spec),log)
