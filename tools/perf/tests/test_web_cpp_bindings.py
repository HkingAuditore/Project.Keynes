import hashlib
import json
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

from tools import patch_web_pack as loader


class WebCppBindings(unittest.TestCase):
    names = '__main_argc_argv _Z1a _Z1b fn _Z1c'
    block = (''.join(f'var {k}=pkEarly("{k}");' for k in
                     ('_main', '__Z1a', '__Z1b', '_fn', '__Z1c', 'wasmTable')) +
             'function pkEarly(k){return Module[k]=makeInvalidEarlyAccess(k)}'
             'function assignWasmExports(wasmExports){'
             'function pkWrap(k,n){return Module["_"+k]=createExportWrapper(k,n)}'
             f'for(const pkName of "{names}".split(" "))'
             '{assert(typeof wasmExports[pkName]!="undefined","missing Wasm export: "+pkName)}'
             '_main=Module["_main"]=createExportWrapper("__main_argc_argv",2);'
             '__Z1a=pkWrap("_Z1a",1);__Z1b=pkWrap("_Z1b",12);_fn=pkWrap("fn",0);'
             '__Z1c=Module["__Z1c"]=wasmExports["_Z1c"].value}')
    text = block + 'var wasmImports;function assignWasmImports(){}'

    def test_release_flags(self):
        build = (Path(loader.__file__).parents[1] / 'scripts/Build-Web.cmd').read_text('utf8')
        args = next(line for line in build.splitlines() if 'patch_web_pack.py' in line)
        self.assertIn('--compact-exports', args)
        self.assertIn('--group-cpp-bindings', args)

    def test_pinned_only_and_no_local_reads(self):
        self.assertEqual(loader.group_cpp_bindings(self.text), self.text)
        with patch.object(loader, '_CPP_SHA256', hashlib.sha256(self.block.encode()).hexdigest()):
            for other in (self.text * 2, self.text + 'use(__Z1a)', 'let pkNames;' + self.text,
                          self.text.replace('_Z1a', '_Z1d'), self.text.replace('pkWrap', 'changed')):
                self.assertEqual(loader.group_cpp_bindings(other), other)

    def test_binding_sequence_and_rejected_export(self):
        with patch.object(loader, '_CPP_SHA256', hashlib.sha256(self.block.encode()).hexdigest()):
            result = loader.group_cpp_bindings(self.text)
            self.assertNotIn('var __Z1a=', result)
            self.assertEqual(loader.group_cpp_bindings(result), result)
        subprocess.run(['node', '-e', '''
const eq = require('node:assert/strict');
function run(code, omit) {
    const events=[];
    const mod=new Proxy({}, {set(obj,k,v){events.push([k,v]);obj[k]=v;return true}});
    const exports={__main_argc_argv:1,_Z1a:1,_Z1b:1,fn:1,_Z1c:{value:19}};
    if(omit) delete exports._Z1b;
    const f=new Function('Module','makeInvalidEarlyAccess','createExportWrapper','assert','x',
        code+';assignWasmExports(x);return [_main,_fn]');
    try {events.push(f(mod,k=>'early:'+k,(k,n)=>[k,n],eq,exports))}
    catch(e) {if(!omit)throw e;events.push(e.message)}
    return events;
}
''' + f'const a={json.dumps(self.text)},b={json.dumps(result)};' + '''
for(const omit of [false,true]) eq.deepEqual(run(a,omit),run(b,omit));
eq.equal(run(b,true).at(-1),'missing Wasm export: _Z1b');
'''], check=True)
