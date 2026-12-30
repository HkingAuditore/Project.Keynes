"""Verify declarative tutorial chapter starts, and optionally personal campaign checkpoints."""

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
EXPECTED_PRACTICE_CHAPTERS = [
    "work", "market", "budget", "frontier", "rule", "guard", "envoy"
]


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


def _assert_verified(output, label):
    match = re.search(r"^DAWN_VERIFIED=(.+)$", output, re.MULTILINE)
    if not match:
        raise RuntimeError(f"Missing verified chapter list ({label})")
    keys = json.loads(match.group(1))
    if keys != EXPECTED_PRACTICE_CHAPTERS:
        raise RuntimeError(f"Expected {EXPECTED_PRACTICE_CHAPTERS}, found {keys} ({label})")
    print(f"Verified {label} chapter starts:", ", ".join(keys))


def run(args):
    logs = args.log_dir or Path(tempfile.mkdtemp(prefix="dawn-logs-"))
    logs.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="dawn-verify-") as scratch:
        root = Path(scratch).resolve()
        practice = root / "practice"
        output = journey(args.godot, logs, practice, "dawn_practice_test")
        _assert_verified(output, "declarative")
        if args.with_campaign:
            campaign = root / "campaign"
            journey(args.godot, logs, campaign, "dawn_journey_test")
            checkpoints = root / "checkpoints"
            staged = checkpoints / "dawn"
            for source in (campaign / "dawn").glob("*/autosave.pksv"):
                if source.parent.name in {"campaign", "practice", "opening"}:
                    continue
                target = staged / source.parent.name / source.name
                target.parent.mkdir(parents=True)
                shutil.copyfile(source, target)
            cp_output = journey(args.godot, logs, checkpoints, "dawn_practice_test",
                                "--use-generated-checkpoints")
            _assert_verified(cp_output, "campaign-checkpoints")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    parser.add_argument("--log-dir", type=Path)
    parser.add_argument("--with-campaign", action="store_true",
                        help="Also run full campaign and verify personal checkpoint reload")
    try:
        run(parser.parse_args())
    except (OSError, RuntimeError, ValueError, subprocess.TimeoutExpired) as exc:
        print(exc, file=sys.stderr)
        sys.exit(1)
