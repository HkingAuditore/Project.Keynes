from pathlib import Path
import unittest
from tempfile import TemporaryDirectory
import struct
from tools import web_world_pack as pack


class WorldPackTests(unittest.TestCase):
    def test_only_world_art(self):
        self.assertTrue(pack.visual('assets/ui/annual_chronicle/stone.cutout.webp'))
        self.assertTrue(pack.visual('assets/textures/loading_prebaked_v1/material_1024_2.res'))
        for path in ('assets/ui/annual_chronicle/foo.gdc', 'assets/ui/annual_chronicle/foo.png.import',
                     'assets/ui/annual_chronicle/../x.png', 'assets/textures/resource_art/crown_atlas.png',
                     'data/technology/technology_network.json', 'assets/textures/loading_prebaked_v1/new.res'):
            self.assertFalse(pack.visual(path), path)

    def test_world_icon_payloads_keep_menu_and_import_metadata(self):
        paths = ('assets/military/codex/military_codex_atlas_v1.png',
                 'assets/military/papercut/military_atlas_v1.png',
                 'assets/icons/paper/ui_states_01.png', 'assets/icons/paper/ui_situations_01.png',
                 'assets/icons/paper/ui_wax_seal.png', 'assets/textures/weather/fog_cloud_base.png',
                 'assets/ui/ideology_v2/collection_card_frame_rare_v2.png',
                 'assets/ui/ideology_v2/stage_archive_desk_soft.png', 'assets/vfx/settlement_dust.png',
                 'assets/icons/paper/goods_05.png', 'assets/icons/paper/buildings_01.png',
                 'assets/icons/paper/professions_03.png', 'assets/icons/paper/ui_admin_district_center.png')
        keep = ('assets/icons/paper/ui_family_01.png', 'assets/icons/paper/ui_controls_01.png',
                'assets/ui/ideology_v2/cabinet_panel_v2.png', 'assets/ui/ideology_v2/new.png',
                'assets/ui/ideology_v2/collection_card_frame_legendary_v2.png',
                'assets/vfx/frontier_grain.png', 'assets/icons/paper/goods_06.png', 'assets/icons/paper/hud_current.png',
                'assets/military/codex/military_codex_atlas_v2.png')
        files = {'scripts/game/web_world_pack.gdc': b'code', 'project.binary': b'project',
                 'assets/ui/annual_chronicle/stone.cutout.webp': b'art'}
        imported = {}
        for name in paths + keep:
            key = '.godot/imported/' + Path(name).name + '-a.ctex'
            files[key] = b'texture'
            files[name + '.import'] = b'mapping'
            imported['res://' + key] = 'res://' + name
        boot, world = pack.partition(files, imported)
        for dest, source in imported.items():
            name = source.removeprefix('res://')
            self.assertIn(name + '.import', boot)
            self.assertIn(dest.removeprefix('res://'), world if name in paths else boot)
        self.assertEqual({**boot, **world}, files)

    def test_shell_size_and_cache(self):
        html = b'"fileSizes":{"ProjectKeynes.pck":100}'
        worker = b'''const CACHE_VERSION = '1797301793|30241841';\nconst CACHEABLE_FILES = ["ProjectKeynes.pck","other"];'''
        updated, sw = pack.shell(html, worker, 100, b'abc', 'e' * 64)
        self.assertIn(b'"ProjectKeynes.pck":3', updated)
        self.assertIn(b'world_visuals.pck?v=' + b'e' * 64, sw)
        for h, w in [(html * 2, worker), (html, worker * 2), (html, b''),
                     (html.replace(b'100', b'1000'), worker), (html, worker.replace(b'1797301793|30241841', b'other'))]:
            with self.assertRaises(ValueError):
                pack.shell(h, w, 100, b'abc', 'e' * 64)

    def test_malformed_and_pre_split_rejected(self):
        for name in ('../escape', 'res://wrong', 'scripts//x', 'a\\b', 'world_visuals.sha256'):
            with self.assertRaises(ValueError):
                pack.partition({name: b'x'}, {})
        with self.assertRaises(ValueError):
            pack.partition({'project.binary': b'x'}, {})

    def test_roundtrip_and_reject_unsupported_pack(self):
        with TemporaryDirectory() as folder:
            path = Path(folder) / 'test.pck'
            header = struct.pack('<4s5IQQ', b'GDPC', 3, 4, 6, 2, 2, 112, 0).ljust(112, b'\0')
            files = {'project.binary': b'\x01', 'scripts/game/web_world_pack.gdc': b'code',
                     'assets/ui/annual_chronicle/stone.cutout.webp': b'art',
                     '.godot/imported/cover.ctexarray': b'texture',
                     'assets/textures/resource_art/cover_albedo.png.import':
                         b'path.s3tc="res://.godot/imported/cover.ctexarray"'}
            raw = pack.write(path, header, files)
            _, restored, imported = pack.unpack(path)
            boot, world = pack.partition(restored, imported)
            self.assertEqual(len(world), 2)
            self.assertFalse(set(boot) & set(world))
            self.assertEqual({**boot, **world}, files)
            for offset in (4, 20, len(raw) - 4):
                damaged = bytearray(raw)
                damaged[offset] ^= 1
                path.write_bytes(damaged)
                with self.assertRaises(ValueError):
                    pack.unpack(path)

    def test_game_flow_and_build(self):
        root = Path(pack.__file__).parents[1]
        flow = (root / 'Project/project-keynes/scripts/game/game_flow_service.gd').read_text('utf8')
        self.assertIn('if _world_pack.mounted:', flow)
        after = flow.split('await _world_pack.ensure')[1].split('request = ResourceRequest.new')[0]
        self.assertIn('if id != _transition_id:', after)
        self.assertIn('world_pack_failed', after)
        build = (root / 'scripts/Build-Web.cmd').read_text('utf8')
        self.assertLess(build.index('web_world_pack.py'), build.index('web_manifest.py" write'))
