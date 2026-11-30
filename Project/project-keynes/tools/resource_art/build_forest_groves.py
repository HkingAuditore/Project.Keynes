"""Bake the forest grove Texture2DArray strips from the checked-in crown art.

Run with Python, Pillow, NumPy and SciPy:
    python tools/resource_art/build_forest_groves.py

Each RGBA strip is 512x1280. The five 512x256 layers are broadleaf, conifer,
palm, snag, and leafless broadleaf. In each layer, rows are layout variants
and columns are groves of 1, 3, 9, and 18 crowns. Each cell is 128x128 with
an eight-pixel coverage gutter. The aux strip stores normal XY, height, AO.
"""
from __future__ import annotations

import argparse
import math
import random
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ART = Path(__file__).resolve().parents[2] / "assets" / "textures" / "resource_art"
SEED = 0x6A09E667
CELL = 128
GUTTER = 8
COLS = 4
ROWS = 2
SOURCE_CELL = 256
# Layer and sprite indices follow build.py's CROWNS and DECORATION_FORMS.
FAMILIES = (
    ("broadleaf", 0, tuple(range(8))),
    ("conifer", 1, tuple(range(8))),
    ("palm", 2, tuple(range(8))),
    ("snag", 5, (7,)),
    ("leafless broadleaf", 6, (5,)),
)
# Crown count, typical crown diameter, and spread of the crown centers.
PACKING = ((1, 108, 0), (3, 67, 23), (9, 45, 37), (18, 33, 43))


def load_strip(name: str) -> np.ndarray:
    with Image.open(ART / name) as image:
        expected_size = (COLS * SOURCE_CELL, 7 * ROWS * SOURCE_CELL)
        if image.size != expected_size or image.mode != "RGBA":
            raise ValueError(f"{name} must be a {expected_size} RGBA crown strip")
        return np.asarray(image, dtype=np.float32) / 255.0


def crown_sources(
    albedo: np.ndarray, aux: np.ndarray, layer: int, sprites: tuple[int, ...]
) -> list[np.ndarray]:
    sources = []
    for sprite in sprites:
        row, col = divmod(sprite, COLS)
        y = (layer * ROWS + row) * SOURCE_CELL
        x = col * SOURCE_CELL
        ys, xs = slice(y, y + SOURCE_CELL), slice(x, x + SOURCE_CELL)
        alpha = albedo[ys, xs, 3:4]
        if not (alpha > 0.5).any():
            raise ValueError(f"Empty crown at source layer {layer}, cell {sprite}")
        # Filter in premultiplied space. The aux alpha channel carries AO, so
        # weight it and the other aux channels by the separate coverage mask.
        normal = aux[ys, xs, :2] * 2.0 - 1.0
        values = np.concatenate((alpha, albedo[ys, xs, :3], normal, aux[ys, xs, 2:]), axis=2)
        values[..., 1:] *= alpha
        sources.append(values)
    return sources


def transform_crown(source: np.ndarray, diameter: float, angle: float) -> np.ndarray:
    """Rotate and resize the sprite and rotate its vectors in the same frame."""
    mask = Image.fromarray(source[..., 0]).rotate(angle, Image.Resampling.BICUBIC, expand=True)
    y, x = np.nonzero(np.asarray(mask) > 4 / 255)
    bounds = (int(x.min()), int(y.min()), int(x.max()) + 1, int(y.max()) + 1)
    width, height = bounds[2] - bounds[0], bounds[3] - bounds[1]
    scale = diameter / max(width, height)
    size = (max(1, round(width * scale)), max(1, round(height * scale)))

    channels = [np.asarray(mask.crop(bounds).resize(size, Image.Resampling.LANCZOS))]
    for channel in source.transpose(2, 0, 1)[1:]:
        rotated = Image.fromarray(channel).rotate(angle, Image.Resampling.BICUBIC, expand=True)
        channels.append(np.asarray(rotated.crop(bounds).resize(size, Image.Resampling.LANCZOS)))
    crown = np.stack(channels, axis=2)
    alpha = crown[..., :1]
    np.clip(alpha, 0.0, 1.0, out=alpha)
    np.clip(crown[..., 1:4], 0.0, alpha, out=crown[..., 1:4])
    np.clip(crown[..., 6:], 0.0, alpha, out=crown[..., 6:])

    nx, ny = crown[..., 4].copy(), crown[..., 5].copy()
    radians = math.radians(angle)
    ca, sa = math.cos(radians), math.sin(radians)
    crown[..., 4] = ca * nx - sa * ny
    crown[..., 5] = sa * nx + ca * ny
    return crown


def crown_layout(column: int, row: int, rng: random.Random) -> list[tuple[float, float, float, float, float]]:
    count, diameter, spread = PACKING[column]
    phase = rng.uniform(0, math.tau)
    step = math.tau / 3 if count == 3 else math.pi * (3.0 - math.sqrt(5.0))
    # The two variants use different aspect ratios and ring orientations.
    stretch_x, stretch_y = ((1.09, 0.91), (0.88, 1.12))[row]
    placements = []
    for index in range(count):
        angle = phase + index * step + rng.uniform(-0.17, 0.17)
        # A triad leaves a small opening at the center. Denser groves cover
        # the center and spread the surrounding crowns on a jittered spiral.
        radius = spread if count == 3 else spread * math.sqrt(index / max(1, count - 1))
        x = CELL / 2 + math.cos(angle) * radius * stretch_x + rng.uniform(-2.5, 2.5)
        y = CELL / 2 + math.sin(angle) * radius * stretch_y + rng.uniform(-2.5, 2.5)
        size = diameter * (rng.uniform(0.83, 1.18) if count > 1 else rng.uniform(0.95, 1.03))
        rotation = rng.uniform(0, 360)
        tint = rng.uniform(0.87, 1.12) if count > 1 else 1.0
        placements.append((size, x, y, rotation, tint))
    # Larger crowns read as taller and occlude smaller ones at intersections.
    return sorted(placements)


