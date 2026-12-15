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
# Full warmup + gameplay slow-shader captures (desktop 28 pairs, mobile 19 pairs).
FULL_WARMUP_PINS = {
    'desktop': '9a693016209921918cc5535ec879d2681ee0cdc7707f44732a64cc0b918559aa',
    'mobile': '5a9f7528490070c49a183040cd2a76a88a9bb1875a86765ebff4a16a34aa7f8e',
}
HOOK = 'GLctx.shaderSource(GL.shaders[shader],pkBaseFragment(source))'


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
        HOOK, HOOK + ';if(source.length===72291)pkPrelink(GLctx,pkFragmentHash(source),pkFragmentHash)')
    if not check:
        for name, data in files.items():
            (loader.parent / name).write_bytes(data)
        loader.write_bytes(updated.encode('utf8'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('loader', type=Path)
    parser.add_argument('captures', type=Path)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    install(args.loader, args.captures, args.check)
