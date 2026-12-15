from pathlib import Path
import hashlib
import unittest
from tempfile import TemporaryDirectory
import struct
from tools import web_world_pack as pack


class WorldPackTests(unittest.TestCase):
    def test_terrain_pack_is_independent_and_optional_offline(self):
        header = struct.pack('<4s5IQQ', b'GDPC', 3, 4, 6, 2, 2, 112, 0).ljust(112, b'\0')
        materials = {f'assets/textures/loading_prebaked_v1/material_1024_{i}.res': bytes([i])
                     for i in range(4)}
        world = {'assets/textures/loading_prebaked_v1/noise_rgba.res': b'noise'}
        boot = {'project.binary': b'settings', 'scripts/game/web_world_pack.gdc': b'code'}
        worker = b'''const CACHE_VERSION = '1797301793|30241841';
const CACHED_FILES = ["ProjectKeynes.html"];
const CACHEABLE_FILES = ["ProjectKeynes.pck","other"];
const FULL_CACHE = CACHED_FILES.concat(CACHEABLE_FILES);
if (isCacheable) { cache.put(event.request, response.clone()); }
const isCacheable = FULL_CACHE.some((v) => v === local);
let cached = await cache.match(event.request);
const fullCache = await Promise.all(FULL_CACHE.map((name) => cache.match(name)));'''
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            def export(materials):
                old = pack.write(folder / pack.MAIN, header, {**boot, **world, **materials})
                (folder / pack.HTML).write_bytes(b'"ProjectKeynes.pck":' + str(len(old)).encode() + b'}')
                (folder / pack.WORKER).write_bytes(worker)
                pack.split(folder)

            export(materials)
            terrain = folder / 'terrain_materials.pck'
            self.assertEqual(pack.unpack(terrain)[1], materials)
            self.assertEqual(pack.unpack(folder / pack.WORLD)[1], world)
            world_hash = hashlib.sha256((folder / pack.WORLD).read_bytes()).hexdigest().encode()
            terrain_hash = hashlib.sha256(terrain.read_bytes()).hexdigest().encode()
            self.assertEqual(pack.unpack(folder / pack.MAIN)[1], {
                **boot, 'world_visuals.sha256': world_hash, 'terrain_materials.sha256': terrain_hash})
            sw = (folder / pack.WORKER).read_bytes()
            self.assertIn(b'world_visuals.pck?v=' + world_hash, sw)
            self.assertNotIn(b'terrain_materials.pck', sw.split(b'const FULL_CACHE')[0])
            self.assertIn(b'terrain_materials.pck?v=' + terrain_hash, sw)
            self.assertIn(b'Promise.all(FULL_CACHE.map(', sw)
            self.assertIn(b"event.request.cache === 'reload' ? null : await cache.match(event.request)", sw)
            self.assertIn(b'if (isCacheable && response.ok)', sw)
            self.assertNotIn(b'&retry=', (Path(pack.__file__).parents[1] /
                'Project/project-keynes/scripts/game/web_world_pack.gd').read_bytes())
            materials['assets/textures/loading_prebaked_v1/material_1024_2.res'] = b'new'
            export(materials)
            upgraded = (folder / pack.WORKER).read_bytes()
            self.assertNotEqual(sw.splitlines()[0], upgraded.splitlines()[0])
            self.assertNotIn(terrain_hash, upgraded)
            materials.pop('assets/textures/loading_prebaked_v1/material_1024_2.res')
            with self.assertRaises(ValueError):
                export(materials)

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
        with self.assertRaises(ValueError):
            pack.shell(html, worker, 100, b'abc', 'e' * 64, 'f' * 64)
        for h, w in [(html * 2, worker), (html, worker * 2), (html, b''),
                     (html.replace(b'100', b'1000'), worker), (html, worker.replace(b'1797301793|30241841', b'other'))]:
            with self.assertRaises(ValueError):
                pack.shell(h, w, 100, b'abc', 'e' * 64)

    def test_malformed_and_pre_split_rejected(self):
        for name in ('../escape', 'res://wrong', 'scripts//x', 'a\\b', 'world_visuals.sha256',
                     'terrain_materials.sha256'):
            with self.assertRaises(ValueError):
                pack.partition({name: b'x', 'project.binary': b'project',
                                'scripts/game/web_world_pack.gdc': b'code',
                                'assets/textures/loading_prebaked_v1/noise_rgba.res': b'world'}, {})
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
