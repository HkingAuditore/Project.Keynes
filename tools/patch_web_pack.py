"""Optimize the main pack and generated bindings on known Godot Web templates."""
from __future__ import annotations

import argparse
import hashlib
import re
from pathlib import Path


_DOWNLOAD = re.compile(
    r"if \(typeof pathOrBuffer === 'string'\) \{\s*(?:const me = this;\s*)?"
    r"return this\.loadPromise\(pathOrBuffer, fileSize\)\.then\(function \(buf\) \{\s*"
    r"me\.preloadedFiles\.push\(\{\s*path: destPath \|\| pathOrBuffer,\s*buffer: buf,"
)
_REPLACEMENTS = (
    ("copy_to_fs:function(path,buffer){", "copy_to_fs:function(path,buffer,pkOwn){"),
    ("FS.writeFile(path,new Uint8Array(buffer))",
     "FS.writeFile(path,new Uint8Array(buffer),{canOwn:pkOwn===true})"),
    ("me.rtenv['copyToFS'](file.path, file.buffer);",
     "me.rtenv['copyToFS'](file.path, file.buffer, file.pkDownloadedPack === true);"),
)


def patch_loader(text: str) -> str:
    # MEMFS may retain the backing store. Public preloadFile(ArrayBuffer) and
    # copyToFS(path, buffer) must still snapshot caller-owned bytes.
    if ("pkDownloadedPack" in text or "pkOwn" in text
            or "FS.write(stream,data,0,data.byteLength,undefined,opts.canOwn)" not in text
            or "node.contents=buffer.subarray(offset,offset+length)" not in text
            or any(text.count(src) != 1 for src, _ in _REPLACEMENTS)):
        return text
    matches = list(_DOWNLOAD.finditer(text))
    if len(matches) != 1:
        return text
    end = matches[0].end()
    updated = (text[:end] + " pkDownloadedPack: pathOrBuffer === 'ProjectKeynes.pck'"
               " && destPath === pathOrBuffer && buf instanceof ArrayBuffer," + text[end:])
    for src, dst in _REPLACEMENTS:
        updated = updated.replace(src, dst)
    return updated


# Godot 4.6.2 threaded release, dynamic linking. Pin only the bindings: a
# template update needs a fresh order/arity and missing-symbol comparison.
_EXPORT_SHA256 = '6c64bd4d3e28f690e3ff1e51e411c360754a070c7f06fce36c6f8a41adac819f'
_BEGIN = 'var _main=Module["_main"]=makeInvalidEarlyAccess("_main");'
_END = '}var wasmImports;function assignWasmImports()'
_ASSIGN = 'function assignWasmExports(wasmExports){'
_CHECK = re.compile(r'assert\(typeof wasmExports\["([\w$]+)"\]!="undefined","missing Wasm export: \1"\);')
_EARLY = re.compile(r'var ([\w$]+)=Module\["\1"\]=makeInvalidEarlyAccess\("\1"\);')
_WRAPPER = re.compile(r'(_([\w$]+))=Module\["\1"\]=createExportWrapper\("\2",(\d+)\);')


def compact_exports(text: str) -> str:
    """Factor repeated glue while preserving every assertion and binding in order."""
    if (text.count(_BEGIN) != 1 or text.count(_END) != 1
            or any(name in text for name in ('pkName', 'pkEarly', 'pkWrap'))):
        return text
    start, end = text.index(_BEGIN), text.index(_END) + 1
    block = text[start:end]
    if hashlib.sha256(block.encode()).hexdigest() != _EXPORT_SHA256:
        return text
    checks = list(_CHECK.finditer(block))
    if not checks or any(a.end() != b.start() for a, b in zip(checks, checks[1:])):
        return text
    names = ' '.join(m[1] for m in checks)
    guard = (f'for(const pkName of "{names}".split(" "))'
             '{assert(typeof wasmExports[pkName]!="undefined","missing Wasm export: "+pkName)}')
    block = block[:checks[0].start()] + guard + block[checks[-1].end():]
    block = _EARLY.sub(r'var \1=pkEarly("\1");', block)
    # Aliased exports such as _main keep their explicit Module key.
    block = _WRAPPER.sub(r'\1=pkWrap("\2",\3);', block)
    block = block.replace(_ASSIGN, 'function pkEarly(k){return Module[k]=makeInvalidEarlyAccess(k)}'
                          + _ASSIGN + 'function pkWrap(k,n){return Module["_"+k]=createExportWrapper(k,n)}')
    return text[:start] + block + text[end:]


# Pin the threaded release implementation, including page alignment and retry order.
_HEAP_SHA256 = '6c2f8ed14916c3a3cc856dd17347b77c3f133efda2495eb355a4bb7cfb58924c'


