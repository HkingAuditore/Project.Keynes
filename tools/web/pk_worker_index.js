// Initial dynamic linking can reference imported and exported functions only.
// Read the element list from the exact bytes being instantiated on the page.
// Unsupported layouts keep Emscripten's complete reverse lookup on the page and workers.
function pkSlots(bytes, size, mod) {
    if (!(bytes instanceof Uint8Array) || !size || bytes.length < 8 ||
        new DataView(bytes.buffer, bytes.byteOffset).getUint32(0, true) !== 0x6d736100) return null;
    let pos = 8, end = bytes.length;
    function read() {
        let value = 0;
        for (let n = 0; n < 35; n += 7) {
            if (pos >= end) throw Error();
            const b = bytes[pos++];
            value += (b & 127) * 2 ** n;
            if (b < 128) return value;
        }
        throw Error();
    }
    try {
        const imports = WebAssembly.Module.imports(mod);
        const globals = imports.filter(x => x.kind === 'global');
        const functions = imports.filter(x => x.kind === 'function').length;
        const exposed = new Set();
        while (pos < bytes.length) {
            const kind = bytes[pos++], length = read();
            end = pos + length;
            if (end > bytes.length) return null;
            if (kind === 7) {
                for (let k = read(); k--; ) {
                    const len = read();
                    pos += len;
                    const type = read(), index = read();
                    if (type === 0) exposed.add(index);
                }
                if (pos !== end) return null;
            }
            if (kind === 9) {
                // One active segment on table zero at global.get __table_base.
                if (read() !== 1 || read() !== 0 || read() !== 35) return null;
                const base = globals[read()];
                if (!base || base.module !== 'env' || base.name !== '__table_base' ||
                    read() !== 11 || read() !== size) return null;
                const slots = [];
                for (let j = 0; j < size; j++) {
                    const id = read();
                    if (id < functions || exposed.has(id)) slots.push(j);
                }
                return pos === end ? slots : null;
            }
            pos = end;
            end = bytes.length;
        }
    } catch {}
    return null;
}
var pkPlans = Object.create(null), pkDeferred = [], pkLinking = true;
var pkVisible = new WeakSet();
function pkIndex(name, mod, bytes, base, count, exports) {
    if (!ENVIRONMENT_IS_PTHREAD && name && pkLinking) {
        const slots = pkSlots(bytes, count, mod);
        if (slots) pkPlans[name] = {base, count, slots};
        else delete pkPlans[name];
    }
    const plan = pkPlans[name];
    if (pkLinking && functionsInTableMap && plan && exports &&
        sharedModules[name] === mod && plan.count === count && plan.base === base) {
        // dlsym looks up GDExtension entry points by export identity. Every
        // occurrence of these functions in the element segment was indexed.
        for (const fn of Object.values(exports)) {
            if (typeof fn === 'function') pkVisible.add(fn);
        }
        for (const j of plan.slots) updateTableMap(base + j, 1);
        pkDeferred.push([base, count]);
        return;
    }
    updateTableMap(base, count);
}
// Preserve the original last-slot-wins rule before any unknown address
// query, removal or late module load. Direct calls always use the full table.
function pkFlush(fn) {
    if (!pkLinking && pkDeferred.length && !pkVisible.has(fn)) {
        for (const [base, count] of pkDeferred) updateTableMap(base, count);
        pkDeferred.length = 0;
    }
}
