"""Generate v4 Civilization-grade era orchestral suites + matching key-modulated era transitions.

Uses ElevenLabs `music_v1` in pure `prompt` + `force_instrumental=True` mode (matching the
high-fidelity TimiAI web studio output without over-constraining local negative styles):
  - Circle-of-fifths key chain across all four eras so every era transition resolves seamlessly
    into the next era's tonic:
      Stone (D Dorian) --[D->G]--> Agrarian (G Major / Mixolydian)
                       --[G->C]--> Kingdom  (C Major / Lydian)
                       --[C->F]--> Empire   (F Major / D Minor)
  - Full 180s cohesive orchestral master per era normalized to -14.5 LUFS (-1.0 dBTP) for rich,
    transparent concert-hall presence, sliced on exact bar boundaries for FMOD adaptive states
    plus in-piece 2-bar bridge excerpts.
  - Matching 10s orchestral era-advance fanfare transitions generated in the same acoustic space.

Usage:
  python tools/audio/generate_era_music_v4.py --eras agrarian kingdom
  python tools/audio/generate_era_music_v4.py --eras all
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
    write_wav16_tpdf,
)

OUT_ROOT = ROOT / "Audio" / "ProjectKeynes" / "Assets" / "Music_v4"
CACHE_ROOT = ROOT / "tmp" / "music_v4_prompt_cache"

MUSIC_TARGET_LUFS = -14.5
TRANSITION_TARGET_LUFS = -14.0

ERA_SPECS: dict[str, dict] = {
    "stone": {
        "folder": "StoneAge",
        "bank": "Music_stone",
        "bpm": 72,
        "key": "D Dorian",
        "bar_ms": 3333.3333,
        "sections_ms": [
            ("intro", 20000),
            ("explore", 40000),
            ("prosperity", 40000),
            ("tension", 30000),
            ("war", 30000),
            ("ceremony", 20000),
        ],
        "prompt": (
            "Grand historical strategy game ancient era soundtrack, 72 BPM, 4/4, key of D Dorian. "
            "Deeply atmospheric minimalist acoustic world chamber orchestra recorded in a spacious resonant hall. "
            "Expressive solo low wooden flute, warm sustained solo cello drone, delicate gut-string harp, "
            "and sparse organic hide frame drum heartbeat. Haunting open fifths, generous silence and breathing space, "
            "gradually unfolding from quiet dawn stillness to warm clan vitality, brooding primal suspense, "
            "ritual intensity, and serene resolution on D. Timeless, dignified, mature AAA cinema score quality. "
            "Purely instrumental, no vocals, no singing, no modern drums, no electronic beats, no synthesizers."
        ),
        "transition": None,
    },
    "agrarian": {
        "folder": "AgrarianAge",
        "bank": "Music_agrarian",
        "bpm": 80,
        "key": "G Major / G Mixolydian",
        "bar_ms": 3000.0,
        "sections_ms": [
            ("intro", 18000),
            ("explore", 42000),
            ("prosperity", 42000),
            ("tension", 30000),
            ("war", 30000),
            ("ceremony", 18000),
        ],
        "prompt": (
            "Grand historical strategy game orchestral soundtrack, classical agrarian era, 80 BPM, 4/4, "
            "key of G major and G Mixolydian (shifting naturally to relative E minor for dramatic tension). "
            "Sophisticated acoustic chamber orchestra recorded in a grand European concert hall with lush natural acoustics. "
            "Expressive solo oboe, subtle bamboo flute, concert harp, warm chamber strings with singing legato cello bassline, "
            "and restrained noble French horn. Refined contrapuntal voice leading, rich Gsus2 and Gadd9 voicings, "
            "generous breathing space, organic dynamic arc from hushed pastoral dawn to luminous golden harvest bloom, "
            "brooding E minor suspense, heroic conflict, and serene warm G major resolution. "
            "Thoughtful, mature, timeless AAA cinema score quality. "
            "Purely instrumental, no vocals, no singing, no pop drums, no electronic beats, no synthesizers."
        ),
        "transition": {
            "event_name": "era_stone_to_agrarian",
            "file": "transition_stone_to_agrarian.wav",
            "duration_ms": 10000,
            "prompt": (
                "Short cinematic historical era-advance orchestral fanfare transition, 80 BPM, "
                "modulating cleanly from D Dorian to radiant G major. Recorded in a grand European concert hall. "
                "Warm acoustic strings, solo wooden flute handing off to expressive oboe, concert harp glissando, "
                "noble French horn swell, soft resonant bronze chime. Uplifting, dignified milestone cue "
                "ending on a sustained warm G major chord tail for seamless musical handoff. "
                "Purely instrumental, no vocals, no electronic drums."
            ),
        },
    },
    "kingdom": {
        "folder": "KingdomAge",
        "bank": "Music_kingdom",
        "bpm": 90,
        "key": "C Major / C Lydian",
        "bar_ms": 2666.6667,
        "sections_ms": [
            ("intro", 16000),
            ("explore", 40000),
            ("prosperity", 40000),
            ("tension", 32000),
            ("war", 32000),
            ("ceremony", 20000),
        ],
        "prompt": (
            "Grand historical strategy game symphonic soundtrack, medieval and renaissance royal court era, "
            "90 BPM, 4/4, key of C major and C Lydian (shifting naturally to relative A minor for tension). "
            "Majestic European symphony orchestra recorded in a spacious concert hall with lush natural acoustics. "
            "Soaring lyrical strings, baroque-inflected counterpoint, noble French horn chorale, solo cello, concert harp, "
            "expressive oboe and bassoon, refined orchestral timpani. Organic narrative arc from regal C major opening "
            "through stately crownlands counterpoint, radiant renaissance golden age, taut A minor court intrigue, "
            "symphonic battle climax, and triumphant royal coronation resolution in C major. "
            "Dignified, regal, emotionally resonant modern AAA orchestral score. "
            "Purely instrumental, no vocals, no choir lyrics, no modern drums, no synthesizers, no cheesy tavern jig."
        ),
        "transition": {
            "event_name": "era_agrarian_to_kingdom",
            "file": "transition_agrarian_to_kingdom.wav",
            "duration_ms": 10000,
            "prompt": (
                "Short majestic royal era-advance orchestral fanfare transition, 90 BPM, "
                "modulating triumphantly from G major to grand C major. Recorded in a grand European concert hall. "
                "Noble French horn chorale, sweeping full strings, baroque-inspired woodwind flourish, "
                "crisp orchestral timpani roll, resonant cathedral chime. Regal, inspiring historical coronation cue "
                "ending on a glowing sustained C major chord tail for seamless musical handoff. "
                "Purely instrumental, no vocals, no modern drums."
            ),
        },
    },
    "empire": {
        "folder": "EmpireAge",
        "bank": "Music_empire",
        "bpm": 96,
        "key": "F Major / D Minor",
        "bar_ms": 2500.0,
        "sections_ms": [
            ("intro", 15000),
            ("explore", 40000),
            ("prosperity", 40000),
            ("tension", 30000),
            ("war", 35000),
            ("ceremony", 20000),
        ],
        "prompt": (
            "Grand historical strategy game late-romantic symphonic soundtrack, imperial and industrial era, "
            "96 BPM, 4/4, key of F major with dramatic D minor contrast. Full modern film symphony orchestra "
            "recorded on a world-class scoring stage with widescreen concert hall acoustics. Lush sweeping violins and cellos, "
            "majestic French horn and trombone choirs, expressive woodwinds, symphonic timpani and concert bass drum. "
            "Sweeping emotional arc from noble F major horizon opening through grand panorama, metropolitan bloom, "
            "brooding D minor great-power rivalry, monumental symphonic war climax, and glorious F major finale. "
            "Visionary, monumental, deeply composed AAA historical game score. "
            "Purely instrumental, no vocals, no lyrics, no electronic beats, no synthesizers."
        ),
        "transition": {
            "event_name": "era_kingdom_to_empire",
            "file": "transition_kingdom_to_empire.wav",
            "duration_ms": 10000,
            "prompt": (
                "Short monumental imperial era-advance symphonic fanfare transition, 96 BPM, "
                "modulating heroically from C major to grand F major. Recorded in a grand European concert hall. "
                "Broad noble brass choir, sweeping late-romantic strings, thunderous orchestral timpani swell, "
                "radiant final F major chord tail decaying naturally for seamless musical handoff. "
                "Purely instrumental, no vocals, no electronic drums."
            ),
        },
    },
}


def _extract_segment(audio: np.ndarray, start_sec: float, dur_sec: float, fade_ms: float = 16.0) -> np.ndarray:
    s0 = max(0, min(len(audio), int(round(start_sec * SR))))
    n = max(SR // 2, int(round(dur_sec * SR)))
    s1 = min(len(audio), s0 + n)
    seg = audio[s0:s1].copy()
    fade = min(int(round(fade_ms * 0.001 * SR)), len(seg) // 8)
    if fade > 0:
        seg[:fade] *= np.linspace(0.0, 1.0, fade)[:, None]
        seg[-fade:] *= np.linspace(1.0, 0.0, fade)[:, None]
    return seg


def _build_in_piece_bridge(master: np.ndarray, target_start_sec: float, bar_sec: float) -> np.ndarray:
    bridge_dur = 2.0 * bar_sec
    s0 = max(0.0, target_start_sec - bridge_dur)
    if s0 + bridge_dur > len(master) / SR:
        s0 = max(0.0, len(master) / SR - bridge_dur)
    return _extract_segment(master, s0, bridge_dur, fade_ms=35.0)


def _generate_or_load_prompt_audio(
    client: AudioAPIClient | None,
    era_key: str,
    tag: str,
    prompt: str,
    duration_ms: int,
    no_api: bool,
) -> tuple[bytes, str]:
    digest = hashlib.sha256(
        json.dumps({"p": prompt, "ms": duration_ms}, sort_keys=True).encode("utf-8")
    ).hexdigest()[:12]
    cache_dir = CACHE_ROOT / era_key
    cache_dir.mkdir(parents=True, exist_ok=True)
    raw_cache = cache_dir / f"{tag}_{digest}.bin"
    fmt_cache = cache_dir / f"{tag}_{digest}.fmt"

    if raw_cache.exists() and fmt_cache.exists():
        print(f"[MUSIC-V4] Reusing cached {era_key}/{tag} ({digest})", flush=True)
        return raw_cache.read_bytes(), fmt_cache.read_text(encoding="utf-8").strip()

    if no_api or client is None:
        raise RuntimeError(f"Missing cache for {era_key}/{tag} in --no-api mode")

    print(f"[MUSIC-V4] Generating {era_key}/{tag} ({duration_ms / 1000.0:.1f}s) in pure prompt mode...", flush=True)
    raw, fmt = client.generate_music(
        prompt=prompt,
        music_length_ms=duration_ms,
        force_instrumental=True,
        timeout=600,
    )
    raw_cache.write_bytes(raw)
    fmt_cache.write_text(fmt, encoding="utf-8")
    return raw, fmt


def generate_era_suite(
    client: AudioAPIClient | None,
    era_key: str,
    spec: dict,
    no_api: bool,
    rng: np.random.Generator,
    custom_master: Path | None = None,
) -> None:
    planned_total_ms = sum(ms for _, ms in spec["sections_ms"])
    if custom_master is not None:
        print(f"[MUSIC-V4] Using custom master for {era_key}: {custom_master}", flush=True)
        raw = custom_master.read_bytes()
        fmt = custom_master.suffix.lstrip(".").lower() or "wav"
    else:
        raw, fmt = _generate_or_load_prompt_audio(
            client, era_key, "master_suite", spec["prompt"], planned_total_ms, no_api
        )

    master = decode_to_stereo_48k(raw, fmt)
    master, master_lufs, master_peak = normalize_audio(
        master, target_lufs=MUSIC_TARGET_LUFS, ceiling_dbtp=-1.0
    )
    total_sec = len(master) / SR
    print(
        f"[MUSIC-V4] {era_key} master ready: {total_sec:.2f}s | {master_lufs:.1f} LUFS | peak {master_peak:.1f} dBTP",
        flush=True,
    )

    out_dir = OUT_ROOT / spec["folder"]
    out_dir.mkdir(parents=True, exist_ok=True)
    write_wav16_tpdf(out_dir / "master_suite.wav", master, rng)

    planned_total_sec = planned_total_ms / 1000.0
    time_scale = total_sec / planned_total_sec if planned_total_sec > 0 else 1.0
    bar_sec = spec["bar_ms"] / 1000.0

    era_manifest: dict = {
        "era": era_key,
        "folder": spec["folder"],
        "bank": spec["bank"],
        "bpm": spec["bpm"],
        "key": spec["key"],
        "master_file": "master_suite.wav",
        "master_duration_seconds": round(total_sec, 3),
        "master_lufs": round(master_lufs, 2),
        "sections": {},
        "interludes": {},
    }

    cursor_sec = 0.0
    section_starts: dict[str, float] = {}
    for sec_key, sec_ms in spec["sections_ms"]:
        dur_sec = (sec_ms / 1000.0) * time_scale
        section_starts[sec_key] = cursor_sec
        seg = _extract_segment(master, cursor_sec, dur_sec, fade_ms=14.0)
        dest = out_dir / f"state_{sec_key}.wav"
        write_wav16_tpdf(dest, seg, rng)
        era_manifest["sections"][sec_key] = {
            "file": dest.name,
            "start_seconds": round(cursor_sec, 3),
            "duration_seconds": round(len(seg) / SR, 3),
            "lufs": round(master_lufs, 2),
            "peak_db": round(master_peak, 2),
        }
        cursor_sec += dur_sec

    bridge_targets = {
        "to_explore": section_starts.get("explore", bar_sec * 4),
        "to_prosperity": section_starts.get("prosperity", bar_sec * 16),
        "to_tension": section_starts.get("tension", bar_sec * 28),
        "to_war": section_starts.get("war", bar_sec * 38),
    }
    for it_name, target_start in bridge_targets.items():
        bridge = _build_in_piece_bridge(master, target_start, bar_sec)
        dest = out_dir / f"interlude_{it_name}.wav"
        write_wav16_tpdf(dest, bridge, rng)
        era_manifest["interludes"][it_name] = {
            "file": dest.name,
            "duration_seconds": round(len(bridge) / SR, 3),
            "lufs": round(master_lufs, 2),
            "peak_db": round(master_peak, 2),
        }

    # Matching key-modulated era transition fanfare
    tr_spec = spec.get("transition")
    if tr_spec:
        tr_raw, tr_fmt = _generate_or_load_prompt_audio(
            client, era_key, tr_spec["event_name"], tr_spec["prompt"], tr_spec["duration_ms"], no_api
        )
        tr_audio = decode_to_stereo_48k(tr_raw, tr_fmt)
        # Gentle tail fade over the last 1.2s so the sustained tonic chord hands off cleanly.
        tail_fade = min(int(1.2 * SR), len(tr_audio) // 4)
        if tail_fade > 0:
            tr_audio[-tail_fade:] *= np.linspace(1.0, 0.0, tail_fade)[:, None]
        lead_fade = min(int(0.03 * SR), len(tr_audio) // 16)
        if lead_fade > 0:
            tr_audio[:lead_fade] *= np.linspace(0.0, 1.0, lead_fade)[:, None]
        tr_audio, tr_lufs, tr_peak = normalize_audio(
            tr_audio, target_lufs=TRANSITION_TARGET_LUFS, ceiling_dbtp=-1.0
        )
        tr_dest = out_dir / tr_spec["file"]
        write_wav16_tpdf(tr_dest, tr_audio, rng)
        era_manifest["transition"] = {
            "event_name": tr_spec["event_name"],
            "file": tr_dest.name,
            "duration_seconds": round(len(tr_audio) / SR, 3),
            "handoff_seconds": round(max(4.0, len(tr_audio) / SR - 2.2), 3),
            "lufs": round(tr_lufs, 2),
            "peak_db": round(tr_peak, 2),
        }
        print(
            f"[MUSIC-V4] {era_key} transition ready: {tr_spec['event_name']} "
            f"({len(tr_audio) / SR:.2f}s, {tr_lufs:.1f} LUFS)",
            flush=True,
        )

    (out_dir / "manifest.json").write_text(
        json.dumps(era_manifest, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    print(f"ERA_MUSIC_V4_OK={era_key} dir={out_dir}", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--eras",
        nargs="+",
        default=["agrarian", "kingdom"],
        help="Eras to generate: stone agrarian kingdom empire, or 'all'",
    )
    parser.add_argument(
        "--provider",
        default="auto",
        choices=["auto", "timiai_elevenlabs", "elevenlabs"],
    )
    parser.add_argument(
        "--custom-master",
        action="append",
        default=[],
        help="Optional override: era=/path/to/master.wav (e.g. agrarian=D:/music/agr.wav)",
    )
    parser.add_argument("--no-api", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    custom_map: dict[str, Path] = {}
    for item in args.custom_master:
        if "=" in item:
            k, v = item.split("=", 1)
            custom_map[k.strip().lower()] = Path(v.strip())

    eras = list(ERA_SPECS.keys()) if "all" in args.eras else [e.lower() for e in args.eras]
    if args.dry_run:
        for era in eras:
            spec = ERA_SPECS[era]
            tr = spec["transition"]["event_name"] if spec.get("transition") else "none"
            print(f"[DRY-RUN] {era}: {spec['bpm']} BPM {spec['key']} | 180s pure-prompt suite | transition={tr}")
        return

    client = None if args.no_api else AudioAPIClient(provider=args.provider)
    rng = np.random.default_rng(20261225)

    for era in eras:
        generate_era_suite(client, era, ERA_SPECS[era], args.no_api, rng, custom_master=custom_map.get(era))


if __name__ == "__main__":
    main()