def bound_heap_growth(text: str) -> str:
    """Limit speculative growth only. Large allocations still get the full request."""
    start, end = 'var _emscripten_resize_heap=', '_emscripten_resize_heap.sig='
    if text.count(start) != 1 or text.count(end) != 1:
        return text
    a, b = text.index(start), text.index(end)
    block = text[a:b]
    if hashlib.sha256(block.encode()).hexdigest() != _HEAP_SHA256:
        return text
    # Keep geometric growth for smaller heaps. Back off to 8 MiB, then
    # request just the required pages if the browser refuses the extra space.
    block = block.replace('requestedSize+100663296',
                          'requestedSize+(cutDown===4?0:16777216/cutDown)')
    return text[:a] + block + text[b:]


# Godot 4.6.2 threaded release after the loader, export and heap patches.
# A different generated runtime needs a fresh dynamic-linking audit.
_RUNTIME_SHA256 = 'ae88c0022d98d2d42de39d27d76e32fcb8989d4eef79624e4c51bb64279c6507'


def worker_index(text: str) -> str:
    runtime = text.partition('\n')[0].rstrip('\r')
    if hashlib.sha256(runtime.encode()).hexdigest() != _RUNTIME_SHA256:
        return text
    helper = (Path(__file__).parent / 'web/pk_worker_index.js').read_text('utf8')
    replacements = (
        ('var updateTableMap=', helper + '\nvar updateTableMap='),
        ('sharedModules=msgData.sharedModules;',
         'sharedModules=msgData.sharedModules;pkPlans=msgData.pkPlans||{};'),
        ('dynamicLibraries,sharedModules,workerID:', 'dynamicLibraries,sharedModules,pkPlans,workerID:'),
        ('var metadata=getDylinkMetadata(binary);function loadModule(){',
         'pkFlush();var pkBytes=binary;var metadata=getDylinkMetadata(binary);function loadModule(){'),
        ('updateTableMap(tableBase,metadata.tableSize);',
         'pkIndex(libName,module,pkBytes,tableBase,metadata.tableSize,instance.exports);pkBytes=null;'),
        ('reportUndefinedSymbols();removeRunDependency("loadDylibs")',
         'reportUndefinedSymbols();pkLinking=false;removeRunDependency("loadDylibs")'),
        ('var getFunctionAddress=func=>{', 'var getFunctionAddress=func=>{pkFlush(func);'),
        ('var removeFunction=index=>{', 'var removeFunction=index=>{pkFlush();'),
    )
    if any(text.count(src) != 1 for src, _ in replacements):
        return text
    for src, dst in replacements:
        text = text.replace(src, dst)
    return text


def trim_base_fragments(text: str) -> str:
    """Skip fragment work on verified MultiMesh warmup rectangles only."""
    start, end = 'var _emscripten_glShaderSource=', '_emscripten_glShaderSource.sig='
    if text.count(start) != 1 or text.count(end) != 1 or 'pkBaseFragment' in text:
        return text
    a, b = text.index(start), text.index(end) + len(end)
    block = text[a:b]
    if hashlib.sha256(block.encode()).hexdigest() != '0f34091a2c6d4cc65c8a3281333418dbf2a017ae0a0fed1c1709fb0505bfa37e':
        return text
    helper = (Path(__file__).parent / 'web/pk_base_fragment.js').read_text('utf8')
    return text[:a] + helper + '\n' + block.replace(',source)}', ',pkBaseFragment(source))}') + text[b:]


# Threaded 4.6.2 after compact_exports. Keep Module keys, arities, checks and
# assignment order. Only C++ locals unused outside this generated block go away.
_CPP_SHA256 = '40f4c34eeac5033e2f9bf3990799e9c50540af1ff32e6c649f5b331529e09125'


