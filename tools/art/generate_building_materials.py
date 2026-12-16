#!/usr/bin/env python3
"""Generate seamless 16-layer painterly building material Texture2DArray sheets.

Produces two 1024x1024 (4x4 grid of 256x256 seamless tiles) PNG assets:
  - building_mat_albedo.png : sRGB painterly albedo for BM_THATCH (0) .. BM_STONE (15)
  - building_mat_aux.png    : R=tangent normal.x, G=tangent normal.y, B=roughness, A=micro_ao

Also writes matching Godot 4 `2d_array_texture` .import files (4x4 slices, VRAM
compressed, mipmaps enabled) if they do not exist yet. Artists can replace either
PNG directly with hand-painted artwork without touching code or shaders.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import numpy as np
from PIL import Image

TILE = 256
GRID = 4
ATLAS = TILE * GRID  # 1024x1024 -> 16 slices of 256x256

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_OUT_DIR = ROOT / "Project/project-keynes/assets/textures/building_materials"


def _periodic_value_noise(size: int, freq: int, rng: np.random.Generator) -> np.ndarray:
    """Bilinear-quintic smooth periodic value noise on [0, 1] with exact tile wrap."""
    grid = rng.random((freq, freq), dtype=np.float32)
    coords = np.linspace(0.0, float(freq), size, endpoint=False, dtype=np.float32)
    x0 = np.floor(coords).astype(np.int32) % freq
    x1 = (x0 + 1) % freq
    fx = coords - np.floor(coords)
    ux = fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0)
    y0 = x0[:, None]
    y1 = x1[:, None]
    uy = ux[:, None]
    v00 = grid[y0, x0[None, :]]
    v10 = grid[y0, x1[None, :]]
    v01 = grid[y1, x0[None, :]]
    v11 = grid[y1, x1[None, :]]
    top = v00 + (v10 - v00) * ux[None, :]
    bot = v01 + (v11 - v01) * ux[None, :]
    return top + (bot - top) * uy


def _periodic_fbm(size: int, freqs: tuple[int, ...], weights: tuple[float, ...],
                  rng: np.random.Generator) -> np.ndarray:
    acc = np.zeros((size, size), dtype=np.float32)
    wsum = 0.0
    for f, w in zip(freqs, weights):
        acc += _periodic_value_noise(size, f, rng) * w
        wsum += w
    return acc / max(wsum, 1e-6)


def _periodic_aniso(size: int, fx: int, fy: int, rng: np.random.Generator) -> np.ndarray:
    """Anisotropic periodic noise (different frequencies along x and y)."""
    grid = rng.random((fy, fx), dtype=np.float32)
    cx = np.linspace(0.0, float(fx), size, endpoint=False, dtype=np.float32)
    cy = np.linspace(0.0, float(fy), size, endpoint=False, dtype=np.float32)
    x0 = np.floor(cx).astype(np.int32) % fx
    x1 = (x0 + 1) % fx
    y0 = np.floor(cy).astype(np.int32) % fy
    y1 = (y0 + 1) % fy
    tx = cx - np.floor(cx)
    ty = cy - np.floor(cy)
    ux = tx * tx * (3.0 - 2.0 * tx)
    uy = ty * ty * (3.0 - 2.0 * ty)
    v00 = grid[y0[:, None], x0[None, :]]
    v10 = grid[y0[:, None], x1[None, :]]
    v01 = grid[y1[:, None], x0[None, :]]
    v11 = grid[y1[:, None], x1[None, :]]
    return (v00 + (v10 - v00) * ux[None, :]) * (1.0 - uy[:, None]) + \
           (v01 + (v11 - v01) * ux[None, :]) * uy[:, None]


def _smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / max(edge1 - edge0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _lerp_rgb(c0: tuple[float, float, float], c1: tuple[float, float, float],
              t: np.ndarray) -> np.ndarray:
    a = np.asarray(c0, dtype=np.float32)[None, None, :]
    b = np.asarray(c1, dtype=np.float32)[None, None, :]
    return a + (b - a) * np.clip(t, 0.0, 1.0)[..., None]


def _height_to_normal_xy(height: np.ndarray, strength: float) -> tuple[np.ndarray, np.ndarray]:
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * (0.5 * strength)
    dy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * (0.5 * strength)
    inv = 1.0 / np.sqrt(dx * dx + dy * dy + 1.0)
    nx = np.clip(-dx * inv * 0.5 + 0.5, 0.0, 1.0)
    ny = np.clip(-dy * inv * 0.5 + 0.5, 0.0, 1.0)
    return nx, ny


def _staggered_courses(rows: int, cols: int, rng: np.random.Generator,
                       mortar_x: float = 0.06, mortar_y: float = 0.12):
    """Periodic staggered course coordinates + per-tile deterministic jitter."""
    u = np.linspace(0.0, 1.0, TILE, endpoint=False, dtype=np.float32)[None, :]
    v = np.linspace(0.0, 1.0, TILE, endpoint=False, dtype=np.float32)[:, None]
    rv = v * float(rows)
    row_id = np.floor(rv).astype(np.int32) % rows
    fy = rv - np.floor(rv)
    shift = (row_id & 1).astype(np.float32) * 0.5
    ru = u * float(cols) + shift
    col_id = np.floor(ru).astype(np.int32) % cols
    fx = ru - np.floor(ru)
    table = rng.random((rows, cols), dtype=np.float32)
    tile_j = table[row_id, col_id]
    joint_x = _smoothstep(0.0, mortar_x, np.minimum(fx, 1.0 - fx))
    joint_y = _smoothstep(0.0, mortar_y, fy) * _smoothstep(0.0, mortar_y * 0.6, 1.0 - fy)
    return fx, fy, tile_j, joint_x, joint_y


def _synth_layer(layer: int) -> tuple[np.ndarray, np.ndarray]:
    """Return (albedo_rgb [256,256,3], aux_rgba [256,256,4]) in [0, 1]."""
    rng = np.random.default_rng(20261216 + layer * 977)
    u = np.linspace(0.0, 1.0, TILE, endpoint=False, dtype=np.float32)[None, :]
    v = np.linspace(0.0, 1.0, TILE, endpoint=False, dtype=np.float32)[:, None]
    fbm = _periodic_fbm(TILE, (4, 8, 16, 32), (0.45, 0.30, 0.17, 0.08), rng)
    fine = _periodic_fbm(TILE, (16, 32, 64), (0.50, 0.32, 0.18), rng)

    rough = np.full((TILE, TILE), 0.84, dtype=np.float32)
    ao = np.full((TILE, TILE), 1.0, dtype=np.float32)
    height = fbm.copy()
    n_strength = 2.6

    if layer == 0:  # BM_THATCH: layered warm ochre reed bundles + soft course shadows
        strands = _periodic_aniso(TILE, 48, 8, rng)
        weft = _periodic_aniso(TILE, 96, 12, rng)
        course = (v * 6.0 + (fbm - 0.5) * 0.32) % 1.0
        step_sh = _smoothstep(0.0, 0.22, course)
        rgb = _lerp_rgb((0.49, 0.40, 0.24), (0.67, 0.56, 0.34), strands * 0.65 + fbm * 0.35)
        rgb *= (0.82 + 0.24 * weft)[..., None] * (0.78 + 0.22 * step_sh)[..., None]
        moss = _smoothstep(0.64, 0.86, fbm) * 0.30
        rgb = rgb * (1.0 - moss[..., None]) + np.asarray((0.35, 0.39, 0.23), dtype=np.float32) * moss[..., None]
        height = strands * 0.45 + course * 0.35 + weft * 0.20
        ao = 0.72 + 0.28 * step_sh
        rough[:] = 0.90
        n_strength = 3.2

    elif layer == 1:  # BM_SHINGLE: weathered cedar wood shakes
        fx, fy, tj, jx, jy = _staggered_courses(10, 12, rng, 0.07, 0.14)
        grain = _periodic_aniso(TILE, 64, 10, rng)
        rgb = _lerp_rgb((0.38, 0.31, 0.25), (0.53, 0.44, 0.35), tj * 0.65 + fbm * 0.35)
        rgb *= (0.88 + 0.20 * grain)[..., None]
        overhang = 0.72 + 0.28 * _smoothstep(0.0, 0.22, fy)
        seam = 0.80 + 0.20 * jx
        rgb *= (overhang * seam)[..., None]
        height = fy * 0.45 + tj * 0.25 + grain * 0.18 + jx * 0.12
        ao = overhang * (0.85 + 0.15 * jx)
        rough[:] = 0.84
        n_strength = 3.0

    elif layer == 2:  # BM_TILE: painterly Mediterranean terracotta barrel tiles
        fx, fy, tj, jx, jy = _staggered_courses(8, 12, rng, 0.05, 0.16)
        barrel = 0.5 + 0.5 * np.cos(u * 2.0 * np.pi * 12.0)
        rgb = _lerp_rgb((0.58, 0.30, 0.19), (0.74, 0.45, 0.28), tj * 0.58 + fbm * 0.42)
        overhang = 0.74 + 0.26 * _smoothstep(0.0, 0.24, fy)
        ridge_lit = 0.84 + 0.24 * barrel
        rgb *= (overhang * ridge_lit)[..., None]
        moss = _smoothstep(0.68, 0.88, fbm) * (1.0 - barrel) * 0.28
        rgb = rgb * (1.0 - moss[..., None]) + np.asarray((0.36, 0.39, 0.24), dtype=np.float32) * moss[..., None]
        height = barrel * 0.55 + fy * 0.30 + fine * 0.15
        ao = (0.74 + 0.26 * barrel) * overhang
        rough = 0.68 + 0.12 * (1.0 - barrel)
        n_strength = 3.8

    elif layer == 3:  # BM_SLATE: cool blue-charcoal overlapping stone slates
        fx, fy, tj, jx, jy = _staggered_courses(11, 10, rng, 0.06, 0.14)
        rgb = _lerp_rgb((0.28, 0.31, 0.36), (0.41, 0.43, 0.48), tj * 0.65 + fbm * 0.35)
        overhang = 0.72 + 0.28 * _smoothstep(0.0, 0.20, fy)
        rgb *= (overhang * (0.84 + 0.16 * jx))[..., None]
        rgb *= (0.94 + 0.12 * fine)[..., None]
        height = fy * 0.48 + jx * 0.18 + tj * 0.20 + fine * 0.14
        ao = overhang * (0.84 + 0.16 * jx)
        rough = 0.52 + 0.16 * fbm
        n_strength = 3.0

    elif layer == 4:  # BM_METAL: corrugated standing-seam steel with mild weathering
        rib = 0.5 + 0.5 * np.sin(u * 2.0 * np.pi * 20.0)
        seam = _smoothstep(0.04, 0.10, np.abs(((v * 4.0) % 1.0) - 0.5) * 2.0)
        rgb = _lerp_rgb((0.46, 0.48, 0.50), (0.60, 0.62, 0.63), rib * 0.45 + fbm * 0.55)
        rust = _smoothstep(0.62, 0.86, fbm) * 0.34
        rgb = rgb * (1.0 - rust[..., None]) + np.asarray((0.48, 0.34, 0.25), dtype=np.float32) * rust[..., None]
        rgb *= (0.86 + 0.14 * seam)[..., None]
        height = rib * 0.62 + seam * 0.20 + fine * 0.18
        ao = 0.82 + 0.18 * rib
        rough = 0.34 + 0.38 * rust
        n_strength = 3.4

    elif layer == 5:  # BM_BITUMEN: warm charcoal gravel-tar flat roof membrane
        pebble = _periodic_fbm(TILE, (24, 48, 64), (0.40, 0.35, 0.25), rng)
        strip = _smoothstep(0.03, 0.08, np.abs(((v * 4.0) % 1.0) - 0.5) * 2.0)
        rgb = _lerp_rgb((0.24, 0.24, 0.25), (0.35, 0.34, 0.34), fbm * 0.55 + pebble * 0.45)
        rgb *= (0.88 + 0.12 * strip)[..., None]
        height = pebble * 0.55 + strip * 0.25 + fbm * 0.20
        ao = 0.88 + 0.12 * strip
        rough[:] = 0.86
        n_strength = 2.0

    elif layer == 6:  # BM_CONCRETE: architectural cast concrete roof deck
        gx = np.abs(((u * 4.0) % 1.0) - 0.5) * 2.0
        gy = np.abs(((v * 4.0) % 1.0) - 0.5) * 2.0
        seam = _smoothstep(0.03, 0.08, np.minimum(1.0 - gx, 1.0 - gy))
        rgb = _lerp_rgb((0.54, 0.53, 0.50), (0.67, 0.66, 0.62), fbm * 0.65 + fine * 0.35)
        rgb *= (0.86 + 0.14 * seam)[..., None]
        height = seam * 0.35 + fbm * 0.40 + fine * 0.25
        ao = 0.84 + 0.16 * seam
        rough = 0.78 + 0.10 * fbm
        n_strength = 1.8

    elif layer == 7:  # BM_GLASS: skylight curtain-wall glass grid
        gx = np.abs(((u * 6.0) % 1.0) - 0.5) * 2.0
        gy = np.abs(((v * 6.0) % 1.0) - 0.5) * 2.0
        pane = _smoothstep(0.06, 0.12, np.minimum(1.0 - gx, 1.0 - gy))
        pane_id = _periodic_value_noise(TILE, 6, rng)
        glass = _lerp_rgb((0.28, 0.40, 0.49), (0.44, 0.58, 0.66), fbm * 0.55 + pane_id * 0.45)
        frame = np.asarray((0.36, 0.38, 0.41), dtype=np.float32)[None, None, :]
        rgb = frame * (1.0 - pane[..., None]) + glass * pane[..., None]
        height = (1.0 - pane) * 0.65 + fbm * 0.15
        ao = 0.82 + 0.18 * pane
        rough = 0.55 * (1.0 - pane) + 0.18 * pane
        n_strength = 2.8

    elif layer == 8:  # BM_GREEN: eco roof foliage clusters + planter strips
        clump = _periodic_fbm(TILE, (6, 12, 24, 48), (0.35, 0.30, 0.22, 0.13), rng)
        gx = np.abs(((u * 2.0) % 1.0) - 0.5) * 2.0
        gy = np.abs(((v * 2.0) % 1.0) - 0.5) * 2.0
        border = 1.0 - _smoothstep(0.05, 0.11, np.minimum(1.0 - gx, 1.0 - gy))
        leaf = _lerp_rgb((0.28, 0.40, 0.22), (0.45, 0.56, 0.30), clump)
        curb = np.asarray((0.55, 0.54, 0.50), dtype=np.float32)[None, None, :]
        rgb = leaf * (1.0 - border[..., None]) + curb * border[..., None]
        height = clump * 0.70 + border * 0.25
        ao = 0.78 + 0.22 * clump
        rough[:] = 0.88
        n_strength = 2.6

    elif layer == 9:  # BM_COPPER: oxidized verdigris standing-seam dome sheets
        seam = _smoothstep(0.04, 0.10, np.abs(((u * 10.0) % 1.0) - 0.5) * 2.0)
        rgb = _lerp_rgb((0.32, 0.50, 0.43), (0.48, 0.66, 0.57), fbm * 0.65 + fine * 0.35)
        bronze = _smoothstep(0.66, 0.88, 1.0 - fbm) * 0.26
        rgb = rgb * (1.0 - bronze[..., None]) + np.asarray((0.45, 0.38, 0.26), dtype=np.float32) * bronze[..., None]
        rgb *= (0.84 + 0.16 * seam)[..., None]
        height = (1.0 - seam) * 0.55 + fbm * 0.30 + fine * 0.15
        ao = 0.85 + 0.15 * seam
        rough = 0.42 + 0.16 * fbm
        n_strength = 2.6

    elif layer == 10:  # BM_EARTH: sun-baked desert adobe / rammed plaster
        trowel = _periodic_aniso(TILE, 14, 10, rng)
        rgb = _lerp_rgb((0.50, 0.42, 0.31), (0.64, 0.54, 0.40), fbm * 0.55 + trowel * 0.45)
        rgb *= (0.92 + 0.14 * fine)[..., None]
        height = trowel * 0.45 + fbm * 0.35 + fine * 0.20
        ao = 0.88 + 0.12 * fbm
        rough[:] = 0.92
        n_strength = 2.2

    elif layer == 11:  # BM_HAY: golden sun-bleached barn straw bundles
        strands = _periodic_aniso(TILE, 56, 10, rng)
        rgb = _lerp_rgb((0.62, 0.51, 0.27), (0.78, 0.66, 0.38), strands * 0.60 + fbm * 0.40)
        rgb *= (0.88 + 0.20 * fine)[..., None]
        height = strands * 0.65 + fine * 0.35
        ao = 0.80 + 0.20 * strands
        rough[:] = 0.92
        n_strength = 3.0

    elif layer == 12:  # BM_CHARCOAL: sooty industrial slag / coal-ash roof
        grit = _periodic_fbm(TILE, (12, 24, 48), (0.45, 0.35, 0.20), rng)
        rgb = _lerp_rgb((0.18, 0.17, 0.16), (0.34, 0.30, 0.26), grit)
        height = grit * 0.70 + fbm * 0.30
        ao = 0.76 + 0.24 * grit
        rough[:] = 0.90
        n_strength = 2.8

    elif layer == 13:  # BM_BRICK: warm hand-painted kiln-fired brick courses
        fx, fy, tj, jx, jy = _staggered_courses(12, 6, rng, 0.08, 0.16)
        mortar = jx * jy
        brick = _lerp_rgb((0.48, 0.27, 0.19), (0.64, 0.38, 0.26), tj * 0.62 + fbm * 0.38)
        brick *= (0.92 + 0.14 * fine)[..., None]
        grout = np.asarray((0.52, 0.48, 0.42), dtype=np.float32)[None, None, :]
        rgb = grout * (1.0 - mortar[..., None]) + brick * mortar[..., None]
        height = mortar * 0.55 + fine * 0.25 + tj * 0.20
        ao = 0.76 + 0.24 * mortar
        rough[:] = 0.82
        n_strength = 3.2

    elif layer == 14:  # BM_SOLAR: crisp dark indigo PV array with silver busbars
        gx = (u * 4.0) % 1.0
        gy = (v * 6.0) % 1.0
        panel = _smoothstep(0.05, 0.10, np.minimum(gx, 1.0 - gx)) * \
                _smoothstep(0.06, 0.12, np.minimum(gy, 1.0 - gy))
        bus = 1.0 - _smoothstep(0.02, 0.05, np.abs(((u * 16.0) % 1.0) - 0.5) * 2.0)
        cell_col = _lerp_rgb((0.11, 0.16, 0.29), (0.18, 0.25, 0.40), fbm * 0.5 + fine * 0.5)
        cell_col = cell_col * (1.0 - (bus * panel * 0.28)[..., None]) + \
                   np.asarray((0.65, 0.70, 0.78), dtype=np.float32) * (bus * panel * 0.28)[..., None]
        frame = np.asarray((0.56, 0.58, 0.58), dtype=np.float32)[None, None, :]
        rgb = frame * (1.0 - panel[..., None]) + cell_col * panel[..., None]
        height = (1.0 - panel) * 0.50 + fine * 0.10
        ao = 0.84 + 0.16 * panel
        rough = 0.55 * (1.0 - panel) + 0.22 * panel
        n_strength = 2.4

    else:  # layer == 15: BM_STONE: dressed ashlar masonry / castle flagstone
        fx, fy, tj, jx, jy = _staggered_courses(7, 5, rng, 0.07, 0.12)
        mortar = jx * jy
        stone = _lerp_rgb((0.49, 0.47, 0.42), (0.63, 0.60, 0.54), tj * 0.55 + fbm * 0.45)
        stone *= (0.91 + 0.16 * fine)[..., None]
        grout = np.asarray((0.36, 0.34, 0.30), dtype=np.float32)[None, None, :]
        rgb = grout * (1.0 - mortar[..., None]) + stone * mortar[..., None]
        height = mortar * 0.50 + fbm * 0.30 + fine * 0.20
        ao = 0.74 + 0.26 * mortar
        rough = 0.80 + 0.10 * fbm
        n_strength = 3.0

    height = np.broadcast_to(height, (TILE, TILE)).astype(np.float32)
    rough = np.broadcast_to(rough, (TILE, TILE)).astype(np.float32)
    ao = np.broadcast_to(ao, (TILE, TILE)).astype(np.float32)
    nx, ny = _height_to_normal_xy(height, n_strength)
    aux = np.stack([nx, ny, np.clip(rough, 0.04, 1.0), np.clip(ao, 0.25, 1.0)], axis=-1)
    return np.clip(rgb, 0.0, 1.0), aux


def _write_import_stub(png_path: Path, res_path: str) -> None:
    imp_path = Path(str(png_path) + ".import")
    if imp_path.exists():
        return
    imp_path.write_text(
        '[remap]\n\n'
        'importer="2d_array_texture"\n'
        'type="CompressedTexture2DArray"\n\n'
        '[deps]\n\n'
        f'source_file="{res_path}"\n\n'
        '[params]\n\n'
        'compress/mode=2\n'
        'compress/high_quality=false\n'
        'compress/lossy_quality=0.88\n'
        'compress/uastc_level=0\n'
        'compress/rdo_quality_loss=0.0\n'
        'compress/hdr_compression=1\n'
        'compress/channel_pack=0\n'
        'mipmaps/generate=true\n'
        'mipmaps/limit=-1\n'
        f'slices/horizontal={GRID}\n'
        f'slices/vertical={GRID}\n',
        encoding="utf-8",
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR)
    args = parser.parse_args()
    args.out_dir.mkdir(parents=True, exist_ok=True)

    albedo_sheet = np.zeros((ATLAS, ATLAS, 3), dtype=np.uint8)
    aux_sheet = np.zeros((ATLAS, ATLAS, 4), dtype=np.uint8)

    for layer in range(GRID * GRID):
        rgb, aux = _synth_layer(layer)
        r = layer // GRID
        c = layer % GRID
        y0, y1 = r * TILE, (r + 1) * TILE
        x0, x1 = c * TILE, (c + 1) * TILE
        albedo_sheet[y0:y1, x0:x1] = np.round(rgb * 255.0).astype(np.uint8)
        aux_sheet[y0:y1, x0:x1] = np.round(aux * 255.0).astype(np.uint8)

    albedo_path = args.out_dir / "building_mat_albedo.png"
    aux_path = args.out_dir / "building_mat_aux.png"
    Image.fromarray(albedo_sheet, mode="RGB").save(albedo_path, optimize=True)
    Image.fromarray(aux_sheet, mode="RGBA").save(aux_path, optimize=True)

    _write_import_stub(albedo_path, "res://assets/textures/building_materials/building_mat_albedo.png")
    _write_import_stub(aux_path, "res://assets/textures/building_materials/building_mat_aux.png")

    print(f"generated {albedo_path} ({albedo_path.stat().st_size} bytes)")
    print(f"generated {aux_path} ({aux_path.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
