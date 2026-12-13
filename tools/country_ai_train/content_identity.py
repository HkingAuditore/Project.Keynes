"""Fingerprint actual simulation sources and prebakes, not just their manifest."""
import hashlib
import json
import re
import platform
import sys
from pathlib import Path


def live_build(project, tag=None):
    """Only accept the unambiguous desktop debug layout used by headless collection."""
    if tag is None:
        os_name = {'win32':'windows', 'darwin':'macos', 'linux':'linux'}.get(sys.platform)
        arch = platform.machine().lower()
        tag = f"{os_name}.debug.{'x86_64' if arch=='amd64' else arch}"
    if tag not in ('windows.debug.x86_64','linux.debug.x86_64','macos.debug.arm64','macos.debug.x86_64'):
        raise ValueError('unsupported host revision')
    manifest = 'addons/dots_ext/dots_ext.gdextension'
    try:
        cfg = (project/'.godot/extension_list.cfg').read_text(encoding='utf8')
        if cfg.strip() != 'res://'+manifest:
            raise ValueError('unexpected extension list')
        section = None
        paths = []
        for raw in (project/manifest).read_text(encoding='utf8',errors='replace').splitlines():
            line = raw.partition(';')[0].strip()
            if line.startswith('['):
                section = line
            elif section == '[libraries]' and line:
                key, _, value = line.partition('=')
                key = key.strip()
                if not re.fullmatch(r'[a-z0-9_.]+',key):
                    raise ValueError('invalid extension key')
                if key == tag:
                    paths.append(value.strip())
                elif set(key.split('.')) <= set(tag.split('.')) or (key.startswith(tag.split('.')[0]+'.') and
                        'release' not in key.split('.') and key not in ('macos.debug.arm64','macos.debug.x86_64')):
                    raise ValueError('ambiguous extension revision')
        if len(paths)!=1 or not re.fullmatch(r'"res://addons/dots_ext/bin/[a-zA-Z0-9_./-]+"',paths[0]):
            raise ValueError('missing or invalid native revision')
        rel = paths[0][7:-1]
        if any(p in ('','.','..') for p in rel.split('/')):
            raise ValueError('invalid native path')
        def sha(path):
            return hashlib.sha256((project/path).read_bytes()).hexdigest().upper()
        return sha(rel)+':catalog-'+sha('data/loading_catalog_v1/sources.json')
    except OSError as exc:
        raise ValueError('missing native revision') from exc


def check_build(project, build, tag=None):
    if live_build(project,tag) != build:
        raise ValueError('native binary or catalog revision changed')


def fingerprint(project):
    files = {}
    for part in ('scripts', 'data'):
        root = project/part
        if not root.is_dir():
            raise ValueError(f'missing project {part}')
        for path in root.rglob('*'):
            if path.is_file() and path.suffix not in ('.md', '.uid'):
                files[path.relative_to(project).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    manifest = 'data/loading_catalog_v1/sources.json'
    if manifest not in files or not any(name.startswith('scripts/') for name in files):
        raise ValueError('missing loading catalog or scripts')
    content = json.dumps(files, sort_keys=True, separators=(',', ':')).encode()
    return hashlib.sha256(content).hexdigest()


def require_source(identity, expected):
    fields = identity.split(':')
    if (not isinstance(expected, str) or not re.fullmatch('[0-9a-f]{64}', expected)
            or fields.count('src1') != 1 or identity.partition(':src1:')[2].split(':')[0] != expected):
        raise ValueError('missing or changed source fingerprint')


def source_bound(build, report):
    native = report.get('native_build')
    if native is not None or ':catalog-' in build:
        if not isinstance(native,str) or not re.fullmatch('[A-F0-9]{64}:catalog-[A-F0-9]{64}',native) or not build.startswith(native+':'):
            raise ValueError('native build mismatch')
    source = report.get('source_sha256')
    if ':src1:' not in build and source is None:
        # Offline inspection of old diagnostics cannot prove live identity.
        return False
    require_source(build, source)
    return True


def check_content(project, expected):
    if fingerprint(project) != expected:
        raise ValueError('simulation sources changed during capture')


if __name__ == '__main__':
    print(live_build(Path(sys.argv[1])))