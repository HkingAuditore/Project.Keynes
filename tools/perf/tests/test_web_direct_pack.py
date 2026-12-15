from pathlib import Path
import subprocess
import unittest

from tools import patch_web_pack as loader


class DirectPackTests(unittest.TestCase):
    def test_default_on_with_opt_out_release_flag(self):
        build = (Path(loader.__file__).parents[1] / 'scripts/Build-Web.cmd').read_text('utf8')
        line = next(line for line in build.splitlines() if 'patch_web_pack.py' in line)
        self.assertIn('set "DIRECT_PACK_FLAG=--direct-pack"\n    if /i "%PK_WEB_DIRECT_PACK%"=="0" set "DIRECT_PACK_FLAG="', build)
        self.assertIn('!PACK_READ_FLAG! !DIRECT_PACK_FLAG!', line)
        self.assertNotIn('--direct-pack', line)

    def test_unknown_template_and_repeated_helper_are_ignored(self):
        for text in ('', 'function loadFetch(file, tracker, fileSize, raw) {',
                     'const tr = getTrackedResponse(response, tracker[file]);', 'function pkDirectPack('):
            self.assertEqual(loader.direct_pack(text), text)

    def test_transfers_progress_errors_and_fallback(self):
        js = (Path(loader.__file__).parent / 'web/pk_pack_direct.js').read_text('utf8')
        result = subprocess.run(['node', '-e', js + r'''
const assert = require('node:assert/strict');
function stream(parts) {
    return new Response(new ReadableStream({type:'bytes', start(c){
        for(const part of parts) c.enqueue(Uint8Array.from(part));
        c.close();
    }}));
}
(async()=>{
    for(const n of [0,-1,NaN,1.5,undefined,128*1024*1024+1]) {
        const response=stream([[1]]);
        assert.equal(pkDirectPack(response,n,{}),null);
        assert.equal(response.body.locked,false);
    }
    const plain=new Response(new ReadableStream({start(c){c.close()}}));
    assert.equal(pkDirectPack(plain,2,{}),null);
    assert.equal(plain.body.locked,false);
    assert.equal(pkDirectPack(new Response(null),1,{}),null);
    for(const hint of [1,2,4,5,6,9]) {
        const state={loaded:0,done:false};
        const result=await pkDirectPack(stream([[1,2],[3,4],[5]]),hint,state);
        assert.ok(result instanceof ArrayBuffer);
        assert.deepEqual([...new Uint8Array(result)],[1,2,3,4,5]);
        assert.deepEqual(state,{loaded:5,done:true});
    }
    assert.equal((await pkDirectPack(stream([]),5,{})).byteLength,0);
    const state={loaded:0,done:false};
    const broken=new Response(new ReadableStream({type:'bytes',pull(c){
        if(!state.loaded)c.enqueue(Uint8Array.of(8,9));else c.error(new Error('interrupted'));
    }}));
    await assert.rejects(pkDirectPack(broken,2,state),/interrupted/);
    assert.deepEqual(state,{loaded:2,done:false});
    const large=Array.from({length:300000},(_,i)=>i%251);
    assert.deepEqual([...new Uint8Array(await pkDirectPack(stream([large]),3,{}))],large);
    console.log('PASS direct pack');
})().catch(e=>{console.error(e);process.exitCode=1});
'''], check=True, text=True, stdout=subprocess.PIPE)
        self.assertIn('PASS direct pack', result.stdout)
