import subprocess
import unittest
from pathlib import Path

from tools import patch_web_pack as loader


class WebPackRead(unittest.TestCase):
    def test_release_order(self):
        build = (Path(loader.__file__).parents[1] / 'scripts/Build-Web.cmd').read_text('utf8')
        line = next(line for line in build.splitlines() if 'patch_web_pack.py' in line)
        self.assertNotIn('--share-pack-reads', line)
        self.assertIn('--group-cpp-bindings !PACK_READ_FLAG!', line)
        self.assertIn('set "PACK_READ_FLAG="\n    if "%PK_WEB_SHARE_PACK_READS%"=="1" set "PACK_READ_FLAG=--share-pack-reads"', build)

    def test_unrecognized_loader_is_unchanged(self):
        for s in ('', 'var spawnThread=', 'var pkPack;', 'var spawnThread=' * 2):
            self.assertEqual(loader.share_pack_reads(s), s)

    def test_read_seek_handoff_and_fallback(self):
        js = (Path(loader.__file__).parent / 'web/pk_pack_read.js').read_text('utf8')
        subprocess.run(['node', '-e', js + r'''
const assert = require('node:assert/strict');
const heap = new ArrayBuffer(512), HEAPU32 = new Uint32Array(heap), HEAP64 = new BigInt64Array(heap);
const HEAP8 = new Int8Array(heap), growMemViews=()=>{};
let node = {}, write;
const FS = {streams:[],writeFile(p,b,opts){write=[p,b,opts];node.contents=b;node.usedBytes=b.length},
            lookupPath(){return {node}}};
const raw = Uint8Array.from([1,2,3,4,5]).buffer;
pkWritePack('caller',raw,false);assert.equal(write[2].canOwn,false);assert.equal(pkPack,null);
pkWritePack('ProjectKeynes.pck',raw,true);assert.equal(pkPack,null);
const downloaded=new SharedArrayBuffer(5);new Uint8Array(downloaded).set(new Uint8Array(raw));
pkWritePack('ProjectKeynes.pck',downloaded,true);assert.equal(write[1].buffer,downloaded);
assert.equal(write[1].buffer,pkPack.bytes.buffer);
function open(fd,flags=32768,n=node){const f={fd,flags,node:n,position:0};FS.streams[fd]=f;return pkOpen(f)}
assert.equal(open(5),5);open(6);open(7,32769);open(8,32768,{});
for(const fd of [-1,7,8,65536])assert.equal(pkLocalIO(18,[fd,1]),undefined);
assert.equal(pkLocalIO(18,[5,1]),0);assert.equal(pkLocalIO(18,[5,2]),0);
assert.equal(pkLocalIO(18,[5,3]),undefined);assert.equal(pkLocalIO(155,[5]),undefined);
HEAPU32.set([100,2,120,4],4);
assert.equal(pkLocalIO(159,[5,16,2,32]),0);assert.equal(HEAPU32[8],5);
assert.deepEqual([...HEAP8.slice(100,102)],[1,2]);assert.deepEqual([...HEAP8.slice(120,124)],[3,4,5,0]);
assert.equal(pkLocalIO(159,[5,16,2,32]),0);assert.equal(HEAPU32[8],0);
assert.equal(pkLocalIO(160,[5,-1n,1,40]),0);assert.equal(HEAP64[5],4n);
assert.equal(pkLocalIO(160,[5,-6n,2,40]),undefined);
assert.equal(pkLocalIO(160,[5,2n**40n,0,40]),undefined);
assert.equal(pkLocalIO(160,[5,0n,3,40]),undefined);
assert.equal(pkLocalIO(160,[6,1n,1,40]),0);assert.equal(HEAP64[5],1n);
assert.equal(pkRelease(5),FS.streams[5]);assert.equal(FS.streams[5].position,4);
assert.equal(pkLocalIO(18,[5,1]),undefined);open(5,32768,{});assert.equal(pkLocalIO(18,[5,1]),undefined);
assert.equal(pkLocalIO(160,[6,-2n,2,40]),0);assert.equal(HEAP64[5],3n);
pkInvalidate({});assert.equal(pkLocalIO(18,[6,1]),0);
pkInvalidate(node);assert.equal(FS.streams[6].position,3);assert.equal(pkLocalIO(18,[6,1]),undefined);
open(5);assert.equal(pkLocalIO(18,[5,1]),undefined);
'''], check=True)

    def test_stream_exact_bytes_and_stale_size_hint(self):
        js = (Path(loader.__file__).parent / 'web/pk_pack_stream.js').read_text('utf8')
        subprocess.run(['node', '-e', js + r'''
const assert = require('node:assert/strict');
(async()=>{
    for(const hint of [0,2,3,5,8]) {
        const state={loaded:0,done:false};
        const response=new Response(new ReadableStream({start(c){
            c.enqueue(Uint8Array.of(1,2)); c.enqueue(Uint8Array.of(3,4,5));c.close();
        }}));
        const result=await pkReadPack(response,hint,state);
        assert.deepEqual([...new Uint8Array(result)],[1,2,3,4,5]);
        assert.equal(result instanceof SharedArrayBuffer,hint===5);
        assert.deepEqual(state,{loaded:5,done:true});
    }
    const bad=new Response(new ReadableStream({start(c){c.error(new Error('broken'))}}));
    await assert.rejects(pkReadPack(bad,4,{}),/broken/);
})().catch(e=>{console.error(e);process.exitCode=1});
'''], check=True)

    def test_worker_cursor_handoff(self):
        js = (Path(loader.__file__).parent / 'web/pk_pack_read.js').read_text('utf8')
        subprocess.run(['node', '-e', js + r"""
const {Worker}=require('node:worker_threads');
const assert=require('node:assert/strict');
const positions=new Int32Array(new SharedArrayBuffer(12)).fill(-1);
const bytes=new Uint8Array(new SharedArrayBuffer(256));
for(let i=0;i<256;++i)bytes[i]=i;
positions[2]=0;
pkNode={};pkPack={bytes,positions};
const FS={streams:[null,null,{node:pkNode,position:0}]};
function read(){
    return new Promise((resolve,reject)=>{
        const worker=new Worker(`
            const {parentPort,workerData}=require('node:worker_threads');
            const pkPack=workerData;
            const HEAP8=new Uint8Array(64), HEAPU32=new Uint32Array(HEAP8.buffer);
            const growMemViews=()=>{};
            HEAPU32.set([32,8]);
            const io=${pkLocalIO.toString()};
            const pieces=[];
            for(;;){
                if(io(159,[2,0,1,16])===undefined)continue;
                if(HEAPU32[4]===0)break;
                pieces.push([...HEAP8.slice(32,40)]);
            }
            parentPort.postMessage(pieces);
        `,{eval:true,workerData:pkPack});
        worker.on('message',resolve);worker.on('error',reject);
    });
}
Promise.all([read(),read()]).then(parts=>{
    assert.deepEqual(parts.flat().sort((a,b)=>a[0]-b[0]).flat(),[...bytes]);
    assert.equal(pkRelease(2).position,256);
    assert.equal(Atomics.load(positions,2),-1);
}).catch(e=>{console.error(e);process.exitCode=1});
"""], check=True)