def pad_edges(rgb: np.ndarray, aux: np.ndarray, alpha: np.ndarray) -> None:
    # Carry RGB through transparent pixels for straight-alpha mip generation.
    # Extend normals and AO through the low-coverage fringe, then fade to a
    # neutral, unoccluded background within each cell.
    solid = alpha >= 0.30
    distance, indices = ndimage.distance_transform_edt(~solid, return_indices=True)
    nearest = tuple(indices)
    rgb[~solid] = rgb[nearest][~solid]
    neutral = np.array((0.5, 0.5, 0.0, 1.0), dtype=np.float32)
    weight = np.clip((16.0 - distance) / 12.0, 0.0, 1.0)[..., None]
    aux[~solid] = (neutral + (aux[nearest] - neutral) * weight)[~solid]


def bake_cell(sources: list[np.ndarray], column: int, row: int, seed: int) -> tuple[np.ndarray, np.ndarray]:
    rng = random.Random(seed)
    composite = np.zeros((CELL, CELL, 8), dtype=np.float32)
    sum_occluders = np.zeros((CELL, CELL), dtype=np.float32)
    # Cycle across the available motifs before reusing one in the same grove.
    order = rng.sample(range(len(sources)), len(sources))
    for index, (diameter, x, y, angle, tint) in enumerate(crown_layout(column, row, rng)):
        sprite = transform_crown(sources[order[index % len(order)]], diameter, angle)
        height, width = sprite.shape[:2]
        left = min(max(round(x - width / 2), GUTTER), CELL - GUTTER - width)
        top = min(max(round(y - height / 2), GUTTER), CELL - GUTTER - height)
        region = np.s_[top:top + height, left:left + width]
        sprite[..., 1:4] *= tint

        footprint = np.zeros_like(sum_occluders)
        footprint[region] = sprite[..., 0] * 0.35 + sprite[..., 6] * 0.65
        near_crown = ndimage.gaussian_filter(footprint, 3.5)
        sum_occluders += near_crown
        # Keep the receiver's contribution so it can be subtracted from the
        # ambient term after alpha-over compositing all crowns.
        alpha = sprite[..., :1]
        composite[region] *= 1.0 - alpha
        composite[region] += sprite
        composite[region][..., 7]  # Source AO and receiver occlusion are tracked separately below.

    alpha = composite[..., 0]
    if alpha.max() < 0.30:
        raise ValueError(f"Insufficient crown coverage in grove row {row}, column {column}")
    values = composite[..., 1:] / np.maximum(alpha[..., None], 1e-6)
    rgb, normal, height, ao = values[..., :3], values[..., 3:5], values[..., 5], values[..., 6]
    normal /= np.maximum(np.linalg.norm(normal, axis=2, keepdims=True) / 0.97, 1.0)
    ao = 0.72 + 0.28 * ao
    aux = np.dstack((normal * 0.5 + 0.5, height, ao))
    pad_edges(rgb, aux, alpha)
    return np.dstack((rgb, alpha)), aux


def bake(output_dir: Path) -> None:
    source_albedo = load_strip("crown_atlas.png")
    source_aux = load_strip("crown_normal.png")
    shape = (len(FAMILIES) * ROWS * CELL, COLS * CELL, 4)
    albedo = np.empty(shape, dtype=np.uint8)
    aux = np.empty_like(albedo)
    for layer, (family, source_layer, sprites) in enumerate(FAMILIES):
        sources = crown_sources(source_albedo, source_aux, source_layer, sprites)
        for row in range(ROWS):
            for column in range(COLS):
                index = (layer * ROWS + row) * COLS + column
                color_cell, aux_cell = bake_cell(sources, column, row, SEED + index)
                x, y = column * CELL, (layer * ROWS + row) * CELL
                region = np.s_[y:y + CELL, x:x + CELL]
                alpha = color_cell[..., 3]
                if alpha[:GUTTER].any() or alpha[-GUTTER:].any() or alpha[:, :GUTTER].any() or alpha[:, -GUTTER:].any():
                    raise ValueError(f"Coverage overflow for {family}, row {row}, column {column}")
                albedo[region] = np.rint(np.clip(color_cell, 0, 1) * 255).astype(np.uint8)
                aux[region] = np.rint(np.clip(aux_cell, 0, 1) * 255).astype(np.uint8)
    output_dir.mkdir(parents=True, exist_ok=True)
    Image.fromarray(albedo).save(output_dir / "forest_grove_atlas.png", optimize=True)
    Image.fromarray(aux).save(output_dir / "forest_grove_normal.png", optimize=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=ART, help="Directory for the two baked PNGs")
    bake(parser.parse_args().output_dir)


if __name__ == "__main__":
    main()
