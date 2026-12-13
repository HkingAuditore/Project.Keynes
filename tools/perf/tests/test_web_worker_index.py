import hashlib
import shutil
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

from tools import patch_web_pack

ROOT = Path(__file__).resolve().parents[3]
HELPER = ROOT / 'tools/web/pk_worker_index.js'


class WebWorkerIndex(unittest.TestCase):
    def test_only_release_loader_is_patched(self):
        build = (ROOT / 'scripts/Build-Web.cmd').read_text('utf8')
        self.assertIn('--bound-heap-growth --worker-index', build)
        for text in ('', 'var updateTableMap=', 'var Godot=(()=>{unexpected})()'):
            self.assertEqual(patch_web_pack.worker_index(text), text)

    def test_complete_hook_set_or_no_change(self):
        markers = [
            'var updateTableMap=', 'sharedModules=msgData.sharedModules;',
            'dynamicLibraries,sharedModules,workerID:',
            'var metadata=getDylinkMetadata(binary);function loadModule(){',
            'updateTableMap(tableBase,metadata.tableSize);',
            'reportUndefinedSymbols();removeRunDependency("loadDylibs")',
            'var getFunctionAddress=func=>{', 'var removeFunction=index=>{',
        ]
        template = ';'.join(markers)
        digest = hashlib.sha256(template.encode()).hexdigest()
        with patch.object(patch_web_pack, '_RUNTIME_SHA256', digest):
            result = patch_web_pack.worker_index(template)
            self.assertIn('pkPlans=msgData.pkPlans', result)
            self.assertIn('pkIndex(libName,module,pkBytes,tableBase,metadata.tableSize,instance.exports);pkBytes=null', result)
            self.assertIn('pkLinking=false;removeRunDependency', result)
            self.assertIn(markers[-2] + 'pkFlush(func);', result)
            self.assertIn(markers[-1] + 'pkFlush();', result)
            self.assertEqual(patch_web_pack.worker_index(result), result)
            for marker in markers:
                ambiguous = template + '\n' + marker
                self.assertEqual(patch_web_pack.worker_index(ambiguous), ambiguous)
                altered = template.replace(marker, 'unsupported')
                self.assertEqual(patch_web_pack.worker_index(altered), altered)

    @unittest.skipUnless(shutil.which('node'), 'requires Node.js')
    def test_visible_slots_and_late_reverse_lookup(self):
        self.assertTrue(HELPER.exists(), 'Worker should not wrap every private side-module function at boot')
        script = HELPER.read_text('utf8') + r'''
const assert = require('node:assert/strict');
const str = s => [s.length,...Buffer.from(s)];
const sec = (id,data) => [id,data.length,...data];
// Imported function, exported function, private function. Repeated slots must
// resolve to their last index, as in Emscripten's original updateTableMap.
const code = sec(10,[3,2,0,11,2,0,11,2,0,11]);
const make = (base='__table_base') => new Uint8Array([0,97,115,109,1,0,0,0,
 ...sec(1,[1,96,0,0]),
 ...sec(2,[3,...str('env'),...str('cb'),0,0,...str('env'),...str(base),3,127,0,
    ...str('env'),...str('tab'),1,112,0,8]),
 ...sec(3,[3,0,0,0]),...sec(7,[2,...str('api'),0,1,...str('init'),0,3]),
 ...sec(9,[1,0,35,0,11,5,0,1,2,1,2]),...code]);
const bytes=make(), mod=new WebAssembly.Module(bytes);
const tab=new WebAssembly.Table({element:'anyfunc',initial:8});
const instance=new WebAssembly.Instance(mod,{env:{cb(){},__table_base:2,tab}});
assert.deepEqual(pkSlots(bytes,5,mod),[0,1,3]);
assert.equal(pkSlots(bytes,4,mod),null);
assert.equal(pkSlots(make('other'),5,new WebAssembly.Module(make('other'))),null);
// Truncate within the element list regardless of how many bodies follow it.
for(let missing=1;missing<=5;missing++){
    assert.equal(pkSlots(bytes.slice(0,-code.length-missing),5,mod),null);
}
assert.equal(pkSlots(new Uint8Array(20),5,mod),null);
assert.equal(pkSlots(mod,5,mod),null);
const name='ProjectKeynes.side.wasm', sharedModules={[name]:mod};
let ENVIRONMENT_IS_PTHREAD=false, functionsInTableMap=new WeakMap(), reads=0;
function updateTableMap(base,n){for(let i=base;i<base+n;i++){
 reads++;let item=tab.get(i);if(item)functionsInTableMap.set(item,i)}}
pkIndex(name,mod,bytes,2,5,instance.exports);
assert.equal(reads,3);
pkLinking=false;
// An exported entry point without a slot must still be a miss. Linking it
// may append a slot, but must not create wrappers for private functions.
pkFlush(instance.exports.init);
assert.equal(functionsInTableMap.get(instance.exports.init),undefined);
assert.equal(reads,3);
pkFlush(instance.exports.api);
assert.equal(reads,3);assert.equal(functionsInTableMap.get(instance.exports.api),5);
pkFlush(tab.get(4));assert.equal(reads,8);assert.equal(functionsInTableMap.get(tab.get(4)),6);
pkLinking=true;
ENVIRONMENT_IS_PTHREAD=true;functionsInTableMap=new WeakMap();reads=0;
pkIndex(name,mod,mod,2,5,instance.exports);
assert.equal(reads,3);assert.equal(functionsInTableMap.get(instance.exports.api),5);
assert.equal(functionsInTableMap.get(tab.get(2)),2);
pkFlush();assert.equal(reads,3);
pkLinking=false;pkFlush();pkFlush();assert.equal(reads,8);
assert.equal(functionsInTableMap.get(tab.get(4)),6);
pkLinking=true;reads=0;
pkIndex(name,new WebAssembly.Module(bytes),mod,2,5,instance.exports);
pkIndex(name,mod,mod,1,5,instance.exports);
pkIndex(name,mod,mod,2,4,instance.exports);
assert.equal(reads,14);
// Never trust the function name alone across module instances.
const other = new WebAssembly.Instance(mod,{env:{cb(){},__table_base:2,
    tab:new WebAssembly.Table({element:'anyfunc',initial:8})}});
pkIndex(name,mod,mod,2,5,instance.exports);
pkLinking=false;pkFlush(other.exports.api);assert.equal(reads,22);
'''
        subprocess.run(['node', '-e', script], check=True)
