"""Check one threaded Web release run from console text or session_console.json."""
import argparse
import json
from pathlib import Path
import re


def failures(text: str) -> list[str]:
    issues = []
    for marker in ("runtime-worker-fault", "falling back to native_daily_inline",
                   "thread pool is exhausted",
                   "SCRIPT ERROR", "SHADER ERROR", "GL_INVALID_", "JSERROR", "autotest_fail"):
        if marker in text:
            issues.append(marker)
    starts = [line for line in text.splitlines() if "[runtime-worker] production ACTIVE started" in line]
    if len(starts) != 1 or "inline=false web_worker=true" not in starts[0]:
        issues.append("expected one active Web worker without inline fallback")
    if not re.search(r"\[autotest\] autotest_pass\b", text):
        issues.append("autotest did not reach the target day")
    return issues


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path, nargs="+")
    failed = False
    for path in parser.parse_args().logs:
        text = path.read_text(encoding="utf-8-sig")
        if path.suffix == ".json":
            text = "\n".join(str(row["message"]) for row in json.loads(text))
        issues = failures(text)
        print(path, ", ".join(issues) if issues else "PASS")
        failed |= bool(issues)
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
