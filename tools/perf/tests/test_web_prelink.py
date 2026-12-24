import hashlib
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from tools import web_prelink as hints


class PrelinkTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.out = self.root / 'out'
        self.out.mkdir()
        self.loader = self.out / 'ProjectKeynes.js'
        self.original = ('function pkFragmentHash(){return 0}\n'
                         'var _emscripten_glShaderSource=()=>{' + hints.HOOK + '}')
        self.loader.write_text(self.original, 'utf8')
        pins = {}
        for mode in ('desktop', 'mobile'):
            data = mode.encode()
            (self.root / f'pk_{mode}.json').write_bytes(data)
            pins[mode] = hashlib.sha256(data).hexdigest()
        mock = patch.object(hints, 'PINS', pins)
        mock.start()
        self.addCleanup(mock.stop)

    def test_stale_or_unstamped_captures_are_refused(self):
        project = self.root / 'project'
        (project / 'shaders').mkdir(parents=True)
        with self.assertRaises(ValueError):
            hints.source_digest(project)
        shader = project / 'shaders' / 'a.gdshader'
        shader.write_text('// note\nvoid fragment() {}\n', 'utf8')
        self.assertIn('no source stamp', hints.stale_reason(self.root, project))
        stamp = self.root / hints.STAMP
        stamp.write_text('not-a-digest', 'utf8')
        self.assertIn('changed', hints.stale_reason(self.root, project))
        stamp.write_text(hints.source_digest(project) + '\n', 'utf8')
        shader.write_bytes(b'// other note\r\nvoid fragment() {}\r\n')
        self.assertEqual(hints.stale_reason(self.root, project), '')
        shader.write_text('// note\nvoid fragment() { COLOR.r = 0.0; }\n', 'utf8')
        self.assertIn('changed', hints.stale_reason(self.root, project))
        stamp.write_text(hints.source_digest(project), 'utf8')
        shader.write_text('#define A\n', 'utf8')
        stamp.write_text(hints.source_digest(project), 'utf8')
        shader.write_text('# define B\n', 'utf8')
        self.assertIn('changed', hints.stale_reason(self.root, project))
        stamp.write_text(hints.source_digest(project), 'utf8')
        (project / 'shaders' / 'new.gdshaderinc').write_text('float x;', 'utf8')
        self.assertIn('changed', hints.stale_reason(self.root, project))

    def test_rejects_unknown_and_duplicate_templates(self):
        for text in ('', self.original * 2, self.original.replace('var _emscripten', 'let _emscripten')):
            self.loader.write_text(text, 'utf8')
            with self.assertRaises(ValueError):
                hints.install(self.loader, self.root)
            self.assertEqual(self.loader.read_text('utf8'), text)

    def test_corrupt_second_capture_leaves_export_untouched(self):
        (self.root / 'pk_mobile.json').write_bytes(b'bad')
        with self.assertRaises(ValueError):
            hints.install(self.loader, self.root)
        self.assertEqual(list(self.out.iterdir()), [self.loader])
        self.assertEqual(self.loader.read_text('utf8'), self.original)

    def test_extended_pair_must_be_complete(self):
        captures = {mode: (mode + '_extended').encode() for mode in hints.PINS}
        pins = {mode: hashlib.sha256(data).hexdigest() for mode, data in captures.items()}
        with patch.object(hints, 'EXTENDED_PINS', pins):
            (self.root / 'pk_desktop.json').write_bytes(captures['desktop'])
            with self.assertRaises(ValueError):
                hints.install(self.loader, self.root)
            self.assertEqual(list(self.out.iterdir()), [self.loader])
            (self.root / 'pk_mobile.json').write_bytes(captures['mobile'])
            hints.install(self.loader, self.root)
            for mode, data in captures.items():
                self.assertEqual((self.out / f'pk_{mode}.json').read_bytes(), data)

    def test_menu_capture_requires_extended_mobile_and_exact_desktop(self):
        pins = {mode: hashlib.sha256(mode.encode()).hexdigest() for mode in ('menu', 'extended')}
        with patch.object(hints, 'MENU_DESKTOP_SHA256', pins['menu']), \
                patch.object(hints, 'EXTENDED_PINS', {'desktop': 'unused', 'mobile': pins['extended']}):
            (self.root / 'pk_desktop.json').write_bytes(b'menu')
            with self.assertRaises(ValueError):
                hints.install(self.loader, self.root)
            (self.root / 'pk_mobile.json').write_bytes(b'extended')
            (self.root / 'pk_desktop.json').write_bytes(b'menu-extra')
            with self.assertRaises(ValueError):
                hints.install(self.loader, self.root)
            (self.root / 'pk_desktop.json').write_bytes(b'menu')
            hints.install(self.loader, self.root)
            self.assertEqual((self.out / 'pk_desktop.json').read_bytes(), b'menu')

    def test_full_warmup_pair_must_be_complete_and_refuses_mismatch(self):
        captures = {mode: (mode + '_full_warmup').encode() for mode in hints.PINS}
        pins = {mode: hashlib.sha256(data).hexdigest() for mode, data in captures.items()}
        with patch.object(hints, 'FULL_WARMUP_PINS', pins):
            (self.root / 'pk_desktop.json').write_bytes(captures['desktop'])
            with self.assertRaises(ValueError):
                hints.install(self.loader, self.root)
            self.assertEqual(list(self.out.iterdir()), [self.loader])
            (self.root / 'pk_mobile.json').write_bytes(captures['mobile'])
            hints.install(self.loader, self.root)
            for mode, data in captures.items():
                self.assertEqual((self.out / f'pk_{mode}.json').read_bytes(), data)

    def test_install_and_refuse_double_patch(self):
        hints.install(self.loader, self.root, check=True)
        self.assertEqual(list(self.out.iterdir()), [self.loader])
        hints.install(self.loader, self.root)
        text = self.loader.read_text('utf8')
        self.assertIn(hints.START, text)
        self.assertNotIn('__desktop__', text)
        self.assertNotIn('__mobile__', text)
        for mode in ('desktop', 'mobile'):
            self.assertEqual((self.out / f'pk_{mode}.json').read_bytes(), mode.encode())
        with self.assertRaises(ValueError):
            hints.install(self.loader, self.root)

    def test_no_draw_or_wait_on_failed_hints(self):
        helper = Path(hints.__file__).with_name('web').joinpath('pk_prelink.js').read_text('utf8')
        subprocess.run(['node', '-e', r"""
const assert = require('node:assert/strict');
const vm = require('node:vm');
const helper = process.argv[1];
(async()=>{
 for (const test of ['ok','mobile','disabled','integrity','missing','late','unsupported','partial']) {
  let requests=0, linked=0, released=0, shaders=0, deleted=0;
  const gl={getExtension:()=>test==='unsupported'?null:{COMPLETION_STATUS_KHR:7},isContextLost:()=>false,
   createProgram:()=>({}),createShader:()=>{shaders++;return {}},shaderSource(){},compileShader(){},
   attachShader(){if(test==='partial')throw Error()},deleteShader(){deleted++},linkProgram(){linked++},
   flush(){},getProgramParameter(p,k){assert.equal(k,7);return true},deleteProgram(){released++}};
  let requested;
  const ctx=vm.createContext({window:{__pkIsMobileWeb:test==='mobile',location:{search:test==='disabled'?'?prelink=off':''}},
   Request:{prototype:{integrity:''}},URLSearchParams,performance,setTimeout,fetch:async(url,opts)=>{
    requests++;requested=url;if(test==='integrity')throw Error();
    if(test==='late')await new Promise(resolve=>setImmediate(resolve));
    return {ok:test!=='missing',json:async()=>[['a','b'],['c','d']]};}});
  vm.runInContext(helper,ctx);
  if(test!=='late')await new Promise(resolve=>setImmediate(resolve));
  await ctx.pkPrelink(gl);await new Promise(resolve=>setImmediate(resolve));await ctx.pkPrelink(gl);
  assert.equal(!!ctx.window.__pkTerrainPrelinkPending,false,test);
  assert.equal(requests,test==='disabled'?0:1,test);
  if(requests)assert.ok(requested.startsWith(test==='mobile'?'pk_mobile.json?':'pk_desktop.json?'));
  assert.equal(linked,['ok','mobile','late'].includes(test)?2:0,test);
  assert.equal(released,test==='partial'?1:linked,test);assert.equal(deleted,shaders);
 }
})().catch(e=>{console.error(e);process.exitCode=1});
""", helper], check=True)

    def test_terrain_pending_only_until_its_own_hint_completes(self):
        # The real Emscripten loader keeps pkFragmentHash inside the Godot factory.
        self.loader.write_text('''(function () {
            function pkFragmentHash() { return 0; }
            const GL = {shaders:[]}, shader = 0, pkBaseFragment = s => s;
            var _emscripten_glShaderSource=(GLctx,source)=>{''' + hints.HOOK + '''};
            window.compile = gl => _emscripten_glShaderSource(gl,'s');
        })();''', 'utf8')
        hints.install(self.loader, self.root)
        helper = self.loader.read_text('utf8')
        subprocess.run(['node', '-e', r"""
const assert = require('node:assert/strict');
const vm = require('node:vm');
(async () => {
 for (const test of ['ready', 'unrelated', 'lost', 'timeout', 'poll-failure']) {
  let now = 0, next = 0, deleted = 0, lost = false;
  const window = {__pkIsMobileWeb:true,location:{search:''}};
  const fragment = 'm'.repeat(test === 'unrelated' ? 74999 : 75000);
  const ctx = vm.createContext({window, Request:{prototype:{integrity:''}}, URLSearchParams,
   fetch: async () => ({ok:true,json:async()=>[['v',fragment],['v','ui']]}),
   performance:{now:()=>now},setTimeout: resolve => {next = resolve;}});
  const land = {};
  let i=0;
  const gl = {getExtension:()=>({COMPLETION_STATUS_KHR:7}),isContextLost:()=>lost,
   createProgram:()=>i++ === 0 ? land : {},createShader:()=>({}),shaderSource(){},compileShader(){},
   attachShader(){},deleteShader(){},linkProgram(){},flush(){},deleteProgram(){deleted++},
   getProgramParameter(p,k){assert.equal(k,7);if(test==='poll-failure')throw Error();
    return test !== 'timeout' && (p===land || now>=200);}};
  vm.runInContext(process.argv[1],ctx);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(window.__pkPrelink, undefined, test);
  gl.shaderSource = () => {};
  window.compile(gl);
  assert.equal(i, 0, test);
  window.__pkPrelink();
  assert.equal(window.__pkTerrainPrelinkPending, true, test);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(!!window.__pkTerrainPrelinkPending, test !== 'unrelated', test);
  lost = test === 'lost';
  now = test === 'timeout' ? 15001 : 100;
  next(); await new Promise(resolve=>setImmediate(resolve));
  assert.equal(!!window.__pkTerrainPrelinkPending,false,test);
  if(test==='ready'||test==='unrelated') {assert.equal(deleted,0);now=200;next();}
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(deleted,2,test);
 }
})().catch(e=>{console.error(e);process.exitCode=1});
""", helper], check=True)
