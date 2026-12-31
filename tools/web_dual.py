"""Attach the official threadless dlink runtime to a threaded Godot Web export."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import zipfile

if __package__:
    from .patch_web_pack import patch_save_sync, patch_loader, bound_heap_growth
else:
    from patch_web_pack import patch_save_sync, patch_loader, bound_heap_growth

ROOT = Path(__file__).resolve().parents[1]
SELECTOR = ROOT / 'tools/web/pk_runtime_selector.js'
NATIVE = ROOT / 'Project/project-keynes/addons/dots_ext/bin/web'
ENGINE = 'ProjectKeynes'
COMPAT = 'PKCompat'
PARTS = ('.js', '.wasm', '.side.wasm', '.audio.worklet.js', '.audio.position.worklet.js')


def module(mode, compat=False):
    return f'libdots_ext.web.template_{mode}.wasm32' + ('.nothreads' if compat else '') + '.wasm'


def patch_html(html, mode, size, versions=None):
    # Only replace the stock boot block. Keep the splash, DPR policy, front menu and watchdog.
    boot = re.compile(r'<script src="ProjectKeynes\.js"></script>\s*<script>\s*'
                      r'const GODOT_CONFIG = (\{[^\n]*\});\s*const GODOT_THREADS_ENABLED = true;'
                      r'\s*const engine = new Engine\(GODOT_CONFIG\);.*?</script>', re.S)
    matches = list(boot.finditer(html))
    if len(matches) != 1:
        raise ValueError('expected one fresh threaded Godot 4.6 Web shell')
    match = matches[0]
    original = json.loads(match[1])
    if original.get('executable') != ENGINE or original.get('gdextensionLibs') != [module(mode)]:
        raise ValueError('unexpected standard engine or native extension set')
    compat = dict(original, executable=COMPAT, mainPack=ENGINE+'.pck',
                  gdextensionLibs=[module(mode, True)], ensureCrossOriginIsolationHeaders=False,
                  fileSizes={ENGINE+'.pck': original['fileSizes'][ENGINE+'.pck'], COMPAT+'.wasm': size})
    for key in ('emscriptenPoolSize', 'godotPoolSize'):
        compat.pop(key, None)
    config = json.dumps(compat, separators=(',', ':')).replace('</', '<\\/')
    call_args = config if not versions else config + ',' + json.dumps(versions, separators=(',', ':'), sort_keys=True)
    block = ('<script>\nconst GODOT_CONFIG = ' + match[1] + ';\n' +
             SELECTOR.read_text('utf8') + '\npkStartWeb(GODOT_CONFIG,' + call_args + ');\n</script>')
    page = html[:match.start()] + block + html[match.end():]
    page = re.sub(r'<link rel="preload" as="fetch" href="[^"]+\.(?:wasm|pck)" crossorigin>', '', page)
    return page.replace('<!-- pk-web-preload -->', '<!-- pk-web-dual -->')


def patch_worker(worker, version, extra):
    # The shared cache must not install the standard JS on a compatibility-only client.
    match = re.search(r'const CACHED_FILES = (\[.*?\]);', worker)
    if not match or worker.count('FULL_CACHE.some(') != 1:
        raise ValueError('unexpected service worker layout')
    eager = json.loads(match[1])
    optional = [name for name in eager if name.endswith('.js')]
    common = [name for name in eager if name not in optional]
    if not common or ENGINE+'.js' not in optional:
        raise ValueError('unexpected service worker precache')
    worker = worker.replace(match[0], 'const CACHED_FILES = ' + json.dumps(common) + ';\n'
                            'const RUNTIME_FILES = ' + json.dumps(optional + extra) + ';')
    worker = worker.replace(
        'FULL_CACHE.some(',
        'RUNTIME_FILES.includes(local.split("?")[0]) || FULL_CACHE.some((v) => v === local.split("?")[0]) || FULL_CACHE.some('
    )
    worker, count = re.subn(r"const CACHE_VERSION = '[a-f0-9|]+';", f"const CACHE_VERSION = '{version}';", worker)
    if count != 1:
        raise ValueError('unexpected service worker cache version')
    return worker


def install(root, mode, templates):
    html = root / (ENGINE + '.html')
    worker = root / (ENGINE + '.service.worker.js')
    native = NATIVE / module(mode, True)
    standard = root / module(mode)
    if not native.is_file() or not standard.is_file():
        raise ValueError('missing matching threads=yes/no native builds; rebuild without skip-native')
    with zipfile.ZipFile(templates / f'web_dlink_nothreads_{mode}.zip') as archive:
        files = {COMPAT+part: archive.read('godot'+part) for part in PARTS}
    loader = files[COMPAT+'.js'].decode()
    if mode == 'release':
        loader = bound_heap_growth(patch_loader(loader))
    files[COMPAT+'.js'] = patch_save_sync(loader).encode()
    files[native.name] = native.read_bytes()
    if files[native.name][:8] != b'\0asm\x01\0\0\0' or files[native.name] == standard.read_bytes():
        raise ValueError('invalid or duplicate compatibility module')
    versions = {name: hashlib.sha256(data).hexdigest()[:12] for name, data in files.items()}
    for name in [ENGINE+'.js', ENGINE+'.wasm', ENGINE+'.side.wasm', ENGINE+'.pck', standard.name]:
        versions[name] = hashlib.sha256((root / name).read_bytes()).hexdigest()[:12]
    page = patch_html(html.read_text('utf8'), mode, len(files[COMPAT+'.wasm']), versions)
    old = worker.read_text('utf8')
    stamp = hashlib.sha256((page + old).encode())
    for data in files.values():
        stamp.update(data)
    for name in [ENGINE+'.js', ENGINE+'.wasm', ENGINE+'.side.wasm', ENGINE+'.pck', standard.name]:
        stamp.update((root / name).read_bytes())
    sw = patch_worker(old, stamp.hexdigest()[:16], list(files))
    for name, data in files.items():
        (root / name).write_bytes(data)
    worker.write_bytes(sw.encode())
    html.write_bytes(page.encode())
    print(f'[web-dual] {mode}: one game pack, threaded + inline engines, {native.name}, versioned={len(versions)}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, required=True)
    parser.add_argument('--mode', choices=['release', 'debug'], default='release')
    parser.add_argument('--templates', type=Path)
    args = parser.parse_args()
    install(args.root, args.mode, args.templates or Path(os.environ['APPDATA']) / 'Godot/export_templates/4.6.2.stable')

