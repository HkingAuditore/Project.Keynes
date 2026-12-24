"""Generate spatial camera-driven world soundscape assets (6 looping BGS beds + 12 scatter detail SEs).

Biomes / human layers:
  - ocean:     tidal swell & coastal breeze BGS + wave crash / distant gulls SE
  - grassland: open meadow wind BGS + grass gust / pastoral meadow birds SE
  - mountain:  high-altitude alpine wind BGS + distant eagle cry / loose scree gust SE
  - jungle:    lush rainforest canopy & cicadas BGS + tropical bird call / foliage & brook SE
  - city:      warm restrained historical town bustle (pure physical carts/cloth/distant crafts, no speech) + distant blacksmith / cart wheels on cobblestones SE
  - road:      trade road breeze & distant travel ambience BGS + wooden wagon on gravel / distant caravan harness bells SE

All BGS beds use ElevenLabs `loop=True` (14s) and crossfade-safe edges at -29 LUFS so they sit
tastefully beneath the orchestral soundtrack. Detail SEs are normalized to -24 LUFS for subtle
stereo-panned FMOD ScattererSound playback when zoomed in.

Usage:
  python tools/audio/generate_world_soundscape_sfx.py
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

OUT_DIR = ROOT / "Audio" / "ProjectKeynes" / "Assets" / "Ambience_v4"
CACHE_DIR = ROOT / "tmp" / "ambience_v4_cache"

BGS_TARGET_LUFS = -29.0
DETAIL_TARGET_LUFS = -24.0

SOUNDSCAPE_SPECS: dict[str, dict] = {
    "ocean": {
        "param": "AmbOcean",
        "bgs": {
            "duration": 14.0,
            "prompt": (
                "Natural stereo field recording of calm open ocean waves gently rolling and lapping against a distant coastline, "
                "soft steady coastal sea breeze, spacious relaxing outdoor atmosphere, seamless continuous ambient texture."
            ),
        },
        "details": [
            (1.9, "Natural outdoor field recording of a single gentle ocean wave cresting and foaming softly onto smooth coastal pebbles, soft water retreat."),
            (1.6, "Natural outdoor coastal field recording of two distant seagulls calling softly over calm open ocean water with gentle sea air."),
        ],
    },
    "grassland": {
        "param": "AmbGrassland",
        "bgs": {
            "duration": 14.0,
            "prompt": (
                "Natural stereo outdoor field recording of gentle warm wind rustling across a vast open green grassland meadow, "
                "soft whispering tall grass blades, peaceful spacious countryside air, seamless continuous ambient texture."
            ),
        },
        "details": [
            (1.8, "Natural outdoor field recording of a soft breeze sweeping through tall golden meadow grass and wheat stalks, gentle organic rustle."),
            (1.5, "Natural outdoor countryside field recording of two gentle songbirds chirping briefly in the distance across an open sunny meadow."),
        ],
    },
    "mountain": {
        "param": "AmbMountain",
        "bgs": {
            "duration": 14.0,
            "prompt": (
                "Natural stereo outdoor field recording of crisp cold wind blowing across high rocky alpine mountain peaks and stone ridges, "
                "spacious airy valley resonance, atmospheric high-altitude mountain wind, seamless continuous ambient texture."
            ),
        },
        "details": [
            (1.7, "Natural outdoor alpine field recording of a solitary distant mountain hawk calling across a wide rocky valley with subtle natural echo."),
            (1.6, "Natural outdoor field recording of a brisk gust of cold mountain wind brushing past rocky cliffs with tiny loose pebbles rolling softly."),
        ],
    },
    "jungle": {
        "param": "AmbJungle",
        "bgs": {
            "duration": 14.0,
            "prompt": (
                "Natural stereo outdoor field recording of a lush tropical rainforest canopy, gentle steady cicada and cricket chorus, "
                "soft rustling broad jungle leaves in humid air, rich living wilderness atmosphere, seamless continuous ambient texture."
            ),
        },
        "details": [
            (1.6, "Natural outdoor rainforest field recording of an exotic tropical forest bird singing a brief melodic call from high in the canopy."),
            (1.8, "Natural outdoor forest field recording of rustling wet jungle leaves and a soft trickling woodland stream over mossy stones."),
        ],
    },
    "city": {
        "param": "AmbCity",
        "bgs": {
            "duration": 14.0,
            "prompt": (
                "Distant ambient outdoor field recording of a peaceful historical stone market town from a high rooftop perspective, "
                "soft muffled wooden cart wheels on cobblestones, flapping canvas market awnings in light breeze, very faint distant craft activity, "
                "warm cohesive background texture, seamless continuous loop."
            ),
        },
        "details": [
            (1.4, "Distant outdoor foley recording of two rhythmic metallic blacksmith hammer strikes ringing softly on an iron anvil from across a stone courtyard."),
            (1.8, "Distant outdoor foley recording of wooden wagon wheels rolling slowly over dry stone paving slabs with gentle creaking wood."),
        ],
    },
    "road": {
        "param": "AmbRoad",
        "bgs": {
            "duration": 14.0,
            "prompt": (
                "Natural outdoor field recording of an open ancient trade road across countryside dirt and gravel, "
                "gentle steady roadside wind, very faint distant steady hooves and wooden cart rattle traveling along the path, "
                "seamless continuous ambient texture."
            ),
        },
        "details": [
            (1.8, "Clean outdoor foley recording of a wooden supply cart rolling briskly across a packed dirt and gravel country road, soft wooden creak."),
            (1.5, "Clean outdoor foley recording of gentle leather horse harness creaking with two soft distant brass caravan bells jingling lightly."),
        ],
    },
    "frontline": {
        "param": "AmbFrontline",
        "bgs": {
            "duration": 14.0,
            "prompt": (
                "Distant atmospheric outdoor field recording of a historical military frontline camp and battlefield perimeter from afar, "
                "tense steady wind snapping heavy cloth war banners, faint distant muffled war drums and marching boots on earth, "
                "subtle low crackling campfires and distant metallic clatter of armor, restrained cohesive grand-strategy ambience, "
                "no shouting, no speech, no modern gunfire, seamless continuous loop."
            ),
        },
        "details": [
            (1.8, "Distant outdoor battlefield foley recording of brief steel blades and wooden shields clashing far away across an open plain with natural wind air, no voices."),
            (1.6, "Distant outdoor military camp foley recording of heavy war banners snapping briskly in the wind with faint metallic armor clink and a distant low bronze horn call."),
        ],
    },
    "rain": {
        "param": "AmbRain",
        "bgs": {
            "duration": 14.0,
            "prompt": (
                "Natural stereo outdoor field recording of steady gentle rainfall falling across open countryside grass, leaves, and earth, "
                "soft pattering rain curtain with peaceful damp air, cohesive calming weather ambience, no thunder, no voices, seamless continuous loop."
            ),
        },
        "details": [
            (1.8, "Natural outdoor field recording of fresh raindrops pattering softly onto broad forest leaves and wet grass in a light rain shower."),
            (1.6, "Natural outdoor field recording of a brief gentle gust of rainy breeze sweeping rain droplets across wet foliage and puddles."),
        ],
    },
    "storm": {
        "param": "AmbStorm",
        "bgs": {
            "duration": 14.0,
            "prompt": (
                "Natural stereo outdoor field recording of a heavy rainstorm and sweeping tempest wind across open land, "
                "driving torrential rain sheets and deep atmospheric storm wind rumble, dramatic cohesive weather ambience, no speech, seamless continuous loop."
            ),
        },
        "details": [
            (2.2, "Natural outdoor field recording of a deep distant rolling thunder rumble echoing across storm clouds over open plains, atmospheric and natural."),
            (1.8, "Natural outdoor field recording of a strong gust of stormy wind and heavy rain surging briskly across open countryside."),
        ],
    },
    "snow": {
        "param": "AmbSnow",
        "bgs": {
            "duration": 14.0,
            "prompt": (
                "Natural stereo outdoor field recording of a cold winter snowstorm and icy blizzard wind sweeping across a vast frozen tundra, "
                "soft howling arctic wind with crisp blowing snow crystals, desolate atmospheric winter ambience, no voices, seamless continuous loop."
            ),
        },
        "details": [
            (1.9, "Natural outdoor winter field recording of a sharp cold gust of blizzard wind whistling softly across snowy ridges with fine blowing snow."),
            (1.6, "Natural outdoor winter field recording of crisp dry sleet and fine snow pellets brushing softly over frozen crusted snow in cold air."),
        ],
    },
}


def _make_seamless_loop(audio: np.ndarray, xfade_sec: float = 1.2) -> np.ndarray:
    """Apply an equal-power wrap-around crossfade so the BGS loops with zero clicks."""
    n_xfade = min(int(xfade_sec * SR), len(audio) // 4)
    if n_xfade <= 0 or len(audio) <= 2 * n_xfade:
        return audio
    head = audio[:n_xfade]
    body = audio[n_xfade:-n_xfade]
    tail = audio[-n_xfade:]
    t = np.linspace(0.0, np.pi * 0.5, n_xfade)[:, None]
    seam = tail * np.cos(t) + head * np.sin(t)
    return np.vstack([body, seam])


def _gen_one(
    client: AudioAPIClient | None,
    tag: str,
    prompt: str,
    duration: float,
    loop: bool,
    target_lufs: float,
    dest: Path,
    no_api: bool,
    rng: np.random.Generator,
) -> dict:
    digest = hashlib.sha256(
        json.dumps({"p": prompt, "d": duration, "l": loop}, sort_keys=True).encode("utf-8")
    ).hexdigest()[:12]
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    raw_cache = CACHE_DIR / f"{tag}_{digest}.bin"
    fmt_cache = CACHE_DIR / f"{tag}_{digest}.fmt"

    if raw_cache.exists() and fmt_cache.exists():
        raw = raw_cache.read_bytes()
        fmt = fmt_cache.read_text(encoding="utf-8").strip()
    else:
        if no_api or client is None:
            raise RuntimeError(f"Missing cache for {tag} in --no-api mode")
        print(f"[AMB] Generating {tag} ({duration:.1f}s, loop={loop})...", flush=True)
        raw, fmt = client.generate_sfx(prompt, duration_seconds=duration, prompt_influence=0.72, loop=loop)
        raw_cache.write_bytes(raw)
        fmt_cache.write_text(fmt, encoding="utf-8")

    audio = decode_to_stereo_48k(raw, fmt)
    if loop:
        audio = _make_seamless_loop(audio, xfade_sec=1.2)
    else:
        audio = trim_silence(audio)
    audio, lufs, peak = normalize_audio(audio, target_lufs=target_lufs, ceiling_dbtp=-1.5)
    write_wav16_tpdf(dest, audio, rng)
    return {
        "file": str(dest.relative_to(ROOT / "Audio" / "ProjectKeynes")).replace("\\", "/"),
        "duration_seconds": round(len(audio) / SR, 3),
        "lufs": round(lufs, 2),
        "peak_db": round(peak, 2),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--biomes", nargs="+", default=["all"])
    parser.add_argument("--no-api", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    biomes = list(SOUNDSCAPE_SPECS.keys()) if "all" in args.biomes else [b.lower() for b in args.biomes]
    if args.dry_run:
        total = sum(1 + len(SOUNDSCAPE_SPECS[b]["details"]) for b in biomes)
        print(f"[DRY-RUN] Biomes={biomes}, total soundscape files={total}")
        return

    client = None if args.no_api else AudioAPIClient(provider="auto")
    rng = np.random.default_rng(20261227)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    manifest_path = OUT_DIR / "manifest.json"
    manifest: dict = {"schema": "world_soundscape_v4", "biomes": {}}
    if manifest_path.exists():
        try:
            existing = json.loads(manifest_path.read_text(encoding="utf-8"))
            if isinstance(existing, dict) and isinstance(existing.get("biomes"), dict):
                manifest = existing
        except Exception:
            pass
    for b in biomes:
        spec = SOUNDSCAPE_SPECS[b]
        b_dir = OUT_DIR / b
        b_dir.mkdir(parents=True, exist_ok=True)
        bgs_info = _gen_one(
            client, f"{b}_bgs", spec["bgs"]["prompt"], spec["bgs"]["duration"],
            True, BGS_TARGET_LUFS, b_dir / f"bgs_{b}.wav", args.no_api, rng,
        )
        details_info = []
        for idx, (dur, d_prompt) in enumerate(spec["details"]):
            d_info = _gen_one(
                client, f"{b}_detail_{idx}", d_prompt, dur,
                False, DETAIL_TARGET_LUFS, b_dir / f"se_{b}_{idx}.wav", args.no_api, rng,
            )
            details_info.append(d_info)
        manifest["biomes"][b] = {
            "param": spec["param"],
            "bgs": bgs_info,
            "details": details_info,
        }

    manifest_path = OUT_DIR / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"WORLD_SOUNDSCAPE_OK=true manifest={manifest_path}")


if __name__ == "__main__":
    main()
