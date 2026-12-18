// Only the main browser thread owns the IDBFS mount.
if (typeof window !== 'undefined') {
    const slot = /^(\/userfs\/godot\/app_userdata\/ProjectKeynes\/saves\/(autosave(?:\.v3)?|manual_[123])\.pksv)(?:\.bak|\.tmp)?$/;
    const parent = path => path.slice(0, path.lastIndexOf('/'));
    const reconcile = IDBFS.reconcile;
    IDBFS.reconcile = function (src, dst, done) {
        // Godot syncs on close, before verification and rename. Never mirror
        // slots from that snapshot or delete saves written by a newer tab.
        if (dst.type === 'remote') {
            for (const key of Object.keys(src.entries)) {
                if (slot.test(key)) delete src.entries[key];
            }
            for (const key of Object.keys(dst.entries)) {
                if (!slot.test(key)) continue;
                delete dst.entries[key];
                for (let dir = parent(key); dir !== '/userfs'; dir = parent(dir)) {
                    if (!src.entries[dir]) delete dst.entries[dir];
                }
            }
        }
        return reconcile(src, dst, done);
    };

    function localEntry(path) {
        // The pinned IDBFS returns a view over the MEMFS bytes synchronously.
        let entry;
        IDBFS.loadLocalEntry(path, (error, value) => {
            if (error) throw error;
            entry = value;
        });
        return entry;
    }

    function restoreSlot(ticket) {
        const check = error => { if (error) console.error('[save] Local restore failed', error); };
        for (const [key, entry] of ticket.files) {
            if (entry) IDBFS.storeLocalEntry(key, entry, check);
            else if (FS.analyzePath(key).exists) IDBFS.removeLocalEntry(key, check);
        }
    }

    // A cancelled capture can drop its handle without an explicit callback.
    const changes = new WeakMap();
    window.__pkSaveSync = {
        begin(path, deleting) {
            const match = slot.exec(path);
            if (!GodotFS._idbfs || !IDBFS.dbs['/userfs'] || !match || match[1] !== path ||
                typeof deleting !== 'boolean' || (deleting && match[2].startsWith('autosave'))) return null;
            // SaveRepository writes a separate .tmp and only renames/unlinks
            // these nodes. Pin their buffers until the transaction settles.
            try {
                const files = [path, path + '.bak'].map(key =>
                    [key, FS.analyzePath(key).exists ? localEntry(key) : null]);
                const handle = {};
                changes.set(handle, {path, deleting, files});
                return handle;
            } catch (error) {
                return null;
            }
        },
        commit(handle, verified) {
            const receipt = {pending: false, ok: false};
            const ticket = changes.get(handle);
            if (!ticket) return receipt;
            changes.delete(handle);
            const {path, deleting} = ticket;
            const rollback = () => {
                try { restoreSlot(ticket); } finally { receipt.pending = false; }
            };
            if (verified !== true) {
                rollback();
                return receipt;
            }
            let tx;
            try {
                tx = IDBFS.dbs['/userfs'].transaction([IDBFS.DB_STORE_NAME], 'readwrite');
                receipt.pending = true;
                tx.onabort = rollback;
                tx.oncomplete = () => {
                    receipt.ok = true;
                    receipt.pending = false;
                };
                const store = tx.objectStore(IDBFS.DB_STORE_NAME);
                store.delete(path + '.tmp');
                if (deleting) {
                    store.delete(path);
                    store.delete(path + '.bak');
                } else {
                    // The first save may precede the engine's directory sync.
                    for (let dir = parent(path); dir !== '/userfs'; dir = parent(dir)) {
                        store.put(localEntry(dir), dir);
                    }
                    // IDB serializes readwrite transactions. Rotate the actual
                    // previous commit, even after a failed write or a tab switch.
                    const previous = store.get(path);
                    previous.onsuccess = () => {
                        if (previous.result) store.put(previous.result, path + '.bak');
                    };
                    store.put(localEntry(path), path);
                }
            } catch (error) {
                if (tx) tx.abort();
                else rollback();
            }
            return receipt;
        }
    };
}
