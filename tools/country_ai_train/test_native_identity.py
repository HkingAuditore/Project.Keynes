import unittest
from tempfile import TemporaryDirectory
from pathlib import Path
from content_identity import live_build, check_build, source_bound


class NativeIdentityTests(unittest.TestCase):
    def setUp(self):
        t=TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.root=Path(t.name)
        self.path=self.root/'addons/dots_ext/dots_ext.gdextension'
        self.path.parent.mkdir(parents=True)
        self.lib=self.path.parent/'bin/windows/game.dll'
        self.lib.parent.mkdir(parents=True)
        self.lib.write_bytes(b'native')
        self.catalog=self.root/'data/loading_catalog_v1/sources.json'
        self.catalog.parent.mkdir(parents=True)
        self.catalog.write_bytes(b'data')
        self.cfg=self.root/'.godot/extension_list.cfg'
        self.cfg.parent.mkdir()
        self.cfg.write_text('res://addons/dots_ext/dots_ext.gdextension\n')
        self.tag='windows.debug.x86_64'
        self.entry=self.tag+' = "res://addons/dots_ext/bin/windows/game.dll"\n'
        self.path.write_text('[libraries]\n'+self.entry)

    def test_identity_changes_with_loaded_binary_and_catalog(self):
        initial=live_build(self.root,self.tag)
        check_build(self.root,initial,self.tag)
        for file in (self.lib,self.catalog):
            old=file.read_bytes()
            file.write_bytes(old+b'!')
            with self.assertRaisesRegex(ValueError,'revision'):
                check_build(self.root,initial,self.tag)
            file.write_bytes(old)
        with self.assertRaises(ValueError):
            check_build(self.root,'label',self.tag)
        digest='d'*64
        report=dict(source_sha256=digest,native_build=initial)
        self.assertTrue(source_bound(initial+':src1:'+digest,report))
        for wrong in (dict(report,native_build='bad'),dict(source_sha256=digest)):
            with self.assertRaisesRegex(ValueError,'native'):
                source_bound(initial+':src1:'+digest,wrong)

    def test_only_one_host_debug_entry_in_libraries(self):
        for body in ('[configuration]\n'+self.entry,'[libraries]\n'+self.entry*2,
                     '[libraries]\n'+self.entry.replace('game.dll','../game.dll'),
                     '[libraries]\n'+self.entry.replace('debug','release'),
                     '[libraries]\n'+self.entry+'windows.debug = "res://wrong.dll"\n'):
            self.path.write_text(body)
            with self.assertRaises(ValueError):
                live_build(self.root,self.tag)
        self.path.write_text('[libraries]\n'+self.entry)
        self.cfg.write_text('res://disabled.gdextension\n')
        with self.assertRaises(ValueError):
            live_build(self.root,self.tag)