from pathlib import Path
from fnmatch import fnmatchcase
import unittest
import re

ROOT = Path(__file__).resolve().parents[3]
PROJECT = ROOT / 'Project/project-keynes'


class PortableVisualPayload(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        pattern = re.compile(r"""\bpreload\s*\(\s*["']res://(assets/[^"']+)["']""")
        cls.preloads = [(script, pattern.findall(script.read_text(encoding='utf8')))
                        for script in (PROJECT / 'scripts').rglob('*.gd')]

    def test_web_canvas_upload_capacity(self):
        config = (PROJECT / 'project.godot').read_text(encoding='utf8')
        rendering = config.split('[rendering]')[1].split('[')[0]
        # Web only. Keep headroom for the loading screen and dense UI batches.
        self.assertEqual([line for line in rendering.splitlines() if 'item_buffer_size' in line],
                         ['gl_compatibility/item_buffer_size.web=4096'])

    def test_web_canopy_prototype_is_opt_in(self):
        settings = PROJECT / 'scripts/rendering/renderer_detail_settings.gd'
        self.assertIn('forest_canopy_prototype_enabled: bool = false', settings.read_text('utf8'))
        for folder, pattern in [('scenes', '*.tscn'), ('data', '*.tres')]:
            for resource in (PROJECT / folder).rglob(pattern):
                self.assertNotRegex(resource.read_text('utf8'), r'forest_canopy_prototype_enabled\s*=\s*true', str(resource))
        config = (PROJECT / 'export_presets.cfg').read_text('utf8')
        for platform in ('Windows Desktop', 'Android', 'Web', 'iOS Coast Pan'):
            block = config.split(f'name="{platform}"')[1].split('[preset.')[0]
            filters = re.search(r'exclude_filter="([^"]*)"', block)[1].split(',')
            for part in ('albedo', 'aux'):
                path = f'assets/textures/resource_art/forest_canopy_{part}_tiles.png'
                self.assertTrue((PROJECT / path).is_file())
                self.assertEqual(any(fnmatchcase(path, f.strip()) for f in filters), platform == 'Web', path)

    def test_only_inactive_assets_are_filtered(self):
        config = (PROJECT / 'export_presets.cfg').read_text(encoding='utf8')
        for platform in ('Android', 'Web', 'iOS Coast Pan'):
            block = config.split(f'name="{platform}"')[1].split('[preset.')[0]
            filters = re.search(r'exclude_filter="([^"]*)"', block)[1].split(',')
            def excluded(path):
                return any(fnmatchcase(path, pattern.strip()) for pattern in filters)
            for path in ['textures/resource_art/cover_normal.png',
                         'textures/cloud_shadow/cloud_noise_rgba.res',
                         'textures/cloud_shadow/cloud_shadow_base_rgba.res',
                         'ui/paper_hud/skin_source.png', 'military/codex/preview_units.png']:
                with self.subTest(platform=platform, path=path):
                    self.assertTrue(excluded('assets/' + path))
            for path in ['ui/annual_chronicle/chronicle_pencil_scene.png',
                         'ui/annual_chronicle/chronicle_chapter_emblems.png',
                         'textures/terrain_micro_data.png', 'textures/loading_prebaked_v1/noise_rgba.res',
                         'textures/resource_art/cover_albedo.png',
                         'textures/resource_art/crown_normal.png', 'vfx/trade/vehicles_topdown_v2.png']:
                with self.subTest(platform=platform, path=path):
                    self.assertTrue((PROJECT / 'assets' / path).is_file())
                    self.assertFalse(excluded('assets/' + path))
            # All eagerly loaded files must ship. A branch that never opens a
            # dialog still fails compilation when its preloads are missing.
            for script, paths in self.preloads:
                for path in paths:
                    with self.subTest(platform=platform, script=script.name, path=path):
                        self.assertFalse(excluded(path))
            # Native mobile uses 512. Web LOW loads nothing and upgrades use 1024.
            for tier in (512, 1024):
                for layer in range(4):
                    path = f'assets/textures/loading_prebaked_v1/material_{tier}_{layer}.res'
                    with self.subTest(platform=platform, path=path):
                        self.assertTrue((PROJECT / path).is_file())
                        shipped = 1024 if platform == 'Web' else 512
                        self.assertEqual(excluded(path), tier != shipped)
        view = (PROJECT / 'scripts/ui/components/annual_report/annual_cover_view.gd').read_text(encoding='utf8')
        primary, fallback = view.split('_model.get("art_path"', 1)
        self.assertIn('load(pencil_path) as Texture2D', primary)
        self.assertIn('full.atlas = pencil', primary)
        self.assertIn('full.region = Rect2(Vector2.ZERO, pencil.get_size())', primary)
        self.assertIn('return full', primary)
        self.assertIn('load(path)', fallback)

    def test_web_import_preserves_authored_atlas_and_nine_patch(self):
        import shutil
        import struct
        import tempfile
        from types import SimpleNamespace
        from unittest.mock import patch
        from tools import web_tex_downgrade as web

        with tempfile.TemporaryDirectory() as temp:
            project = Path(temp) / 'project'
            folder = project / 'assets/icons/paper'
            folder.mkdir(parents=True)
            for item in ('ui_states_01.png', 'ui_states_01.png.import', 'population_heart.tres'):
                shutil.copy2(PROJECT / 'assets/icons/paper' / item, folder)
            atlas = folder / 'population_heart.tres'
            patch_scene = folder / 'panel.tscn'
            patch_scene.write_text('[gd_scene format=3]\n'
                '[ext_resource type="Texture2D" path="res://assets/icons/paper/ui_states_01.png" id="1"]\n'
                '[node name="Panel" type="NinePatchRect"]\ntexture = ExtResource("1")\n'
                'patch_margin_left = 32\n', encoding='utf8')
            original = {p: p.read_bytes() for p in (atlas, patch_scene)}
            imp = web.collect_imports(str(project))[0]
            def fake_import(side):
                for dest in imp.dests:
                    target = project / dest.removeprefix('res://')
                    target.parent.mkdir(exist_ok=True, parents=True)
                    target.write_bytes(struct.pack('<4sIII20xIHH', b'GST2', 1, side, side, 0,
                                                   side, side) + bytes(side * 1024))
            fake_import(1254)
            args = SimpleNamespace(project=str(project), repo=temp, godot='', no_import=False, only=[])
            with patch.dict('os.environ', {}, clear=True), patch.object(web, 'KEEP_LAYOUT_RESOLUTION', False), \
                    patch.object(web, 'find_godot', return_value='godot'), \
                    patch.object(web, '_stage_resized_sources', return_value=[]), \
                    patch.object(web, 'run_import', side_effect=lambda *_: fake_import(512)):
                self.assertEqual(web.cmd_begin(args, str(Path(temp) / 'state')), 0)
            for dest in imp.dests:
                with (project / dest.removeprefix('res://')).open('rb') as stream:
                    self.assertEqual(web.ctex_dimensions(stream), ((1254, 1254), (512, 512)))
            for path, expected in original.items():
                with self.subTest(file=path.name):
                    self.assertEqual(path.read_bytes(), expected)

    def test_web_precompress_uses_current_manifest(self):
        script = (ROOT / 'scripts/Build-Web.cmd').read_text(encoding='utf8')
        self.assertLess(script.index('web_manifest.py" write'),
                        script.index('serve_web.py" --precompress'))

    def test_web_release_uses_stronger_brotli_with_same_decoder_window(self):
        from tempfile import TemporaryDirectory
        from unittest.mock import patch
        from tools import serve_web

        script = (ROOT / 'scripts/Build-Web.cmd').read_text(encoding='utf8')
        quality = int(script.split('--precompress-quality ')[1].split()[0])
        with TemporaryDirectory() as temp, patch.object(serve_web, '_brotli') as br:
            root = Path(temp)
            br.compress.return_value = b'wire'
            for name in ('engine.wasm', 'loader.js', 'game.pck', 'menu.png'):
                (root / name).write_bytes(name.encode())
            self.assertEqual(serve_web.run_precompress(root, quality, 9), 0)
            self.assertEqual({c.args[0]: c.kwargs for c in br.compress.call_args_list}, {
                b'engine.wasm': {'quality': 11, 'lgwin': 22},
                b'loader.js': {'quality': 11, 'lgwin': 22},
                b'game.pck': {'quality': 11, 'lgwin': 22},
            })
            self.assertFalse((root / 'menu.png.br').exists())

    def test_web_cover_keeps_first_mip_and_independent_layers(self):
        import tempfile
        from unittest.mock import patch
        from PIL import Image
        from tools import web_tex_downgrade as web

        with tempfile.TemporaryDirectory() as temp, patch.dict('os.environ', {}, clear=True):
            path = Path(temp) / 'assets/textures/resource_art/cover_albedo.png'
            path.parent.mkdir(parents=True)
            image = Image.new('RGBA', (4, 64))
            for layer in range(16):
                image.putpixel((0, layer * 4), (2, layer * 4, 254, 0))
            image.save(path)
            entry, = web._stage_resized_sources(temp, temp)
            with Image.open(entry['resized_path']) as result:
                self.assertEqual(result.size, (2, 32))
                for layer in range(16):
                    self.assertEqual(result.getpixel((0, layer * 2)), (1, layer, 64, 0))
            with patch.dict('os.environ', {'PK_WEB_RESOURCE_ART_SCALE': '0.25'}):
                entry, = web._stage_resized_sources(temp, temp)
                self.assertEqual(entry['dims_after'], [1, 16])
            with patch.dict('os.environ', {'PK_WEB_RESOURCE_ART_SCALE': '1'}):
                self.assertEqual(web._collect_resize_targets(temp), [])
            Image.new('RGBA', (3, 48)).save(path)
            with self.assertRaisesRegex(RuntimeError, '16'):
                web._stage_resized_sources(temp, temp)

    def test_vehicle_web_keeps_original_mip_samples(self):
        import tempfile
        from unittest.mock import patch
        from PIL import Image
        from tools import web_tex_downgrade as web

        with tempfile.TemporaryDirectory() as temp, patch.dict('os.environ', {}, clear=True):
            root = Path(temp)
            path = root / 'assets/vfx/trade/vehicles_topdown_v2.png'
            path.parent.mkdir(parents=True)
            # Distinguish 2x2 round-to-nearest at each level from a single
            # 4x4 average, premultiplied alpha and cross-layer filtering.
            img = Image.new('RGBA', (8, 24))
            for row in range(6):
                for col in range(2):
                    for dx, dy in ((0, 0), (2, 0)):
                        img.putpixel((col * 4 + dx, row * 4 + dy), (2, 8 * (row * 2 + col), 254, 0))
            img.save(path)
            entry, = web._stage_resized_sources(temp, temp)
            with Image.open(entry['resized_path']) as result:
                self.assertEqual(result.size, (2, 6))
                for i in range(12):
                    self.assertEqual(result.getpixel((i % 2, i // 2)), (1, i, 32, 0))
            Image.new('RGBA', (8, 30)).save(path)
            with self.assertRaisesRegex(RuntimeError, '4 的倍数'):
                web._stage_resized_sources(temp, temp)
            with patch.dict('os.environ', {'PK_WEB_TRADE_VEHICLE_SCALE': '1'}):
                self.assertEqual(web._collect_resize_targets(temp), [])

    def test_annual_pencil_cover_uses_full_canvas(self):
        # AnnualCoverView skips the runtime alpha scan for this illustration only.
        from PIL import Image
        path = PROJECT / 'assets/ui/annual_chronicle/chronicle_pencil_scene.png'
        with Image.open(path) as image:
            self.assertEqual(image.convert('RGBA').getchannel('A').getbbox(),
                             (0, 0, image.width, image.height))

    def test_narrative_crops_are_not_scaled_twice(self):
        from tools.web_tex_downgrade import ImportFile, policy_for
        folder = PROJECT / 'assets/ui/annual_chronicle'
        crops = sorted(folder.glob('*_cutout.tres'))
        self.assertEqual(len(crops), 11)
        for crop in crops:
            source = crop.name.removesuffix('_cutout.tres') + '.png'
            path = 'res://assets/ui/annual_chronicle/' + source
            self.assertIn(path, crop.read_text(encoding='utf8'))
            imp = ImportFile.load(path, str(folder / (source + '.import')))
            with self.subTest(image=source):
                self.assertFalse(policy_for(path, imp.params, imp.importer, imp)[0])
        enabled = (PROJECT / 'project.godot').read_text(encoding='utf8')
        self.assertIn('res://addons/narrative_art_export/plugin.cfg', enabled)

    def test_web_material_tiers(self):
        script = (ROOT / 'scripts/Build-Web.cmd').read_text(encoding='utf8')
        def default(tier):
            return int(re.search(fr'set "PK_WEB_TERRAIN_STUB_{tier}=(\d+)"', script)[1])
        self.assertGreaterEqual(default(1024), 384)
        self.assertNotIn('set "PK_WEB_SHRINK_TERRAIN_MATERIALS=1"', script)
        self.assertNotIn('PK_WEB_TERRAIN_STUB_512=', script)
        from tools.web_tex_downgrade import active_res_stub_targets, active_res_stub_sizes
        from unittest.mock import patch
        with patch.dict('os.environ', {'PK_WEB_TERRAIN_STUB_1024': str(default(1024))}, clear=True):
            self.assertEqual(active_res_stub_sizes(), '1024')
            self.assertEqual(active_res_stub_targets(), [
                f'assets/textures/loading_prebaked_v1/material_1024_{i}.res' for i in range(4)])
        self.assertNotIn('web_cloud_shadow_shrink.gd', script)

    def test_web_quality_preserves_authored_exceptions(self):
        from tools.web_tex_downgrade import policy_for
        for image, quality in [('ui/tabletop/smith.webp', '0.55'),
                               ('vfx/sprite.png', '0.90'),
                               ('textures/resource_art/cover_albedo.png', '0.90'),
                               ('textures/resource_art/crown_normal.png', '0.92')]:
            with self.subTest(image=image):
                rules, _ = policy_for('res://assets/' + image, {}, 'texture')
                self.assertEqual(rules['compress/lossy_quality'], quality)
        for image in ['textures/terrain_micro_data.png', 'textures/weather/snow.png']:
            self.assertFalse(policy_for('res://assets/' + image, {}, 'texture')[0])


    def test_script_compression_is_confined_to_editor_tools(self):
        config = (PROJECT / 'project.godot').read_text(encoding='utf8')
        # `editor` also applies when launching the game from the editor. A
        # global override would put expensive compression on save operations.
        levels = [line for line in config.splitlines()
                  if line.startswith('formats/zstd/compression_level')]
        self.assertEqual(levels, ['formats/zstd/compression_level.editor_hint=19'])
        self.assertIn(levels[0], config.split('[compression]', 1)[1].split('[', 1)[0].splitlines())
        presets = (PROJECT / 'export_presets.cfg').read_text(encoding='utf8')
        web = presets.split('name="Web"', 1)[1].split('[preset.', 1)[0]
        self.assertIn('script_export_mode=2', web.splitlines())

    def test_web_worker_budget(self):
        config = (PROJECT / 'export_presets.cfg').read_text(encoding='utf8')
        web = config.split('name="Web"', 1)[1].split('.options]', 1)[1].split('[preset.', 1)[0]
        self.assertIn('variant/thread_support=true', web.splitlines())
        sizes = {name: int(value) for name, value in re.findall(
            r'^threads/(\w+)_pool_size=(\d+)$', web, re.MULTILINE)}
        # World generation used eight workers outside the Godot pool. Keep
        # a spare without paying for more than twelve resident JS workers.
        self.assertGreaterEqual(sizes['godot'], 3)
        self.assertGreaterEqual(sizes['emscripten'] - sizes['godot'], 9)
        self.assertLessEqual(sizes['emscripten'], 12)

    def test_web_render_log_requires_real_worker_and_valid_draws(self):
        from tools.perf.check_web_render_log import failures
        start = '[runtime-worker] production ACTIVE started mask=4095 auto_pod=true inline=false web_worker=true'
        done = '[autotest] autotest_pass {"day":20}'
        clean = start + '\n' + done
        self.assertEqual(failures(clean), [])
        for bad in ['Tried to spawn a new thread, but the thread pool is exhausted.\n' + clean,
                    start, done, clean.replace('inline=false', 'inline=true'),
                    start + '\n' + clean, 'GL_INVALID_OPERATION\n' + clean,
                    'SCRIPT ERROR\n' + clean, 'SHADER ERROR\n' + clean,
                    '[runtime-worker-fault] code=regime_modifier_definition_unknown\n' + clean,
                    'falling back to native_daily_inline\n' + clean, 'autotest_fail\n' + clean]:
            with self.subTest(bad=bad):
                self.assertTrue(failures(bad))
