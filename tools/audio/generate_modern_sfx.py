"""Generate modern era-layered multi-variant SFX via TimiAI ElevenLabs / ElevenLabs SFX v2.

Outputs 48 kHz / stereo / PCM16 WAV files under Audio/ProjectKeynes/Assets/SFX_v4/
and writes manifest.json consumed by tools/audio/build_modern_mixer_and_sfx_fmod.js.

Usage:
  python tools/audio/generate_modern_sfx.py --eras agrarian kingdom
  python tools/audio/generate_modern_sfx.py --eras all --variants 3
  python tools/audio/generate_modern_sfx.py --dry-run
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
    decode_to_stereo_48k,
    normalize_audio,
    trim_silence,
    write_wav16_tpdf,
)

OUT_DIR = ROOT / "Audio" / "ProjectKeynes" / "Assets" / "SFX_v4"
CACHE_DIR = ROOT / "tmp" / "sfx_v4_cache"

ERA_NAME_TO_INDEX = {
    "stone": 0,
    "agrarian": 1,
    "kingdom": 2,
    "empire": 3,
}

BASE_STYLE = (
    "Clean dry studio foley recording, crisp natural acoustic transients, "
    "isolated object sound only. "
)

VARIANT_NUANCES = [
    "Close microphone, crisp attack.",
    "Warm natural wooden body resonance.",
    "Focused dry transient with brief room decay.",
]

# Era-layered core gameplay cues (strictly physical objects & acoustic instruments — never mention speech/crowd).
ERA_LAYERED_CUES: dict[str, dict] = {
    "building_complete": {
        "duration": 1.2,
        "lufs": -21.0,
        "pitch_spread": 0.8,
        "eras": {
            "stone": "Heavy oak log settling onto stones with two firm wooden mallet taps and one dry leather drum thud.",
            "agrarian": "Two crisp solid wooden hammer strikes nailing a heavy timber beam firmly into place on a wooden frame, warm wood construction thud.",
            "kingdom": "Heavy chiseled limestone block setting firmly onto masonry, single crisp iron hammer tap on bronze, short subtle bronze bell ring.",
            "empire": "Heavy carved marble block locking solidly with a deep stone thud, crisp brass latch click, subtle resonant chime.",
        },
    },
    "trade": {
        "duration": 1.1,
        "lufs": -21.5,
        "pitch_spread": 1.0,
        "eras": {
            "stone": "Woven basket of dry shells and smooth pebbles set firmly onto a wooden plank, gentle rattle of bone beads.",
            "agrarian": "Heavy burlap grain sack thumping softly onto a wooden merchant cart followed by three small bronze coins clinking cleanly together.",
            "kingdom": "Small handful of silver and bronze coins clinking cleanly into a brass balance scale pan, crisp metallic coin clink.",
            "empire": "Crisp cascade of heavy gold coins settling into a wooden treasury tray followed by a clean brass clasp snap.",
        },
    },
    "territory_expand": {
        "duration": 1.4,
        "lufs": -20.5,
        "pitch_spread": 0.7,
        "eras": {
            "stone": "Wooden stake driven firmly into earth with two deep low leather frame-drum beats.",
            "agrarian": "Wooden post driven firmly into soil followed by one crisp bamboo wind-chime note and one warm clay drum beat.",
            "kingdom": "Heavy linen banner snapping once in the wind followed by a short warm French horn fifth interval.",
            "empire": "Metallic flagpole base planted firmly onto marble followed by billowing cloth snap and brief noble brass chord.",
        },
    },
    "population_grow": {
        "duration": 1.1,
        "lufs": -22.0,
        "pitch_spread": 0.7,
        "eras": {
            "stone": "Warm crackling hearth embers with two gentle ascending wooden flute notes.",
            "agrarian": "Warm wooden temple block chime paired with two gentle ascending plucked guzheng harp notes.",
            "kingdom": "Clear small bronze bell chime paired with a delicate three-note ascending concert harp arpeggio.",
            "empire": "Luminous resonant orchestral celesta and harp ascending two-note chime with warm string harmonic decay.",
        },
    },
}

# Era-agnostic modern gameplay cues (military, diplomacy, notable families).
GLOBAL_CUES: dict[str, dict] = {
    "war_declared": {
        "duration": 2.4,
        "lufs": -18.5,
        "pitch_spread": 0.4,
        "prompt": "Deep resonant war horn blast over rolling war drums and sharp steel sword unsheathing, epic dramatic stinger.",
    },
    "battle_clash": {
        "duration": 1.2,
        "lufs": -20.0,
        "pitch_spread": 1.1,
        "prompt": "Crisp metallic clash of two steel swords and heavy wooden shield impact, single deep war-drum thud.",
    },
    "battle_victory": {
        "duration": 2.0,
        "lufs": -19.0,
        "pitch_spread": 0.4,
        "prompt": "Short triumphant orchestral brass fifth fanfare with a crisp snare drum flourish and soft bronze cymbal shimmer.",
    },
    "battle_defeat": {
        "duration": 1.9,
        "lufs": -20.0,
        "pitch_spread": 0.4,
        "prompt": "Low muted brass horn falling minor interval, single deep muffled drum beat, heavy wooden shield dropping onto dirt.",
    },
    "peace_treaty": {
        "duration": 1.6,
        "lufs": -20.0,
        "pitch_spread": 0.5,
        "prompt": "Thick parchment scroll unrolling smoothly across a wooden desk, followed by a single firm wooden stamp thump and one serene warm concert harp chord.",
    },
    "diplomacy_envoy": {
        "duration": 1.2,
        "lufs": -21.0,
        "pitch_spread": 0.8,
        "prompt": "Polite heavy wooden staff knocking twice on a stone floor followed by unrolling a thick paper scroll.",
    },
    "family_turn": {
        "duration": 0.6,
        "lufs": -23.5,
        "pitch_spread": 1.0,
        "prompt": "Single thick cotton-parchment book page turning briskly on a wooden desk, crisp paper rustle.",
    },
    "family_seal": {
        "duration": 0.9,
        "lufs": -20.5,
        "pitch_spread": 0.5,
        "prompt": "Single heavy carved wooden stamp pressing firmly straight down onto thick paper on a solid wood desk, authoritative dull wooden thump with soft wax press and paper lift.",
    },
    "family_link": {
        "duration": 1.0,
        "lufs": -21.5,
        "pitch_spread": 0.7,
        "prompt": "Quill pen scratching one brisk neat ink stroke across thick parchment paper followed by one delicate plucked acoustic harp note.",
    },
}


def generate_one(
    client: AudioAPIClient | None,
    cue_name: str,
    tag: str,
    prompt: str,
    duration: float,
    lufs: float,
    dest: Path,
    no_api: bool,
    rng: np.random.Generator,
) -> dict:
    full_prompt = BASE_STYLE + prompt
    digest = hashlib.sha256(
        json.dumps({"p": full_prompt, "d": duration}, sort_keys=True).encode("utf-8")
    ).hexdigest()[:12]
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    raw_cache = CACHE_DIR / f"{cue_name}_{tag}_{digest}.bin"
    fmt_cache = CACHE_DIR / f"{cue_name}_{tag}_{digest}.fmt"

    if raw_cache.exists() and fmt_cache.exists():
        raw = raw_cache.read_bytes()
        fmt = fmt_cache.read_text(encoding="utf-8").strip()
    else:
        if no_api or client is None:
            raise RuntimeError(f"Missing cache for {cue_name}/{tag} in --no-api mode")
        print(f"[SFX] Generating {cue_name} ({tag}, {duration:.2f}s)...", flush=True)
        raw, fmt = client.generate_sfx(full_prompt, duration_seconds=duration, prompt_influence=0.75)
        raw_cache.write_bytes(raw)
        fmt_cache.write_text(fmt, encoding="utf-8")

    audio = decode_to_stereo_48k(raw, fmt)
    audio = trim_silence(audio)
    audio, measured_lufs, peak_db = normalize_audio(audio, target_lufs=lufs, ceiling_dbtp=-1.0)
    write_wav16_tpdf(dest, audio, rng)
    return {
        "file": str(dest.relative_to(ROOT / "Audio" / "ProjectKeynes")).replace("\\", "/"),
        "duration_seconds": round(len(audio) / 48000.0, 3),
        "lufs": round(measured_lufs, 2),
        "peak_db": round(peak_db, 2),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--eras", nargs="+", default=["agrarian", "kingdom"],
                        help="Era subset: stone agrarian kingdom empire, or 'all'")
    parser.add_argument("--variants", type=int, default=3, help="Variants per cue (1..3)")
    parser.add_argument("--provider", default="auto", choices=["auto", "timiai_elevenlabs", "elevenlabs"])
    parser.add_argument("--no-api", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    eras = list(ERA_NAME_TO_INDEX.keys()) if "all" in args.eras else [e.lower() for e in args.eras]
    variants = max(1, min(args.variants, len(VARIANT_NUANCES)))

    if args.dry_run:
        total = len(ERA_LAYERED_CUES) * len(eras) * variants + len(GLOBAL_CUES) * variants
        print(f"[DRY-RUN] Eras={eras}, variants={variants}, total SFX files to generate={total}")
        return

    client = None if args.no_api else AudioAPIClient(provider=args.provider)
    rng = np.random.default_rng(20261223)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    manifest_path = OUT_DIR / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.exists() else {"cues": {}}
    cues_out = manifest.setdefault("cues", {})

    for cue_name, spec in ERA_LAYERED_CUES.items():
        cue_entry = cues_out.setdefault(cue_name, {"pitch_spread": spec["pitch_spread"], "files_by_era": {}})
        files_by_era = cue_entry["files_by_era"]
        for era_name in eras:
            era_idx = str(ERA_NAME_TO_INDEX[era_name])
            era_files = []
            for v in range(variants):
                tag = f"{era_name}_v{v}"
                dest = OUT_DIR / cue_name / f"{cue_name}_{tag}.wav"
                info = generate_one(
                    client, cue_name, tag,
                    spec["eras"][era_name] + " " + VARIANT_NUANCES[v],
                    spec["duration"], spec["lufs"], dest, args.no_api, rng,
                )
                era_files.append(info["file"])
            files_by_era[era_idx] = era_files

    for cue_name, spec in GLOBAL_CUES.items():
        cue_entry = cues_out.setdefault(cue_name, {"pitch_spread": spec["pitch_spread"], "files_by_era": {}})
        global_files = []
        for v in range(variants):
            tag = f"v{v}"
            dest = OUT_DIR / cue_name / f"{cue_name}_{tag}.wav"
            info = generate_one(
                client, cue_name, tag,
                spec["prompt"] + " " + VARIANT_NUANCES[v],
                spec["duration"], spec["lufs"], dest, args.no_api, rng,
            )
            global_files.append(info["file"])
        cue_entry["files_by_era"]["0"] = global_files

    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"MODERN_SFX_V4_OK=true manifest={manifest_path}")


if __name__ == "__main__":
    main()
