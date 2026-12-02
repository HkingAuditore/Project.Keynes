"""Bake tileable 2D Perlin-Worley base and 4-layer 3D Worley erosion textures for volumetric fog of war.

Outputs (512x512 RGBA8, linear data):
  - Project/project-keynes/assets/textures/weather/fog_cloud_base.png
      R: Perlin-Worley macro cumulus shape (tileable)
      G: Mid-high frequency Worley FBM cumulus detail (tileable)
      B: Tileable domain warp X (0.5 centered)
      A: Tileable domain warp Y (0.5 centered)
  - Project/project-keynes/assets/textures/weather/fog_cloud_erosion.png
      RGBA: 4 vertically correlated 3D tileable Worley FBM slices (L0 top -> L3 bottom)
"""

from pathlib import Path
import struct
import zlib
import numpy as np

SIZE = 512


def png_chunk(kind: bytes, payload: bytes) -> bytes:
    return (
        struct.pack(">I", len(payload))
        + kind
        + payload
        + struct.pack(">I", zlib.crc32(kind + payload) & 0xFFFFFFFF)
    )


def save_rgba_png(path: Path, rgba_u8: np.ndarray) -> None:
    h, w, c = rgba_u8.shape
    assert c == 4 and rgba_u8.dtype == np.uint8
    # Prepend filter byte 0 to each scanline
    raw = np.concatenate(
        [np.zeros((h, 1), dtype=np.uint8), rgba_u8.reshape(h, w * 4)], axis=1
    ).tobytes()
    header = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", header)
        + png_chunk(b"IDAT", zlib.compress(raw, 6))
        + png_chunk(b"IEND", b"")
    )


def quintic(t: np.ndarray) -> np.ndarray:
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


def perlin_2d_tiled(size: int, period: int, rng: np.random.Generator) -> np.ndarray:
    """Tileable 2D gradient noise in [0, 1]."""
    angles = rng.uniform(0.0, 2.0 * np.pi, size=(period, period)).astype(np.float32)
    gx = np.cos(angles)
    gy = np.sin(angles)

    coords = (np.arange(size, dtype=np.float32) + 0.5) * (period / float(size))
    xi = np.floor(coords).astype(np.int32) % period
    xi1 = (xi + 1) % period
    xf = coords - np.floor(coords)

    x0, y0 = np.meshgrid(xi, xi, indexing="xy")
    x1, y1 = np.meshgrid(xi1, xi1, indexing="xy")
    fx, fy = np.meshgrid(xf, xf, indexing="xy")

    u = quintic(fx)
    v = quintic(fy)

    n00 = gx[y0, x0] * fx + gy[y0, x0] * fy
    n10 = gx[y0, x1] * (fx - 1.0) + gy[y0, x1] * fy
    n01 = gx[y1, x0] * fx + gy[y1, x0] * (fy - 1.0)
    n11 = gx[y1, x1] * (fx - 1.0) + gy[y1, x1] * (fy - 1.0)

    nx0 = n00 + u * (n10 - n00)
    nx1 = n01 + u * (n11 - n01)
    n = nx0 + v * (nx1 - nx0)
    return np.clip(0.5 + 0.72 * n, 0.0, 1.0).astype(np.float32)


def worley_2d_tiled(size: int, period: int, rng: np.random.Generator) -> np.ndarray:
    """Inverted tileable 2D Worley noise in [0, 1] (1 at cell centers = puffy cumulus tops)."""
    px = rng.uniform(0.0, 1.0, size=(period, period)).astype(np.float32)
    py = rng.uniform(0.0, 1.0, size=(period, period)).astype(np.float32)

    coords = (np.arange(size, dtype=np.float32) + 0.5) * (period / float(size))
    ci = np.floor(coords).astype(np.int32) % period
    cf = coords - np.floor(coords)

    cx, cy = np.meshgrid(ci, ci, indexing="xy")
    fx, fy = np.meshgrid(cf, cf, indexing="xy")

    min_d2 = np.full((size, size), 10.0, dtype=np.float32)
    for dy in (-1, 0, 1):
        ny = (cy + dy) % period
        for dx in (-1, 0, 1):
            nx = (cx + dx) % period
            ddx = (dx + px[ny, nx]) - fx
            ddy = (dy + py[ny, nx]) - fy
            d2 = ddx * ddx + ddy * ddy
            np.minimum(min_d2, d2, out=min_d2)

    dist = np.sqrt(np.clip(min_d2, 0.0, 1.5))
    # Inverted Worley: puffy rounded domes at cell centers, crisp creases between cells
    return np.clip(1.0 - dist / 1.05, 0.0, 1.0).astype(np.float32)


