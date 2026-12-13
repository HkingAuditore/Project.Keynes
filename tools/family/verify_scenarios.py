"""Run the family playtest scenarios in isolated save directories using CI checks."""
import argparse
from pathlib import Path
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ci"))
from run_regression_checks import FAMILY_SCENARIOS, run_check


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    logs = Path(tempfile.mkdtemp(prefix="scenarios-", dir=args.output.resolve()))
    print(f"Report: {logs}", flush=True)
    failed = []
    for name in FAMILY_SCENARIOS:
        saves = logs / (name + "-saves")
        saves.mkdir()
        if not run_check(args.godot, name, ["--audio-driver", "Dummy", "--script",
                                           f"res://tests/family/{name}.gd"], logs,
                         {"PK_AUDIO_FORCE_NATIVE": "1", "PK_SAVE_DIR": str(saves)}):
            failed.append(name)
    print("FAILED: " + ", ".join(failed) if failed else f"PASS: {len(FAMILY_SCENARIOS)} scenarios")
    return int(bool(failed))


if __name__ == "__main__":
    sys.exit(main())
