// Only the private main pack has a decoded size hint and hands its buffer to MEMFS.
function pkDirectPack(response, hint, state) {
    if (!response.body || !Number.isSafeInteger(hint) || hint < 1 || hint > 128 * 1024 * 1024) return null;
    let reader, bytes;
    try {
        reader = response.body.getReader({mode:'byob'});
        bytes = new Uint8Array(hint);
    } catch {
        if (reader) reader.releaseLock();
        return null;
    }
    return (async () => {
        let size = 0;
        // Each read transfers the entire backing store, even on EOF. Rebind
        // to the returned buffer before accessing the already filled prefix.
        while (size < hint) {
            const {value, done} = await reader.read(bytes.subarray(size));
            bytes = new Uint8Array(value.buffer);
            if (done) break;
            size += value.byteLength;
            state.loaded = size;
        }
        if (size < hint) bytes = bytes.slice(0, size);
        else {
            // Confirm EOF. If the shell was stale, retain every extra byte.
            reader.releaseLock();
            reader = response.body.getReader();
            const tail = [];
            for (;;) {
                const {value, done} = await reader.read();
                if (done) break;
                tail.push(value);
                size += value.byteLength;
                state.loaded = size;
            }
            if (tail.length) {
                const exact = new Uint8Array(size);
                exact.set(bytes);
                let offset = hint;
                for (const part of tail) {
                    exact.set(part, offset);
                    offset += part.byteLength;
                }
                bytes = exact;
            }
        }
        state.done = true;
        return bytes.buffer;
    })();
}
