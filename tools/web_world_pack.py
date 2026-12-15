"""Move reviewed world-only assets out of a fresh Godot Web export before compression."""
import argparse
import hashlib
from pathlib import Path
import re
import struct
from tempfile import TemporaryDirectory

if __package__:
    from .pck_audit import Pck, SourceIndex
else:
    from pck_audit import Pck, SourceIndex


MARKER = 'world_visuals.sha256'
MAIN = 'ProjectKeynes.pck'
WORLD = 'world_visuals.pck'
HTML = 'ProjectKeynes.html'
WORKER = 'ProjectKeynes.service.worker.js'
ART = {
    # IconCatalog resolves these in the player scene. The menu crest and
    # controls, as well as the .import and AtlasTexture mappings, stay in boot.
    'assets/military/codex/military_codex_atlas_v1.png',
    'assets/military/papercut/military_atlas_v1.png',
    'assets/icons/paper/buildings_01.png',
    'assets/icons/paper/ui_admin_district_center.png',
    *(f'assets/icons/paper/goods_{i:02}.png' for i in range(1, 6)),
    *(f'assets/icons/paper/professions_{i:02}.png' for i in range(1, 4)),
    # Player HUD and collection art only. The menu also reads the legendary
    # collection frame, cabinet_panel_v2 and frontier_grain. Keep those in boot.
    'assets/icons/paper/ui_states_01.png',
    'assets/icons/paper/ui_situations_01.png',
    'assets/icons/paper/ui_wax_seal.png',
    *(f'assets/ui/ideology_v2/{n}.png' for n in
      ('ideology_sigils_v2', 'card_back_v2',
       'collection_card_frame_rare_v2', 'collection_card_frame_v2', 'ideology_fx_v2',
       'stage_archive_desk', 'stage_archive_desk_soft', 'ideology_frames_v2',
       'fx_sun_burst', 'frame_legendary', 'fx_ribbon_sweep', 'frame_rare')),
    'assets/vfx/settlement_dust.png',
    'assets/textures/weather/fog_cloud_base.png',
    'assets/textures/weather/fog_cloud_erosion.png',
    'assets/textures/weather/valley_fog_noise.png',
    'assets/textures/loading_prebaked_v1/noise_rgba.res',
    *(f'assets/textures/loading_prebaked_v1/material_1024_{i}.res' for i in range(4)),
    *(f'assets/textures/resource_art/{n}.png' for n in
      ('cover_albedo', 'crown_normal', 'fauna_atlas', 'resource_material')),
    *(f'assets/ui/annual_chronicle/{n}.png' for n in
      ('annual_folio', 'annual_seal', 'chronicle_chapter_emblems', 'chronicle_pencil_badge',
       'chronicle_pencil_scene', 'paper_tear_mask')),
    *(f'assets/ui/annual_chronicle/{n}.cutout.webp' for n in
      ('agrarian', 'atomic', 'electrical', 'empire', 'enlightenment', 'exploration',
       'information', 'intelligent', 'kingdom', 'steam', 'stone')),
}


def visual(path):
    return path in ART


def partition(files, imported):
    boot, world = {}, {}
    for name, data in files.items():
        if (name == MARKER or ':' in name or '\\' in name or
                any(part in ('', '.', '..') for part in name.split('/'))):
            raise ValueError(f'invalid or already split entry {name}')
        source = name
        if name.startswith('.godot/imported/') and name.endswith(('.ctex', '.ctexarray')):
            source = imported.get('res://' + name, name).removeprefix('res://')
        (world if visual(source) else boot)[name] = data
    if not world or 'scripts/game/web_world_pack.gdc' not in boot or 'project.binary' not in boot:
        raise ValueError('missing world art, mount script or project settings')
    return boot, world


def unpack(path):
    p = Pck(str(path))
    try:
        if p.pack_version != 3 or p.version[:2] != (4, 6) or p.pack_flags != 2:
            raise ValueError('unsupported PCK header')
        files = {}
        for e in p.entries:
            if (e.flags or e.path in files or '\ufffd' in e.path or e.offset < p.file_base or
                    e.offset + e.size > p.dir_offset):
                raise ValueError(f'unsupported entry {e.path}')
            files[e.path] = p._mm[e.offset:e.offset + e.size]
        return p._mm[:p.file_base], files, SourceIndex('', p).dest_to_source
    finally:
        p.close()


def write(path, header, files):
    data = bytearray(header)
    table = bytearray(struct.pack('<I', len(files)))
    for name, body in files.items():
        raw = name.encode('utf8')
        raw += bytes(-len(raw) % 4)
        table.extend(struct.pack('<I', len(raw)) + raw)
        table.extend(struct.pack('<QQ16sI', len(data) - len(header), len(body), hashlib.md5(body).digest(), 0))
        data.extend(body)
        data.extend(bytes(-len(data) % 16))
    struct.pack_into('<Q', data, 32, len(data))
    data.extend(table)
    path.write_bytes(data)
    if unpack(path)[1] != files:
        raise ValueError(f'PCK roundtrip failed for {path.name}')
    return data


def shell(html, worker, size, boot, digest):
    match = rb'("ProjectKeynes\.pck"\s*:\s*)' + str(size).encode() + rb'(?=\s*[,}])'
    html, n = re.subn(match, lambda m: m[1] + str(len(boot)).encode(), html)
    key = b'"ProjectKeynes.pck",'
    version = hashlib.sha256(boot).hexdigest()[:16].encode()
    worker, versions = re.subn(rb"const CACHE_VERSION = '[a-f0-9|]+';",
                               b"const CACHE_VERSION = '" + version + b"';", worker)
    if n != 1 or versions != 1 or worker.count(key) != 1 or b'world_visuals.pck' in worker:
        raise ValueError('unsupported or already modified Web shell')
    return html, worker.replace(key, key + b'"world_visuals.pck?v=' + digest.encode() + b'",')


def split(root):
    header, files, imported = unpack(root / MAIN)
    boot, world = partition(files, imported)
    with TemporaryDirectory(dir=root) as temp:
        stage = Path(temp)
        digest = hashlib.sha256(write(stage / WORLD, header, world)).hexdigest()
        boot[MARKER] = digest.encode()
        main = write(stage / MAIN, header, boot)
        html, worker = shell((root / HTML).read_bytes(), (root / WORKER).read_bytes(),
                             (root / MAIN).stat().st_size, main, digest)
        (stage / HTML).write_bytes(html)
        (stage / WORKER).write_bytes(worker)
        for name in (WORLD, WORKER, HTML, MAIN):
            (stage / name).replace(root / name)
    print(f'[world-pack] {len(world)} entries, boot {len(main)} bytes, world SHA256 {digest}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', required=True, type=Path)
    split(parser.parse_args().root)
