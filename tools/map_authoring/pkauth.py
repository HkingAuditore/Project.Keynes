"""PKAUTH v1 fields, v2 inland drainage mask, v3 surveyed river guides."""

from __future__ import annotations

import json
import struct
from pathlib import Path
from typing import Any

from .errors import AuthoringError
from .hints import validate_river_guides

MAGIC = b"PKAU"
FORMAT_VERSION = 1
INLAND_VERSION = 2
SURVEY_VERSION = 3


def _validate_sinks(sinks, width, height, elevation, sea_level, seeds):
    n = width * height
    if len(sinks) != n:
        raise AuthoringError("invalid_inland_sink", "invalid sink mask size")
    for i, flag in enumerate(sinks):
        if type(flag) is not int or flag not in (0, 1):
            raise AuthoringError("invalid_inland_sink", "invalid sink flag")
        if flag and (i < width or i >= n - width or seeds[i] or not elevation[i] >= sea_level):
            raise AuthoringError("invalid_inland_sink", "sink must be on nonpolar land")


def write_pkauth(path: str | Path, compiled: dict) -> Path:
    out = Path(path)
    out.parent.mkdir(parents=True, exist_ok=True)
    width = int(compiled["width"])
    height = int(compiled["height"])
    n = width * height
    elevation = compiled["elevation"]
    moisture = compiled["moisture"]
    seeds = compiled.get("is_lake_seed") or [0] * n
    sinks = compiled.get("inland_sink_arr", [0] * n)
    if len(elevation) != n or len(moisture) != n or len(seeds) != n:
        raise AuthoringError("size_mismatch", "pkauth array length != width*height")
    _validate_sinks(sinks, width, height, elevation, float(compiled["sea_level"]), seeds)
    version = INLAND_VERSION if any(sinks) else FORMAT_VERSION
    guides = compiled.get("river_guides", [])
    if guides:
        validate_river_guides(guides, width, height, elevation, float(compiled["sea_level"]), sinks)
        version = SURVEY_VERSION
    header = {
        "magic": "PKAU",
        "format_version": version,
        "width": width,
        "height": height,
        "n_cells": n,
        "sea_level": float(compiled["sea_level"]),
        "seed": int(compiled["seed"]),
        "arrays": ["elevation", "moisture", "is_lake_seed"],
    }
    if version >= INLAND_VERSION:
        header["arrays"].append("inland_sink_arr")
    if version == SURVEY_VERSION:
        header["arrays"].append("river_guides")
    header_b = json.dumps(header, separators=(",", ":")).encode("utf-8")
    with out.open("wb") as fh:
        fh.write(MAGIC)
        fh.write(struct.pack("<I", version))
        fh.write(struct.pack("<I", len(header_b)))
        fh.write(header_b)
        fh.write(struct.pack("<%df" % n, *[float(v) for v in elevation]))
        fh.write(struct.pack("<%df" % n, *[float(v) for v in moisture]))
        fh.write(struct.pack("<%dB" % n, *[1 if int(v) else 0 for v in seeds]))
        if version >= INLAND_VERSION:
            fh.write(bytes(sinks))
        if version == SURVEY_VERSION:
            fh.write(struct.pack("<%di" % n, *guides))
    return out


def read_pkauth(path: str | Path) -> dict[str, Any]:
    data = Path(path).read_bytes()
    if len(data) < 12 or data[:4] != MAGIC:
        raise AuthoringError("pkauth_header_invalid", "PKAUTH magic missing")
    version, header_len = struct.unpack_from("<II", data, 4)
    if version not in (FORMAT_VERSION, INLAND_VERSION, SURVEY_VERSION) or header_len <= 0:
        raise AuthoringError("pkauth_header_invalid", "PKAUTH version/header invalid")
    start = 12
    end = start + header_len
    if end > len(data):
        raise AuthoringError("pkauth_truncated", "PKAUTH header truncated")
    header = json.loads(data[start:end].decode("utf-8"))
    if header.get("format_version", FORMAT_VERSION) != version:
        raise AuthoringError("pkauth_header_invalid", "version mismatch")
    width = int(header["width"])
    height = int(header["height"])
    n = width * height
    if int(header.get("n_cells", n)) != n:
        raise AuthoringError("size_mismatch", "PKAUTH n_cells != width*height")
    body = data[end:]
    need = n * {FORMAT_VERSION: 9, INLAND_VERSION: 10, SURVEY_VERSION: 14}[version]
    if len(body) < need:
        raise AuthoringError("pkauth_truncated", "PKAUTH payload truncated")
    elev = list(struct.unpack_from("<%df" % n, body, 0))
    moist = list(struct.unpack_from("<%df" % n, body, n * 4))
    seeds = list(struct.unpack_from("<%dB" % n, body, n * 8))
    sinks = list(body[n * 9:n * 10]) if version >= INLAND_VERSION else [0] * n
    _validate_sinks(sinks, width, height, elev, float(header["sea_level"]), seeds)
    guides = []
    if version == SURVEY_VERSION:
        guides = list(struct.unpack_from("<%di" % n, body, n * 10))
        validate_river_guides(guides, width, height, elev, float(header["sea_level"]), sinks)
    return {
        "width": width,
        "height": height,
        "n_cells": n,
        "sea_level": float(header["sea_level"]),
        "seed": int(header["seed"]),
        "elevation": elev,
        "moisture": moist,
        "is_lake_seed": seeds,
        "inland_sink_arr": sinks,
        "river_guides": guides,
        "header": header,
    }
