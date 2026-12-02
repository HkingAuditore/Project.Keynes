"""Bake periodic shape and detail textures for the weather fog clouds."""

import math
from pathlib import Path
import re
import struct
import zlib


SIZE = 512


def png_chunk(kind, payload):
    return (struct.pack(">I", len(payload)) + kind + payload
            + struct.pack(">I", zlib.crc32(kind + payload)))


def hash2(ix, iy):
    n = (ix * 374761393 + iy * 668265263) & 0xFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
    return ((n & 65535) / 65535.0, ((n >> 16) & 65535) / 65535.0)

def value_noise(u, v, period):
    x = u * period
    y = v * period
    x0 = math.floor(x)
    y0 = math.floor(y)
    fx = x - x0
    fy = y - y0
    sx = fx * fx * (3.0 - 2.0 * fx)
    sy = fy * fy * (3.0 - 2.0 * fy)
    def at(ix, iy):
        return hash2(ix % period, iy % period)[0]
    return ((at(x0, y0) * (1 - sx) + at(x0 + 1, y0) * sx) * (1 - sy)
            + (at(x0, y0 + 1) * (1 - sx) + at(x0 + 1, y0 + 1) * sx) * sy)

def fbm(u, v, base, octaves):
    total = norm = 0.0
    amp = 0.5
    period = base
    for _ in range(octaves):
        total += amp * value_noise(u, v, period)
        norm += amp
        amp *= 0.5
        period *= 2
    return total / norm

def sample_shape(u, v):
    broad = fbm(u, v, 3, 4)
    ridge = 1.0 - abs(fbm(u + 0.37, v + 0.19, 4, 3) * 2.0 - 1.0)
    thick = max(0.0, min(1.0, 0.55 + (broad - 0.5) * 0.72 + (ridge - 0.5) * 0.22))
    thick = max(0.52, thick)
    t = max(0.0, min(1.0, (thick - 0.50) / 0.42))
    edge = math.sin(math.pi * (1.0 - t)) ** 8 * (1.0 - t)
    broken = fbm(u + 0.13, v + 0.71, 9, 4)
    thin = max(0.0, min(1.0, (broken - 0.42) / 0.28))
    height = 0.18 + 0.74 * t
    return thick, thin, height, edge

def sample_detail(u, v):
    return max(0.0, min(1.0, fbm(u, v, 17, 4)))

def write_png(path, pixels):
    image = bytearray()
    for row in pixels:
        image.append(0)
        image.extend(row)
    header = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", header)
                     + png_chunk(b"IDAT", zlib.compress(image, 9))
                     + png_chunk(b"IEND", b""))


def describe(values):
    mean = sum(values) / len(values)
    variance = sum((value - mean) ** 2 for value in values) / len(values)
    return min(values), max(values), mean, math.sqrt(variance)


