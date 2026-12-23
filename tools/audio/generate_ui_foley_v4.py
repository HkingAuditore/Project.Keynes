"""Generate modern multi-variant tactile historical UI foley (8 UI cues x 3 variants = 24 files).

Material language: warm carved hardwood, handmade archival parchment, polished jade/wood tokens
(zero electronic beeps, zero harsh metallic clicks, zero speech).

Outputs 48 kHz / stereo / PCM16 WAVs under Audio/ProjectKeynes/Assets/UI_v4/
and writes manifest.json consumed by tools/audio/build_modern_mixer_and_sfx_fmod.js.
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np

from timiai_audio_client import (
    AudioAPIClient,
    ROOT,
    SR,
    decode_to_stereo_48k,
    normalize_audio,
    trim_silence,
    write_wav16_tpdf,
)

OUT_DIR = ROOT / "Audio" / "ProjectKeynes" / "Assets" / "UI_v4"
CACHE_DIR = ROOT / "tmp" / "ui_v4_cache"

BASE_STYLE = "Ultra-clean dry studio foley recording, close microphone, tactile natural acoustic object sound, very brief and crisp. "

VARIANT_HINTS = [
    "Slightly crisper attack.",
    "Slightly warmer wooden resonance.",
    "Clean balanced dry tone.",
]

UI_CUES: dict[str, dict] = {
    "Click": {
        "duration": 0.5,
        "max_trim_sec": 0.22,
        "lufs": -24.0,
        "pitch_spread": 0.5,
        "prompt": "Single gentle crisp tap of a small polished wooden chess piece set lightly onto a solid walnut board, subtle soft wooden click.",
    },
    "Page": {
        "duration": 0.55,
        "max_trim_sec": 0.42,
        "lufs": -24.5,
        "pitch_spread": 0.7,
        "prompt": "Single crisp handmade parchment book page turning swiftly and neatly on a wooden desk, clean soft paper fiber swoosh.",
    },
    "Open": {
        "duration": 0.65,
        "max_trim_sec": 0.52,
        "lufs": -23.5,
        "pitch_spread": 0.4,
        "prompt": "Unrolling a neat heavy parchment scroll smoothly on a wooden desk with a subtle light wooden lid lift, warm welcoming open sound.",
    },
    "Close": {
        "duration": 0.55,
        "max_trim_sec": 0.42,
        "lufs": -23.5,
        "pitch_spread": 0.4,
        "prompt": "Closing a small refined hardwood archival box lid softly and firmly, warm muted low wooden thump.",
    },
    "Confirm": {
        "duration": 0.6,
        "max_trim_sec": 0.48,
        "lufs": -22.5,
        "pitch_spread": 0.4,
        "prompt": "Single firm satisfying tap of a smooth carved jade token placed cleanly onto a polished wood tray with a subtle warm wooden resonance.",
    },
    "ToggleOn": {
        "duration": 0.5,
        "max_trim_sec": 0.24,
        "lufs": -24.0,
        "pitch_spread": 0.4,
        "prompt": "Single tiny crisp upward snap of a refined small wooden latch sliding neatly into place, bright gentle wooden click.",
    },
    "ToggleOff": {
        "duration": 0.5,
        "max_trim_sec": 0.24,
        "lufs": -24.5,
        "pitch_spread": 0.4,
        "prompt": "Single tiny soft downward tap of a refined small wooden latch releasing quietly, lower mellow wooden click.",
    },
    "Tick": {
        "duration": 0.5,
        "max_trim_sec": 0.16,
        "lufs": -26.0,
        "pitch_spread": 0.5,
        "prompt": "Single ultra-brief delicate click of one small wooden abacus bead sliding lightly against wood, feather-light crisp tick.",
    },
}


def _gen_one(
    client: AudioAPIClient | None,
    cue_name: str,
    idx: int,
    spec: dict,
    no_api: bool,
    rng: np.random.Generator,
) -> dict:
    full_prompt = BASE_STYLE + spec["prompt"] + " " + VARIANT_HINTS[idx]
    duration = float(spec["duration"])
    digest = hashlib.sha256(
        json.dumps({"p": full_prompt, "d": duration}, sort_keys=True).encode("utf-8")
    ).hexdigest()[:12]
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    raw_cache = CACHE_DIR / f"{cue_name}_v{idx}_{digest}.bin"
    fmt_cache = CACHE_DIR / f"{cue_name}_v{idx}_{digest}.fmt"

    if raw_cache.exists() and fmt_cache.exists():
        raw = raw_cache.read_bytes()
        fmt = fmt_cache.read_text(encoding="utf-8").strip()
    else:
        if no_api or client is None:
            raise RuntimeError(f"Missing cache for UI/{cue_name}_v{idx}")
        print(f"[UI-FOLEY] Generating {cue_name} v{idx}...", flush=True)
        raw, fmt = client.generate_sfx(full_prompt, duration_seconds=duration, prompt_influence=0.78)
        raw_cache.write_bytes(raw)
        fmt_cache.write_text(fmt, encoding="utf-8")

    audio = decode_to_stereo_48k(raw, fmt)
    audio = trim_silence(audio, threshold=0.004, pad_lead=96, pad_tail=2400)
    max_samples = int(float(spec["max_trim_sec"]) * SR)
    if len(audio) > max_samples:
        audio = audio[:max_samples].copy()
        fade = min(960, len(audio) // 4)
        if fade > 0:
            audio[-fade:] *= np.linspace(1.0, 0.0, fade)[:, None]
    audio, lufs, peak = normalize_audio(audio, target_lufs=float(spec["lufs"]), ceiling_dbtp=-1.5)
    dest = OUT_DIR / cue_name / f"{cue_name.lower()}_v{idx}.wav"
    write_wav16_tpdf(dest, audio, rng)
    return {
        "file": str(dest.relative_to(ROOT / "Audio" / "ProjectKeynes")).replace("\\", "/"),
        "duration_seconds": round(len(audio) / SR, 3),
        "lufs": round(lufs, 2),
        "peak_db": round(peak, 2),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--no-api", action="store_true")
    args = parser.parse_args()

    client = None if args.no_api else AudioAPIClient(provider="auto")
    rng = np.random.default_rng(20261228)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    manifest: dict = {"schema": "ui_foley_v4", "cues": {}}
    for cue_name, spec in UI_CUES.items():
        files = []
        for idx in range(3):
            info = _gen_one(client, cue_name, idx, spec, args.no_api, rng)
            files.append(info["file"])
        manifest["cues"][cue_name] = {
            "pitch_spread": spec["pitch_spread"],
            "files": files,
        }

    manifest_path = OUT_DIR / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"UI_FOLEY_V4_OK=true manifest={manifest_path}")


if __name__ == "__main__":
    main()
