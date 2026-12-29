"""Install optional same-context WebGL startup prelink hints for a release."""
import argparse
import base64
import hashlib
from pathlib import Path


# Reviewed Godot 4.6.2 ANGLE pairs. Hints are never substituted for engine code.
PINS = {
    'desktop': '842fc43b7d912ff282c2dbd639f8c0a492833bbb36ea2d6e10e4416cb78661cd',
    'mobile': '16828e10a6f9edc195a9bb4f2b1a02e4fac8b02bdc6c4cd379ad8c31f9282f91',
}
# Desktop also draws a separate building ground decal. Mobile omits it.
EXTENDED_PINS = {
    'desktop': 'ec73080a9eb7dcec1efaf76e99f30e55510408505e2dd0a08f33440f9d968b46',
    'mobile': 'ecf64a33fbb9e2bddc37c54d446c9bceb2de85673b134205021367c5e3ce7f9f',
}
# Optional desktop map preview, paired with the existing extended mobile profile.
MENU_DESKTOP_SHA256 = '137f3ee24ab0f0b24d9e7f142c1e93a776ab37637c99b78952928404fd16b833'
# Full warmup + gameplay slow-shader captures (desktop 27 pairs, mobile 10 pairs).
FULL_WARMUP_PINS = {
    'desktop': 'c470a9b9e608082c9d2e743e769f8cea40689d7412de3fc45a7d073c26fa7aca',
    'mobile': 'dd92dcc768f5d4ae173fa208559b8357fe0ab912ecb4b534b5ca2abc6f95cbdf',
}
HOOK = 'GLctx.shaderSource(GL.shaders[shader],pkBaseFragment(source))'
# Publishes the starter once the engine has a GL context; web_shader_warmup.gd calls it.
START = 'if(typeof window!=="undefined")window.__pkPrelink=()=>{pkPrelink(GLctx)}'


STAMP = 'sources.sha256'
PROJECT = Path(__file__).resolve().parents[1] / 'Project' / 'project-keynes'
# Everything that changes the GLSL the browser receives from project code.
SOURCES = (
    'shaders/**/*.gdshader',
    'shaders/**/*.gdshaderinc',
    'scripts/rendering/*shader_variants.gd',
    'scripts/rendering/web_shader_warmup.gd',
    'scripts/rendering/web_warmed_shaders.gd',
    'scripts/rendering/building_visual_assets.gd',
)


def source_digest(project: Path = PROJECT) -> str:
    """Hash shader inputs, ignoring line endings and whole-line comments."""
    paths = sorted({p for pattern in SOURCES for p in project.glob(pattern)},
                   key=lambda p: p.relative_to(project).as_posix())
    if not paths:
        raise ValueError(f'no shader sources under {project}')
    digest = hashlib.sha256()
    for path in paths:
        lines = path.read_text('utf8').splitlines()
        comment = '#' if path.suffix == '.gd' else '//'
        text = '\n'.join('' if line.lstrip().startswith(comment) else line for line in lines)
        digest.update(path.relative_to(project).as_posix().encode() + b'\0' + text.encode() + b'\0')
    return digest.hexdigest()


def stale_reason(directory: Path, project: Path = PROJECT) -> str:
    """Empty only when the captures were stamped against these exact sources."""
    stamp = directory / STAMP
    if not stamp.is_file():
        return 'captures carry no source stamp'
    if stamp.read_text('utf8').strip() != source_digest(project):
        return 'shader sources changed after the captures were taken'
    return ''


def install(loader: Path, directory: Path, check: bool = False) -> None:
    source = loader.read_bytes().decode('utf8')
    if 'function pkFragmentHash(' not in source or source.count(HOOK) != 1 or 'function pkPrelink(' in source:
        raise ValueError('expected a fresh release loader with base-fragment trimming')
    helper = Path(__file__).with_name('web').joinpath('pk_prelink.js').read_text('utf8')
    files = {}
    profiles = [
        PINS,
        EXTENDED_PINS,
        dict(EXTENDED_PINS, desktop=MENU_DESKTOP_SHA256),
        FULL_WARMUP_PINS,
    ]
    for mode in PINS:
        name = f'pk_{mode}.json'
        data = (directory / name).read_bytes()
        digest = hashlib.sha256(data).digest()
        profiles = [pins for pins in profiles if pins[mode] == digest.hex()]
        if not profiles:
            raise ValueError(f'unreviewed shader capture: incompatible or unknown profile for {name}')
        files[name] = data
        helper = helper.replace(f'__{mode}__', base64.b64encode(digest).decode('ascii'))
    marker = 'var _emscripten_glShaderSource='
    if source.count(marker) != 1:
        raise ValueError('unexpected WebGL template')
    updated = helper + '\n' + source.replace(
        HOOK, HOOK + ';' + START)
    if not check:
        for name, data in files.items():
            (loader.parent / name).write_bytes(data)
        loader.write_bytes(updated.encode('utf8'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('loader', type=Path, nargs='?')
    parser.add_argument('captures', type=Path)
    parser.add_argument('--check', action='store_true')
    parser.add_argument('--stamp', action='store_true', help='record the current shader sources')
    parser.add_argument('--strict', action='store_true', help='fail on stale captures')
    args = parser.parse_args()
    if args.stamp:
        (args.captures / STAMP).write_text(source_digest() + '\n', 'utf8')
    else:
        if args.loader is None:
            parser.error('loader is required')
        reason = stale_reason(args.captures)
        if reason:
            print(f'=== WARNING: shader prelink is stale: {reason} ===\n'
                  '=== Web first-load shader compilation may be several times slower. ===\n'
                  '=== Recapture with tools/web/capture_prelink.js (docs/guides/web-export.md). ===')
            if args.strict:
                raise SystemExit(1)
        install(args.loader, args.captures, args.check)