def worley_3d_slices_tiled(
    size: int, period_xy: int, period_z: int, z_slices: list[float], rng: np.random.Generator
) -> np.ndarray:
    """Inverted tileable 3D Worley noise evaluated at given normalized z slices.

    Returns shape (len(z_slices), size, size) float32 in [0, 1].
    """
    px = rng.uniform(0.0, 1.0, size=(period_z, period_xy, period_xy)).astype(np.float32)
    py = rng.uniform(0.0, 1.0, size=(period_z, period_xy, period_xy)).astype(np.float32)
    pz = rng.uniform(0.0, 1.0, size=(period_z, period_xy, period_xy)).astype(np.float32)

    coords = (np.arange(size, dtype=np.float32) + 0.5) * (period_xy / float(size))
    ci = np.floor(coords).astype(np.int32) % period_xy
    cf = coords - np.floor(coords)

    cx, cy = np.meshgrid(ci, ci, indexing="xy")
    fx, fy = np.meshgrid(cf, cf, indexing="xy")

    out = np.empty((len(z_slices), size, size), dtype=np.float32)
    for idx, zn in enumerate(z_slices):
        zc = zn * period_z
        cz = int(np.floor(zc)) % period_z
        fz = np.float32(zc - np.floor(zc))
        min_d2 = np.full((size, size), 10.0, dtype=np.float32)
        for dz in (-1, 0, 1):
            nz = (cz + dz) % period_z
            ddz_base = dz - fz
            for dy in (-1, 0, 1):
                ny = (cy + dy) % period_xy
                for dx in (-1, 0, 1):
                    nx = (cx + dx) % period_xy
                    ddx = (dx + px[nz, ny, nx]) - fx
                    ddy = (dy + py[nz, ny, nx]) - fy
                    ddz = ddz_base + pz[nz, ny, nx]
                    d2 = ddx * ddx + ddy * ddy + ddz * ddz
                    np.minimum(min_d2, d2, out=min_d2)
        dist = np.sqrt(np.clip(min_d2, 0.0, 1.8))
        out[idx] = np.clip(1.0 - dist / 1.15, 0.0, 1.0)
    return out


def normalize_contrast(arr: np.ndarray, lo_pct: float = 1.0, hi_pct: float = 99.0) -> np.ndarray:
    lo = float(np.percentile(arr, lo_pct))
    hi = float(np.percentile(arr, hi_pct))
    return np.clip((arr - lo) / max(hi - lo, 1e-5), 0.0, 1.0).astype(np.float32)


def remap(v: np.ndarray, old_lo: np.ndarray | float, old_hi: float) -> np.ndarray:
    return np.clip((v - old_lo) / np.maximum(old_hi - old_lo, 1e-4), 0.0, 1.0)


def main() -> None:
    rng = np.random.default_rng(20261203)
    out_dir = (
        Path(__file__).resolve().parents[2]
        / "Project/project-keynes/assets/textures/weather"
    )

    print("Generating fog_cloud_base.png (512x512)...")
    # R: Perlin-Worley macro cumulus shape (Nubis-style puffy tops + crisp valleys)
    p_low = (
        0.55 * perlin_2d_tiled(SIZE, 4, rng)
        + 0.30 * perlin_2d_tiled(SIZE, 8, rng)
        + 0.15 * perlin_2d_tiled(SIZE, 16, rng)
    )
    w_macro = (
        0.58 * worley_2d_tiled(SIZE, 4, rng)
        + 0.28 * worley_2d_tiled(SIZE, 8, rng)
        + 0.14 * worley_2d_tiled(SIZE, 16, rng)
    )
    # Remap Perlin by Worley (classic Perlin-Worley formula)
    pw_shape = remap(p_low, (1.0 - w_macro) * 0.68, 1.0)
    pw_shape = normalize_contrast(0.62 * pw_shape + 0.38 * w_macro, 1.5, 98.5)

    # G: Mid-high frequency Worley FBM for secondary billow puffs
    w_detail = (
        0.52 * worley_2d_tiled(SIZE, 8, rng)
        + 0.30 * worley_2d_tiled(SIZE, 16, rng)
        + 0.18 * worley_2d_tiled(SIZE, 32, rng)
    )
    w_detail = normalize_contrast(w_detail, 1.5, 98.5)

    # BA: Smooth tileable domain warp (centered at 0.5)
    warp_x = (
        0.68 * perlin_2d_tiled(SIZE, 3, rng)
        + 0.32 * perlin_2d_tiled(SIZE, 6, rng)
    )
    warp_y = (
        0.68 * perlin_2d_tiled(SIZE, 3, rng)
        + 0.32 * perlin_2d_tiled(SIZE, 6, rng)
    )
    warp_x = normalize_contrast(warp_x, 1.0, 99.0)
    warp_y = normalize_contrast(warp_y, 1.0, 99.0)

    base_rgba = np.stack([pw_shape, w_detail, warp_x, warp_y], axis=-1)
    base_u8 = np.round(np.clip(base_rgba, 0.0, 1.0) * 255.0).astype(np.uint8)
    save_rgba_png(out_dir / "fog_cloud_base.png", base_u8)

    print("Generating fog_cloud_erosion.png (512x512, 4 vertically correlated 3D slices)...")
    # 4 slices along Z: L0 (top) -> L3 (bottom), close enough in Z to stay vertically correlated
    z_slices = [0.08, 0.28, 0.50, 0.72]
    e0 = worley_3d_slices_tiled(SIZE, 8, 4, z_slices, rng)
    e1 = worley_3d_slices_tiled(SIZE, 16, 4, z_slices, rng)
    e2 = worley_3d_slices_tiled(SIZE, 32, 6, z_slices, rng)
    erosion_4 = 0.50 * e0 + 0.32 * e1 + 0.18 * e2
    # Invert so high values carve wispy cloud edges; keep consistent normalization across layers
    erosion_4 = 1.0 - normalize_contrast(erosion_4, 1.5, 98.5)

    erosion_rgba = np.transpose(erosion_4, (1, 2, 0))
    erosion_u8 = np.round(np.clip(erosion_rgba, 0.0, 1.0) * 255.0).astype(np.uint8)
    save_rgba_png(out_dir / "fog_cloud_erosion.png", erosion_u8)

    print("Done:", out_dir / "fog_cloud_base.png", out_dir / "fog_cloud_erosion.png")


if __name__ == "__main__":
    main()
