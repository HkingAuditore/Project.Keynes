from pathlib import Path
import subprocess
import unittest

from tools import patch_web_pack as loader


class WebSaveSyncTests(unittest.TestCase):
    def test_unreviewed_or_incomplete_loader_is_rejected(self):
        for text in ('', 'var IDBFS={};var GodotFS={};var GodotOS={};',
                     'var IDBFS=IDBFS.removeRemoteEntry(store,path,done)}}}};'
                     'var GodotFS={sync:unknown,copy_to_fs:null};var GodotOS={};'):
            with self.assertRaises(ValueError):
                loader.patch_save_sync(text)

    def test_background_sync_and_slot_transactions(self):
        helper = (Path(loader.__file__).parent / 'web/pk_save_sync.js').read_text('utf8')
        result = subprocess.run(['node', '-'], input=r'''
const assert = require('node:assert/strict');
const root = '/userfs/godot/app_userdata/ProjectKeynes/saves/';
const main = root + 'manual_1.pksv', temp = main + '.tmp', backup = main + '.bak';
const auto = root + 'autosave.pksv', other = root + 'other.pksv.tmp';
const window = {}, GodotFS = {_idbfs: true};
const local = {[temp]:'partial', [other]:'settings'};
const FS = {analyzePath:key => ({exists:key in local})};
let remote = {[auto]:'from another tab', [temp]:'orphan'};
let tx, failPut = false, closed = false;
const db = {
    transaction(names, mode) {
        if (closed) throw new Error('InvalidStateError');
        assert.equal(mode,'readwrite');
        assert.equal(tx, undefined);
        const next = {...remote};
        const store = {
            get(key) {
                const request = {result:next[key]};
                queueMicrotask(() => request.onsuccess?.({target:request}));
                return request;
            },
            put(value, key) {
                if (failPut && key === main) throw new Error('quota');
                next[key] = value;
            },
            delete(key) { delete next[key]; }
        };
        tx = {objectStore:() => store,
            abort() { tx = undefined; this.onabort({target:this}); },
            finish() { remote = next; tx = undefined; this.oncomplete(); }};
        return tx;
    }
};
const IDBFS = {
    dbs:{'/userfs':db}, DB_STORE_NAME:'FILE_DATA',
    storeLocalEntry(key, value, cb) { local[key] = value; cb(null); },
    removeLocalEntry(key, cb) { delete local[key]; cb(null); },
    loadLocalEntry(key, cb) {
        if (key.endsWith('.pksv') && !(key in local)) return cb(new Error('ENOENT'));
        cb(null, local[key] || 'directory');
    },
    reconcile(src, dst, cb) { cb(src.entries, dst.entries); }
};
''' + helper + r'''
const bridge = window.__pkSaveSync;
const begin = (deleting=false) => bridge.begin(main, deleting);
const commit = ticket => bridge.commit(ticket, true);
const tick = () => new Promise(resolve => setImmediate(resolve));
function backgroundSync() {
    IDBFS.reconcile({type:'local',entries:{...local}}, {type:'remote',entries:{...remote}}, (src,dst) => {
        assert.deepEqual(src, {[other]:'settings'});
        for (const k of [main, temp, backup, auto]) assert.ok(!(k in dst));
    });
}
(async () => {
    // Closing .tmp can sync before verification, during rotation, or after rename.
    let ticket = begin();
    backgroundSync();
    local[backup] = 'stale'; backgroundSync();
    local[main] = 'v1'; delete local[temp]; backgroundSync();
    let receipt = commit(ticket); await tick(); tx.abort(); await tick();
    assert.equal(receipt.pending, false); assert.equal(receipt.ok, false);
    assert.ok(!(main in local)); assert.ok(!(backup in local));
    ticket = begin();
    local[main] = 'v1';
    receipt = commit(ticket); await tick();
    assert.equal(receipt.pending, true);
    tx.finish(); assert.equal(receipt.ok, true); assert.equal(receipt.pending, false);
    assert.equal(remote[main], 'v1'); assert.ok(!(temp in remote));
    assert.equal(commit(ticket).ok, false);
    assert.equal(commit({path:main, deleting:true}).ok, false);
    assert.equal(tx, undefined);
    ticket = begin();
    delete local[main];
    assert.equal(bridge.commit(ticket, false).ok, false);
    assert.equal(local[main], 'v1'); assert.equal(tx, undefined);
    assert.equal(remote[root.slice(0,-1)], 'directory');
    ticket = begin();
    local[main] = 'v2'; local[backup] = 'v1';
    receipt = commit(ticket); await tick(); tx.abort(); await tick();
    assert.equal(receipt.pending, false); assert.equal(receipt.ok, false);
    assert.equal(remote[main], 'v1'); assert.equal(local[main], 'v1'); backgroundSync();
    assert.ok(!(backup in local));
    ticket = begin();
    local[main] = 'failed';
    closed = true;
    receipt = commit(ticket); await tick();
    assert.equal(receipt.pending, false); assert.equal(receipt.ok, false);
    assert.equal(local[main], 'v1'); assert.equal(remote[main], 'v1');
    closed = false;
    ticket = begin();
    local[main] = 'quota';
    failPut = true;
    receipt = commit(ticket); await tick();
    assert.equal(receipt.pending, false); assert.equal(receipt.ok, false);
    assert.equal(remote[main], 'v1'); assert.ok(!(backup in remote));
    failPut = false;
    ticket = begin();
    local[main] = 'v3'; local[backup] = 'v1';
    receipt = commit(ticket); await tick(); tx.finish();
    assert.equal(remote[main], 'v3'); assert.equal(remote[backup], 'v1');
    assert.equal(remote[auto], 'from another tab');
    IDBFS.reconcile({type:'remote',entries:{...remote}}, {type:'local',entries:{}}, src => {
        assert.equal(src[main],'v3'); assert.equal(src[backup],'v1');
    });
    const currentAuto = root + 'autosave.v3.pksv';
    assert.equal(bridge.begin(root + 'autosave.v4.pksv', false), null);
    ticket = bridge.begin(currentAuto, false);
    local[currentAuto] = 'current';
    backgroundSync();
    receipt = commit(ticket); await tick(); tx.finish();
    assert.equal(receipt.ok, true);
    assert.equal(remote[currentAuto], 'current');
    assert.equal(remote[auto], 'from another tab');
    for (const path of [auto, currentAuto, temp, root+'manual_4.pksv', root+'../manual_1.pksv', other]) {
        assert.equal(bridge.begin(path, true), null);
        assert.equal(tx, undefined);
    }
    ticket = begin(true);
    delete local[main]; delete local[backup];
    receipt = commit(ticket); await tick(); tx.abort(); await tick();
    assert.equal(receipt.pending, false); assert.equal(receipt.ok, false);
    assert.equal(local[main], 'v3'); assert.equal(local[backup], 'v1');
    ticket = begin(true);
    delete local[main]; delete local[backup];
    receipt = commit(ticket); await tick(); tx.finish();
    assert.equal(receipt.ok, true); assert.ok(!(main in remote)); assert.ok(!(backup in remote));
    assert.equal(remote[auto], 'from another tab');
    GodotFS._idbfs = false;
    assert.equal(begin(), null);
    assert.equal(tx, undefined);
    console.log('PASS save sync');
})().catch(error => { console.error(error); process.exitCode = 1; });
''', text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('PASS save sync', result.stdout)
