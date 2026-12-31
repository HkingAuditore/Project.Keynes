import json
import subprocess
import tempfile
import unittest
from pathlib import Path

from tools import web_dual as dual


class DualWebTests(unittest.TestCase):
    def test_browser_selection(self):
        js = dual.SELECTOR.read_text('utf8')
        subprocess.run(['node', '-e', js + """
const assert = require('node:assert/strict');
const env = {isSecureContext:true, crossOriginIsolated:true, WebAssembly, Atomics, SharedArrayBuffer, Worker:function(){}, fetch(){}};
function pick(overrides, request='auto'){return pkChooseRuntime({...env,...overrides},request)}
assert.equal(pick({}), 'standard');
assert.equal(pick({},'compat'),'compat');
assert.equal(pick({},'unknown'),'standard');
for (const failure of [{crossOriginIsolated:false},{Worker:undefined},{Atomics:undefined},{SharedArrayBuffer:undefined},
    {WebAssembly:{Memory:class{constructor(){throw Error()}}}}]) {
    assert.equal(pick(failure),'compat');
    assert.equal(pick(failure,'standard'),'compat');
}
assert.throws(()=>pick({isSecureContext:false}), /HTTPS/);
assert.throws(()=>pick({WebAssembly:undefined}), /WebAssembly/);
assert.throws(()=>pick({fetch:undefined}), /Fetch/);
"""], check=True)

    def test_preserve_shared_pck_and_remove_static_engine_requests(self):
        cfg = {'executable': 'ProjectKeynes', 'gdextensionLibs': [dual.module('release')],
               'fileSizes': {'ProjectKeynes.pck': 42, 'ProjectKeynes.wasm': 20},
               'serviceWorker': 'ProjectKeynes.service.worker.js', 'args': ['--test']}
        source = ('<link rel="preload" as="fetch" href="ProjectKeynes.wasm" crossorigin>'
                  '<script src="ProjectKeynes.js"></script><script>const GODOT_CONFIG = '
                  + json.dumps(cfg) + ';const GODOT_THREADS_ENABLED = true;'
                  'const engine = new Engine(GODOT_CONFIG);</script><script src="pk_web_watchdog.js"></script>')
        html = dual.patch_html(source, 'release', 91)
        self.assertNotIn('<script src="ProjectKeynes.js"', html)
        self.assertNotIn('href="ProjectKeynes.wasm"', html)
        self.assertIn('pk_web_watchdog.js', html)
        inline = json.loads(html.split('pkStartWeb(GODOT_CONFIG,')[1].split(');')[0])
        self.assertEqual(inline['mainPack'], 'ProjectKeynes.pck')
        self.assertEqual(inline['gdextensionLibs'], [dual.module('release', True)])
        self.assertEqual(inline['fileSizes'], {'ProjectKeynes.pck': 42, 'PKCompat.wasm': 91})
        self.assertEqual(inline['args'], cfg['args'])
        with self.assertRaises(ValueError):
            dual.patch_html(source, 'debug', 1)
        with self.assertRaises(ValueError):
            dual.patch_html(html, 'release', 1)

    def test_reject_wrong_build(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'ProjectKeynes.html').write_text('not a Godot export')
            with self.assertRaises(ValueError):
                dual.patch_html('not a Godot export', 'release', 10)
            with self.assertRaises(ValueError):
                dual.patch_worker('unexpected template', 'abc', ['x.js'])

    def test_cache_does_not_prefetch_the_other_engine(self):
        worker = """const CACHE_VERSION = 'aaaa';
const CACHED_FILES = ["ProjectKeynes.html","ProjectKeynes.js","ProjectKeynes.audio.worklet.js"];
const CACHEABLE_FILES = ["ProjectKeynes.pck","ProjectKeynes.wasm"];
const FULL_CACHE = CACHED_FILES.concat(CACHEABLE_FILES);
const isCacheable = FULL_CACHE.some((v) => v === local);
"""
        out = dual.patch_worker(worker, 'abc', ['PKCompat.js', 'PKCompat.wasm'])
        eager = json.loads(out.split('const CACHED_FILES = ')[1].split(';')[0])
        self.assertEqual(eager, ['ProjectKeynes.html'])
        self.assertIn('PKCompat.js', out)
        self.assertIn('ProjectKeynes.js', out)
        self.assertIn('local.split("?")[0]', out)
        self.assertIn("CACHE_VERSION = 'abc'", out)

    def test_versioned_urls_and_refusals(self):
        js = dual.SELECTOR.read_text('utf8')
        subprocess.run(['node', '-e', js + """
const assert = require('node:assert/strict');
const versions = {'libdots_ext.web.template_release.wasm32.wasm': 'cd870505f989'};
assert.equal(
    pkVersionedUrl('libdots_ext.web.template_release.wasm32.wasm', versions),
    'libdots_ext.web.template_release.wasm32.wasm?v=cd870505f989'
);
assert.equal(
    pkVersionedUrl('libdots_ext.web.template_release.wasm32.wasm?v=old', versions),
    'libdots_ext.web.template_release.wasm32.wasm?v=old'
);
assert.equal(pkVersionedUrl('unknown.wasm', versions), 'unknown.wasm');
const seen = [];
const env = {
    location: {href: 'https://example.com/web-debug/ProjectKeynes.html'},
    fetch(input) { seen.push(typeof input === 'string' ? input : input.url); return Promise.resolve('ok'); }
};
pkInstallVersionedFetch(env, versions);
env.fetch('libdots_ext.web.template_release.wasm32.wasm');
env.fetch('https://example.com/web-debug/libdots_ext.web.template_release.wasm32.wasm?nocache=1');
env.fetch('https://other.example/web-debug/libdots_ext.web.template_release.wasm32.wasm');
env.fetch('other.wasm');
assert.deepEqual(seen, [
    'https://example.com/web-debug/libdots_ext.web.template_release.wasm32.wasm?v=cd870505f989',
    'https://example.com/web-debug/libdots_ext.web.template_release.wasm32.wasm?nocache=1',
    'https://other.example/web-debug/libdots_ext.web.template_release.wasm32.wasm',
    'other.wasm',
]);
"""], check=True)