def verify(shape, detail):
    channels = list(zip(*(pixel for row in shape for pixel in row)))
    stats = [describe(channel) for channel in channels]
    r, g, b, a = channels
    low_fraction = sum(value <= 0.08 for value in g) / len(g)
    high_fraction = sum(value >= 0.75 for value in g) / len(g)
    r_mean = sum(r) / len(r)
    b_mean = sum(b) / len(b)
    covariance = sum((x - r_mean) * (y - b_mean) for x, y in zip(r, b))
    r_var = sum((x - r_mean) ** 2 for x in r)
    b_var = sum((y - b_mean) ** 2 for y in b)
    correlation = covariance / math.sqrt(r_var * b_var)
    threshold = sorted(r)[int(0.85 * len(r))]
    interior_mean = sum(mask for value, mask in zip(r, a) if value >= threshold) / sum(value >= threshold for value in r)
    detail_stats = describe(detail)

    seam_error = 0.0
    for i in range(17):
        v = i / 16.0
        seam_error = max(seam_error, max(abs(x - y) for x, y in zip(sample_shape(0.0, v), sample_shape(1.0, v))))
        seam_error = max(seam_error, abs(sample_detail(0.0, v) - sample_detail(1.0, v)))
        seam_error = max(seam_error, max(abs(x - y) for x, y in zip(sample_shape(v, 0.0), sample_shape(v, 1.0))))
        seam_error = max(seam_error, abs(sample_detail(v, 0.0) - sample_detail(v, 1.0)))

    if stats[0][0] < 0.50 or stats[0][3] < 0.04:
        raise ValueError("thick coverage bounds or variation failed")
    if low_fraction < 0.15 or high_fraction < 0.15 or not 0.25 <= stats[1][2] <= 0.55:
        raise ValueError("thin coverage distribution failed")
    if stats[2][1] - stats[2][0] < 0.25 or correlation < 0.85:
        raise ValueError("height correlation or range failed")
    if interior_mean > 0.25:
        raise ValueError("interior edge mask is too bright")
    if detail_stats[2] < 0.4 or detail_stats[2] > 0.6 or detail_stats[3] < 0.12:
        raise ValueError("detail distribution failed")
    if seam_error > 1.0 / 255.0:
        raise ValueError("periodic seam failed")
    return stats, low_fraction, high_fraction, correlation, interior_mean, detail_stats, seam_error


def import_texture(template, name, uid, ctex):
    text = template.read_text(encoding="utf-8")
    text = re.sub(r'^uid="[^"]+"$', f'uid="{uid}"', text, flags=re.MULTILINE)
    text = re.sub(r'^path="[^"]+"$', f'path="res://.godot/imported/{ctex}"', text, flags=re.MULTILINE)
    text = re.sub(r'^source_file="[^"]+"$', f'source_file="res://assets/textures/weather/{name}.png"', text, flags=re.MULTILINE)
    text = re.sub(r'^dest_files=\[[^\]]+\]$', f'dest_files=["res://.godot/imported/{ctex}"]', text, flags=re.MULTILINE)
    return text


def main():
    shape = []
    detail = []
    for y in range(SIZE):
        shape_row = bytearray()
        detail_row = bytearray()
        for x in range(SIZE):
            u = (x + 0.5) / SIZE
            v = (y + 0.5) / SIZE
            shape_row.extend(round(255 * value) for value in sample_shape(u, v))
            d = round(255 * sample_detail(u, v))
            detail_row.extend((d, d, d, 255))
        shape.append(shape_row)
        detail.append(detail_row)

    root = Path(__file__).resolve().parents[2] / "Project/project-keynes/assets/textures/weather"
    shape_path = root / "fog_cloud_shape.png"
    detail_path = root / "fog_cloud_detail.png"
    template = root / "valley_fog_noise.png.import"
    measured = verify(
        [[tuple(value / 255.0 for value in row[index:index + 4]) for index in range(0, len(row), 4)] for row in shape],
        [value / 255.0 for row in detail for value in row[0::4]],
    )
    root.mkdir(parents=True, exist_ok=True)
    write_png(shape_path, shape)
    write_png(detail_path, detail)
    (shape_path.with_suffix(".png.import")).write_text(import_texture(template, "fog_cloud_shape", "uid://d4f0g5h4p3sh4p3", "fog_cloud_shape.png-00000000000000000000000000000000.ctex"), encoding="utf-8")
    (detail_path.with_suffix(".png.import")).write_text(import_texture(template, "fog_cloud_detail", "uid://d4f0g5h4p3d3t41", "fog_cloud_detail.png-00000000000000000000000000000001.ctex"), encoding="utf-8")
    stats, low, high, corr, interior, detail_stats, seam = measured
    print("shape stats (min, max, mean, stddev):", stats)
    print("thin low/high fractions:", low, high)
    print("height correlation:", corr)
    print("interior edge-mask mean:", interior)
    print("detail stats (min, max, mean, stddev):", detail_stats)
    print("seam error:", seam)


if __name__ == "__main__":
    main()