def group_cpp_bindings(text: str) -> str:
    start = 'var _main=pkEarly("_main");'
    if text.count(start) != 1 or text.count(_END) != 1 or 'pkNames' in text:
        return text
    a, b = text.index(start), text.index(_END) + 1
    block = text[a:b]
    if hashlib.sha256(block.encode()).hexdigest() != _CPP_SHA256:
        return text
    declarations, tail = block.split('function pkEarly(')
    head, guard = tail.split('for(const pkName of "')
    raw, assignments = guard.split('".split(" "))')
    checks, assignments = assignments.split('}', 1)
    names = raw.split(' ')
    early = declarations[:-1].split(';')
    late = assignments[:-1].split(';')
    if len(late) != len(names) or len(early) != len(names) + 1:
        return text
    outside = set(re.findall(r'[\w$]+', text[:a] + ' ' + text[b:]))
    i = 0
    while i < len(names):
        if not names[i].startswith('_Z'):
            i += 1
            continue
        start_index = i
        values = late[i].endswith('.value')
        arities = []
        while i < len(names) and names[i].startswith('_Z') and late[i].endswith('.value') == values:
            name = names[i]
            key = '_' + name
            if key in outside or early[i] != f'var {key}=pkEarly("{key}")':
                return text
            if values:
                if late[i] != f'{key}=Module["{key}"]=wasmExports["{name}"].value':
                    return text
            else:
                match = re.fullmatch(r'(\w+)=pkWrap\("(\w+)",(\d+)\)', late[i])
                if not match or match[1] != key or match[2] != name:
                    return text
                arities.append(match[3])
            early[i] = late[i] = ''
            i += 1
        loop = f'for(let j={start_index};j<{i};j++)'
        early[start_index] = loop + 'pkEarly("_"+pkNames[j])'
        if values:
            late[start_index] = loop + 'Module["_"+pkNames[j]]=wasmExports[pkNames[j]].value'
        else:
            args = ','.join(arities)
            late[start_index] = (f'{{const arity=[{args}];' + loop +
                                 f'pkWrap(pkNames[j],arity[j-{start_index}])}}')
    # Use literals so retained wrapper names do not pin a large split string.
    literals = '","'.join(names)
    grouped = (f'const pkNames=["{literals}"];' + ';'.join(filter(None, early)) +
               ';function pkEarly(' + head + 'for(const pkName of pkNames)' + checks + '}' +
               ';'.join(filter(None, late)) + '}')
    return text[:a] + grouped + text[b:]


# Complete threaded release loader after worker, binding and shader patches.
_PACK_READ_SHA256 = {
    'c12a5150a08cd2b690af3d43fd355f75460e6765b3e66a16d8de3434145c6543',
    '425fbccb4a8bee271424f38ab94ac540243a4074b695072cb9e9f1523130ea15',  # additional mesh pins
}


def direct_pack(text: str) -> str:
    """Use a private buffer on byte streams. Shared reads have their own loader."""
    if hashlib.sha256(text.encode()).hexdigest() not in _PACK_READ_SHA256:
        return text
    helper = (Path(__file__).parent / 'web/pk_pack_direct.js').read_text('utf8')
    start = 'function loadFetch(file, tracker, fileSize, raw) {'
    tracked = 'const tr = getTrackedResponse(response, tracker[file]);'
    hook = ("if(!raw && file==='ProjectKeynes.pck'){"
            "const pack=pkDirectPack(response,fileSize,tracker[file]);if(pack)return pack}")
    return text.replace(start, helper + '\n' + start).replace(tracked, hook + tracked)


def share_pack_reads(text: str) -> str:
    if hashlib.sha256(text.encode()).hexdigest() not in _PACK_READ_SHA256:
        return text
    helper = (Path(__file__).parent / 'web/pk_pack_read.js').read_text('utf8')
    stream = (Path(__file__).parent / 'web/pk_pack_stream.js').read_text('utf8')
    patches = (
        ('function loadFetch(file, tracker, fileSize, raw) {',
         stream + '\nfunction loadFetch(file, tracker, fileSize, raw) {'),
        ('const tr = getTrackedResponse(response, tracker[file]);',
         "if(!raw && file==='ProjectKeynes.pck' && response.body)"
         "return pkReadPack(response,fileSize,tracker[file]);"
         "const tr = getTrackedResponse(response, tracker[file]);"),
        ('destPath === pathOrBuffer && buf instanceof ArrayBuffer,',
         'destPath === pathOrBuffer && (buf instanceof ArrayBuffer || '
         'typeof SharedArrayBuffer!=="undefined" && buf instanceof SharedArrayBuffer),'),
        ('var spawnThread=', helper + '\nvar spawnThread='),
        ('var msg={cmd:"run",', 'var msg={cmd:"run",pkPack,'),
        ('cmd==="run"){', 'cmd==="run"){pkPack=msgData.pkPack;'),
        ('FS.writeFile(path,new Uint8Array(buffer),{canOwn:pkOwn===true})',
         'pkWritePack(path,buffer,pkOwn)'),
        ('return FS.open(path,flags,mode).fd', 'return pkOpen(FS.open(path,flags,mode))'),
        ('getStream:fd=>FS.streams[fd]', 'getStream:fd=>pkRelease(fd)'),
        ('closeStream(fd){FS.streams[fd]=null}', 'closeStream(fd){pkRelease(fd);FS.streams[fd]=null}'),
        ('if(flags&512&&!created){FS.truncate(node,0)}',
         'if(flags&515)pkInvalidate(node);if(flags&512&&!created){FS.truncate(node,0)}'),
        ('MEMFS.resizeFileStorage(node,attr.size)', 'pkInvalidate(node);MEMFS.resizeFileStorage(node,attr.size)'),
        ('var serializedNumCallArgs=callArgs.length*2;',
         'if(ENVIRONMENT_IS_PTHREAD&&pkPack){const ret=pkLocalIO(funcIndex,callArgs);'
         'if(ret!==undefined)return ret}var serializedNumCallArgs=callArgs.length*2;'),
    )
    if any(text.count(src) != 1 for src, _ in patches):
        return text
    for src, dst in patches:
        text = text.replace(src, dst)
    return text


