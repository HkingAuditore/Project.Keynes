"""Write the shared terrain erosion gradient PNG using only the standard library."""

import math
from pathlib import Path
import struct
import zlib
import json


SIZE = 256
GRADIENT_RANGE = 4.0
OUTPUT = Path(__file__).resolve().parents[1] / "assets/textures/terrain_erosion_gradient.png"


def virtual_height(x, y):
    u = math.tau * x / SIZE
    v = math.tau * y / SIZE
    warp = 0.35 * math.sin(v + u) + 0.15 * math.sin(2 * v - u)
    noise = (0.72 * math.sin(4 * u + warp)
             + 0.18 * math.sin(7 * u + 2 * v + 0.7)
             + 0.10 * math.sin(3 * u - v + 1.2))
    epsilon = 0.06
    smoothed = (math.hypot(noise, epsilon) - epsilon) / (math.hypot(1, epsilon) - epsilon)
    return -(max(0.0, 1.0 - smoothed) ** 2.5)


def png_chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def main():
    heights = [[virtual_height(x, y) for x in range(SIZE)] for y in range(SIZE)]
    gradients = [
        ((heights[y][(x + 1) % SIZE] - heights[y][(x - 1) % SIZE]) * SIZE / 2,
         (heights[(y + 1) % SIZE][x] - heights[(y - 1) % SIZE][x]) * SIZE / 2)
        for y in range(SIZE) for x in range(SIZE)
    ]
    # Normalize for a 2:1 longitudinal stretch. The shader applies the target RMS in world space.
    rms = math.sqrt(sum(du * du + 0.25 * dv * dv for du, dv in gradients) / len(gradients))

    def encode(value):
        normalized = value / (rms * GRADIENT_RANGE)
        if abs(normalized) > 1.0:
            raise ValueError("Gradient exceeds the shader's signed byte range")
        return round(128 + 127 * normalized)

    rows = bytearray()
    for y in range(SIZE):
        rows.append(0)
        for du, dv in gradients[y * SIZE:(y + 1) * SIZE]:
            rows.extend((encode(du), encode(dv), 0))
    header = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)
    OUTPUT.write_bytes(b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", header)
                       + png_chunk(b"IDAT", zlib.compress(rows, 9)) + png_chunk(b"IEND", b""))
    OUTPUT.with_suffix(".json").write_text(
        json.dumps({"decode_scale": rms * GRADIENT_RANGE, "rms": rms}, indent=2) + "\n",
        encoding="utf-8")


if __name__ == "__main__":
    main()
