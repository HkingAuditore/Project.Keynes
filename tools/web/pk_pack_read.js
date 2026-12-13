// The page owns all real descriptors. Workers share only the downloaded main
// pack and offsets for ordinary read-only opens. -1 delegates to MEMFS.
var pkPack = null, pkNode = null;
function pkWritePack(path, buffer, own) {
    const bytes = new Uint8Array(buffer);
    let shared = null;
    if (own === true && path === 'ProjectKeynes.pck' && !pkPack &&
        typeof SharedArrayBuffer !== 'undefined' && buffer instanceof SharedArrayBuffer) {
        try {
            const positions = new Int32Array(new SharedArrayBuffer(4097 * 4)).fill(-1);
            shared = {bytes, positions};
        } catch { /* MEMFS can still read the downloaded bytes. */ }
    }
    FS.writeFile(path, bytes, {canOwn:own === true});
    if (shared) {
        const node = FS.lookupPath(path).node;
        if (node.contents?.buffer === bytes.buffer && node.usedBytes === bytes.length) {
            pkNode = node;
            pkPack = shared;
        }
    }
}
function pkOpen(stream) {
    const fd = stream.fd;
    if (pkNode && stream.node === pkNode && stream.flags === 32768 &&
        stream.position === 0 && fd >= 0 && fd < pkPack.positions.length) {
        Atomics.store(pkPack.positions, fd, 0);
    }
    return fd;
}
// A main-thread lookup (including close, dup, and unsupported calls) takes
// back the latest cursor before running the original filesystem operation.
function pkRelease(fd) {
    const stream = FS.streams[fd];
    if (pkNode && stream?.node === pkNode && fd >= 0 && fd < pkPack.positions.length) {
        const pos = Atomics.exchange(pkPack.positions, fd, -1);
        if (pos >= 0) stream.position = pos;
    }
    return stream;
}
function pkInvalidate(node) {
    if (!pkNode || node !== pkNode) return;
    for (let fd = 0; fd < pkPack.positions.length; ++fd) pkRelease(fd);
    pkNode = null;
}
function pkLocalIO(op, args) {
    if (!pkPack || (op !== 18 && op !== 159 && op !== 160)) return;
    const [fd, arg, kind, out] = args;
    const {positions, bytes} = pkPack;
    if (!Number.isInteger(fd) || fd < 0 || fd >= positions.length) return;
    const start = Atomics.load(positions, fd);
    if (start < 0) return;
    // F_GETFD and F_SETFD are no-ops on a valid stream in this template.
    if (op === 18) return arg === 1 || arg === 2 ? 0 : undefined;
    growMemViews();
    if (op === 160) {
        if (kind < 0 || kind > 2 || arg < -2147483647n || arg > 2147483647n) return;
        const pos = Number(arg) + (kind === 0 ? 0 : kind === 1 ? start : bytes.length);
        if (pos < 0 || pos > 2147483647 || Atomics.compareExchange(positions, fd, start, pos) !== start) return;
        HEAP64[out >> 3] = BigInt(pos);
        return 0;
    }
    // Reserve one range for the complete readv. A racing cursor update or
    // a handoff falls back before writing anything to the caller's memory.
    if (kind < 0 || kind > 1024 || arg < 0 || arg % 4 || arg + kind * 8 > HEAP8.length) return;
    const available = Math.max(0, bytes.length - start);
    let n = 0;
    for (let i = 0; i < kind && n < available; ++i) {
        const at = (arg >>> 2) + i * 2;
        const size = Math.min(HEAPU32[at + 1], available - n);
        if (HEAPU32[at] + size > HEAP8.length) return;
        n += size;
    }
    if (Atomics.compareExchange(positions, fd, start, start + n) !== start) return;
    for (let i = 0, copied = 0; i < kind && copied < n; ++i) {
        const at = (arg >>> 2) + i * 2;
        const size = Math.min(HEAPU32[at + 1], n - copied);
        HEAP8.set(bytes.subarray(start + copied, start + copied + size), HEAPU32[at]);
        copied += size;
    }
    HEAPU32[out >>> 2] = n;
    return 0;
}