def patch_save_sync(text: str) -> str:
    """Install the commit bridge only on audited Godot 4.6.2 IDBFS implementations."""
    marker = 'var GodotOS='
    helper = (Path(__file__).parent / 'web/pk_save_sync.js').read_text('utf8') + '\n'
    blocks = (
        ('var GodotFS=', ',copy_to_fs:', {
            'dc93d78261141de644d9b075b3bda0dad885ff50a72446c054c6d8490ed5e293',
        }),
        ('var IDBFS=', 'IDBFS.removeRemoteEntry(store,path,done)}}}};', {
            'ce6cadd3c8c9c8538a466cd1b4dcec924d1bb4e6c05208a93e5d6f843b352a08',  # release
            'a865f69bb56e0a9b6dddb67e7256552b494e61065fd4112a660314dfdfa0c8a0',  # debug
        }),
    )
    installed = text.count(helper + marker) == 1
    if text.count(marker) != 1 or text.count('__pkSaveSync') != int(installed):
        raise ValueError('unexpected Web save bridge or GodotOS initializer')
    for start, end, pins in blocks:
        if text.count(start) != 1 or text.count(end) != 1:
            raise ValueError(f'missing or ambiguous Web save template block: {start}')
        first, last = text.index(start), text.index(end) + len(end)
        if last > text.index(marker) or hashlib.sha256(text[first:last].encode()).hexdigest() not in pins:
            raise ValueError(f'unreviewed Web save template block: {start}')
    return text if installed else text.replace(marker, helper + marker)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('loader', type=Path)
    parser.add_argument('--save-sync-only', action='store_true',
                        help='Install the IndexedDB commit bridge after all optional optimizations')
    parser.add_argument('--compact-exports', action='store_true',
                        help='Factor repeated bindings in the verified release template')
    parser.add_argument('--bound-heap-growth', action='store_true',
                        help='Limit extra WASM heap space on the verified release template')
    parser.add_argument('--worker-index', action='store_true',
                        help='Defer private side-module reverse lookups on the page and workers')
    parser.add_argument('--trim-base-fragments', action='store_true',
                        help='Trim verified non-instanced Web warmup fragments')
    parser.add_argument('--group-cpp-bindings', action='store_true',
                        help='Group unused local C++ aliases after release template checks')
    parser.add_argument('--share-pack-reads', action='store_true',
                        help='Stream the main pack to shared storage on the verified threaded loader')
    parser.add_argument('--direct-pack', action='store_true',
                        help='Read the main PCK into its final private buffer on byte streams')
    args = parser.parse_args()
    path = args.loader
    original = path.read_bytes().decode('utf8')
    if args.save_sync_only:
        updated = patch_save_sync(original)
        if updated != original:
            path.write_bytes(updated.encode('utf8'))
        print('[web-pack] verified IndexedDB save commit bridge')
        return
    updated = patch_loader(original)
    if updated != original:
        print('[web-pack] main pack uses the downloaded buffer')
    if args.compact_exports:
        compact = compact_exports(updated)
        print(f'[web-pack] export bindings saved {len(updated) - len(compact)} bytes')
        updated = compact
    if args.bound_heap_growth:
        bounded = bound_heap_growth(updated)
        if bounded != updated:
            print('[web-pack] WASM growth headroom capped at 16 MiB before page alignment')
        updated = bounded
    if args.worker_index:
        indexed = worker_index(updated)
        if indexed != updated:
            print('[web-pack] deferred private page and worker function indexing')
        updated = indexed
    if args.trim_base_fragments:
        updated = trim_base_fragments(updated)
    if args.group_cpp_bindings:
        updated = group_cpp_bindings(updated)
    if args.share_pack_reads:
        shared = share_pack_reads(updated)
        if shared != updated:
            print('[web-pack] shared main-pack reads enabled for Web workers')
        updated = shared
    if args.direct_pack and not args.share_pack_reads:
        direct = direct_pack(updated)
        if direct != updated:
            print('[web-pack] direct main-pack download enabled')
        updated = direct
    if updated == original:
        print('[web-pack] loader unchanged (already patched or unsupported template)')
        return
    path.write_bytes(updated.encode('utf8'))


if __name__ == '__main__':
    main()
