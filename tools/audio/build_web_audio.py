"""Build portable Vorbis assets from the lossless FMOD sources (no API calls).

Requires ffmpeg on PATH or `python -m pip install imageio-ffmpeg`.
The latest authored Music_v5 playlists and UI/SFX manifests are the source of truth.
"""
import argparse
import json
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "Audio/ProjectKeynes/Assets"
OUTPUT = ROOT / "Project/project-keynes/assets/audio/native"


MUSIC_BITRATE = "64k"
SFX_Q = 7


def encode(ffmpeg, inputs, target, *, music=False):
    target.parent.mkdir(parents=True, exist_ok=True)
    args = [ffmpeg, "-hide_banner", "-loglevel", "error", "-y"]
    for source in inputs:
        if not source.is_file():
            raise FileNotFoundError(source)
        args += ["-i", str(source)]
    if len(inputs) > 1:
        args += ["-filter_complex", f"concat=n={len(inputs)}:v=0:a=1"]
    args += ["-c:a", "libvorbis"]
    args += ["-ar", "32000", "-b:a", MUSIC_BITRATE] if music else ["-q:a", str(SFX_Q)]
    args.append(str(target))
    subprocess.run(args, check=True)
    print(f"{target}: {target.stat().st_size:,} bytes", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--music-only", action="store_true", help="rebuild era music and transitions only")
    parser.add_argument("--out", type=Path, default=OUTPUT)
    args = parser.parse_args()
    output = args.out.resolve()
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        import imageio_ffmpeg
        ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
    for path in sorted((SOURCE / "Music_v5").glob("*/manifest.json")):
        manifest = json.loads(path.read_text(encoding="utf-8"))
        era = manifest["era"]
        tracks = [path.parent / track["file"] for track in manifest["explore_tracks"]]
        encode(ffmpeg, tracks, output / "music" / f"{era}.ogg", music=True)
        for track in manifest["situation_tracks"]:
            encode(ffmpeg, [path.parent / track["file"]],
                   output / "music" / f"{era}_{track['id']}.ogg", music=True)
        transition = manifest["transition"]
        if transition:
            cue = transition["event_name"].removeprefix("era_")
            encode(ffmpeg, [path.parent / transition["file"]],
                   output / "music" / f"trans_{cue}.ogg", music=True)
    if args.music_only:
        return
    ui_manifest = json.loads((SOURCE / "UI_v4/manifest.json").read_text(encoding="utf-8"))
    for name, cue in ui_manifest["cues"].items():
        key = {"ToggleOn": "toggle_on", "ToggleOff": "toggle_off"}.get(name, name.lower())
        for index, file in enumerate(cue["files"]):
            suffix = "" if index == 0 else f"_{index}"
            encode(ffmpeg, [SOURCE.parent / file], output / "ui" / f"{key}{suffix}.ogg")
    sfx_manifest = json.loads((SOURCE / "SFX_v4/manifest.json").read_text(encoding="utf-8"))
    for key, cue in sfx_manifest["cues"].items():
        for era, files in cue["files_by_era"].items():
            for index, file in enumerate(files):
                encode(ffmpeg, [SOURCE.parent / file], output / "events" / f"{key}_{era}_{index}.ogg")
        first_era = min(cue["files_by_era"], key=int)
        first_file = cue["files_by_era"][first_era][0]
        encode(ffmpeg, [SOURCE.parent / first_file], output / "events" / f"{key}.ogg")
    # Legacy UI paths are kept for saved references and use the current SFX variants.
    for name in ("family_link", "family_seal"):
        shutil.copyfile(output / "events" / f"{name}_0_0.ogg", output / "ui" / f"{name}.ogg")
    for index in range(3):
        shutil.copyfile(output / "events" / f"family_turn_0_{index}.ogg",
                        output / "ui" / f"family_turn_{index}.ogg")
    ambience = json.loads((SOURCE / "Ambience_v4/manifest.json").read_text(encoding="utf-8"))
    for key, biome in ambience["biomes"].items():
        encode(ffmpeg, [SOURCE.parent / biome["bgs"]["file"]], output / "ambience" / f"{key}.ogg")
        for index, detail in enumerate(biome["details"]):
            encode(ffmpeg, [SOURCE.parent / detail["file"]], output / "ambience" / f"{key}_{index}.ogg")
    progression = {"tech_start", "tech_research", "tech_cancel", "ideology_draw", "ideology_use",
                   "ideology_reroll", "ideology_reveal", "ideology_choose", "ideology_unequip",
                   "ideology_promote"}
    for cue in sorted(progression):
        folder = "progression" if cue in progression else "events"
        encode(ffmpeg, [SOURCE / "UI" / folder / f"{cue}.wav"], output / "events" / f"{cue}.ogg")


if __name__ == "__main__":
    main()
