"""Verify packaged tutorial starts, or regenerate them through the formal campaign."""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

PROJECT = Path(__file__).resolve().parents[2] / "Project/project-keynes"
PRESETS = PROJECT / "data/world/dawn"


def journey(godot, logs, saves, script, *extra):
    saves.mkdir(exist_ok=True)
    log = logs / (script + ".log")
    command = [godot, "--headless", "--path", str(PROJECT), "--script",
               f"res://tests/game/{script}.gd"]
    if extra:
        command.extend(["--", *extra])
    print(f"Running {script} (log: {log})", flush=True)
    env = dict(os.environ, PK_SAVE_DIR=saves.as_posix(), PK_FAMILY_CAPTURE_DIR="")
    with log.open("wb") as stream:
        result = subprocess.run(command, env=env, stdout=stream, stderr=subprocess.STDOUT,
                                timeout=900, check=False)
    output = log.read_text(encoding="utf-8", errors="replace")
    if (result.returncode or "family player journey: 0 failures" not in output
            or "[PASS] graduation retained on reload" not in output
            or "[FAIL]" in output or "SCRIPT ERROR:" in output or "ERROR:" in output):
        raise RuntimeError(f"{script} did not complete cleanly. See {log}")
    return output


def publish(staged, destination):
    # Keep staging and rollback on the destination volume, including on Windows.
    # Only the generated preset tree is owned by this tool.
    lock = destination.with_name(".dawn-publish.lock")
    backup = destination.with_name(".dawn-previous")
    lock.mkdir()
    try:
        if backup.exists():
            raise RuntimeError(f"Inspect previous interrupted publication at {backup}")
        if destination.is_symlink():
            raise RuntimeError(f"Refusing to replace a linked preset folder: {destination}")
        for path in destination.rglob("*"):
            relative = path.relative_to(destination)
            chapter = len(relative.parts) == 1 and path.is_dir()
            preset = len(relative.parts) == 2 and path.name == "autosave.pksv" and path.is_file()
            if path.is_symlink() or not (chapter or preset):
                raise RuntimeError(f"Unexpected preset path: {path}")
        with tempfile.TemporaryDirectory(dir=destination.parent, prefix=".dawn-") as temp:
            new = Path(temp) / "new"
            shutil.copytree(staged, new)
            if destination.exists():
                destination.rename(backup)
            try:
                new.rename(destination)
            except BaseException:
                if backup.exists():
                    backup.rename(destination)
                raise
            if backup.exists():
                shutil.rmtree(backup)
    finally:
        lock.rmdir()


def run(args):
    logs = args.log_dir or Path(tempfile.mkdtemp(prefix="dawn-logs-"))
    logs.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="dawn-build-") as scratch:
        root = Path(scratch).resolve()
        practice = root / "practice"
        extra = []
        if args.rebuild or args.dry_run:
            campaign = root / "campaign"
            journey(args.godot, logs, campaign, "dawn_journey_test")
            # Practice loads these as personal checkpoints from a second, empty
            # save root. Missing chapters cannot fall back to packaged saves.
            staged = root / "presets"
            for source in (campaign / "dawn").glob("*/autosave.pksv"):
                if source.parent.name in {"campaign", "practice", "opening"}:
                    continue
                target = staged / source.parent.name / source.name
                target.parent.mkdir(parents=True)
                shutil.copyfile(source, target)
            shutil.copytree(staged, practice / "dawn")
            extra.append("--use-generated-checkpoints")
        else:
            staged = PRESETS
        output = journey(args.godot, logs, practice, "dawn_practice_test", *extra)
        match = re.search(r"^DAWN_VERIFIED=(.+)$", output, re.MULTILINE)
        if not match:
            raise RuntimeError("Missing verified chapter list")
        keys = json.loads(match.group(1))
        actual = {path.parent.name for path in staged.glob("*/autosave.pksv")}
        if not keys or len(keys) != len(actual) or set(keys) != actual:
            raise RuntimeError(f"Expected {keys}, found {sorted(actual)}")
        print("Verified chapter starts:", ", ".join(keys))
        if args.rebuild:
            publish(staged, PRESETS)
            print("Published", PRESETS)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    parser.add_argument("--log-dir", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--rebuild", action="store_true", help="Generate, verify and publish all chapter starts")
    mode.add_argument("--dry-run", action="store_true", help="Generate and verify in temporary directories")
    try:
        run(parser.parse_args())
    except (OSError, RuntimeError, ValueError, subprocess.TimeoutExpired) as exc:
        print(exc, file=sys.stderr)
        sys.exit(1)
