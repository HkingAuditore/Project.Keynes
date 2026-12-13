// Use the decoded size from the Godot shell as a hint, never as a limit.
async function pkReadPack(response, hint, state) {
    let shared = null;
    if (typeof SharedArrayBuffer !== 'undefined' && Number.isSafeInteger(hint) &&
        hint > 0 && hint <= 128 * 1024 * 1024) {
        try { shared = new Uint8Array(new SharedArrayBuffer(hint)); } catch {}
    }
    const reader = response.body.getReader();
    const chunks = [];
    let size = 0;
    for (;;) {
        const {value, done} = await reader.read();
        if (done) break;
        if (shared && size + value.length > shared.length) {
            chunks.push(shared.subarray(0, size));
            shared = null;
        }
        if (shared) shared.set(value, size);
        else chunks.push(value);
        size += value.length;
        state.loaded = size;
    }
    state.done = true;
    if (shared && size === shared.length) return shared.buffer;
    if (shared) chunks.push(shared.subarray(0, size));
    const exact = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) {
        exact.set(chunk, offset);
        offset += chunk.length;
    }
    return exact.buffer;
}
