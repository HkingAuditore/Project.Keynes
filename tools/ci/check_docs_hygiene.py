#!/usr/bin/env python3
"""Static documentation hygiene guard for Project.Keynes.

Enforces the dual-axis hub-and-spoke documentation rules:
1. No broken markdown links in core entry indexes and skills/*/SKILL.md.
2. No markdown files added to deprecated directories.
3. Whitelist for docs/ root markdown files (README.md, build-from-source.md).
4. Line-count caps on feature-status.md (<= 600) and feature-guides.md (<= 300).
5. Active plans in docs/plans/*.md (except README.md) must carry a status header
   containing ``状态：`` within the first 15 lines.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT_DEFAULT = Path(__file__).resolve().parents[2]

DOCS_ROOT_ALLOWLIST = {"README.md", "build-from-source.md"}

DEPRECATED_DIRS = (
    "Project/project-keynes/docs",
    "worklog",
    "references",
    "docs/cpp-dots-runtime",
    "docs/visual-optimization",
    "docs/ui",
    "docs/audio",
    "docs/runtime",
)

CORE_LINK_CHECK_FILES = (
    "README.md",
    "AGENTS.md",
    "docs/README.md",
    "docs/design/README.md",
    "docs/architecture/README.md",
    "docs/systems/README.md",
    "docs/guides/README.md",
    "docs/plans/README.md",
    "docs/archive/README.md",
)

FEATURE_STATUS_MAX_LINES = 600
FEATURE_GUIDES_MAX_LINES = 300
PLAN_HEADER_SCAN_LINES = 15

MD_LINK_RE = re.compile(r"\[[^\]]+\]\(([^)]+)\)")


def _strip_code_fences(text: str) -> str:
    out_lines: list[str] = []
    in_fence = False
    for line in text.splitlines():
        if line.lstrip().startswith("```"):
            in_fence = not in_fence
            continue
        if not in_fence:
            out_lines.append(line)
    return "\n".join(out_lines)


def check_links(repo_root: Path) -> list[str]:
    violations: list[str] = []
    targets: list[Path] = []
    for rel in CORE_LINK_CHECK_FILES:
        p = repo_root / rel
        if p.exists():
            targets.append(p)
    systems_dir = repo_root / "docs" / "systems"
    if systems_dir.is_dir():
        targets.extend(sorted(systems_dir.glob("*/README.md")))
    skills_dir = repo_root / "skills"
    if skills_dir.is_dir():
        targets.extend(sorted(skills_dir.glob("*/SKILL.md")))

    for md_file in targets:
        rel_src = md_file.relative_to(repo_root).as_posix()
        body = _strip_code_fences(md_file.read_text(encoding="utf-8", errors="replace"))
        for raw_target in MD_LINK_RE.findall(body):
            target = raw_target.strip()
            if not target or target.startswith(("#", "http://", "https://", "mailto:", "file://", "conversation://")):
                continue
            path_part = target.split("#", 1)[0].split("?", 1)[0].strip()
            if not path_part:
                continue
            # Ignore placeholder templates like <domain>
            if "<" in path_part or ">" in path_part or "*" in path_part:
                continue
            resolved = (md_file.parent / path_part).resolve()
            if not resolved.exists():
                violations.append(f"{rel_src}: broken link `{raw_target}`")
    return violations


def check_deprecated_dirs(repo_root: Path) -> list[str]:
    violations: list[str] = []
    for rel_dir in DEPRECATED_DIRS:
        d = repo_root / rel_dir
        if not d.is_dir():
            continue
        for md in sorted(d.rglob("*.md")):
            violations.append(
                f"{md.relative_to(repo_root).as_posix()}: markdown file in deprecated directory `{rel_dir}/`"
            )
    return violations


def check_docs_root_allowlist(repo_root: Path) -> list[str]:
    violations: list[str] = []
    docs_dir = repo_root / "docs"
    if not docs_dir.is_dir():
        return violations
    for entry in sorted(docs_dir.iterdir()):
        if entry.is_file() and entry.suffix.lower() == ".md":
            # Allow local gitignored private setup doc if present
            if entry.name == "3000-mcp-setup.md":
                continue
            if entry.name not in DOCS_ROOT_ALLOWLIST:
                violations.append(
                    f"docs/{entry.name}: stray markdown file in docs/ root (allowed: {sorted(DOCS_ROOT_ALLOWLIST)})"
                )
    return violations


def check_doc_line_caps(repo_root: Path) -> list[str]:
    violations: list[str] = []
    caps = (
        ("docs/architecture/feature-status.md", FEATURE_STATUS_MAX_LINES, "archive older entries to docs/archive/status/YYYY-MM.md"),
        ("docs/architecture/feature-guides.md", FEATURE_GUIDES_MAX_LINES, "move detailed constraints into docs/systems/<domain>/constraints.md"),
    )
    for rel, limit, hint in caps:
        p = repo_root / rel
        if not p.exists():
            continue
        line_count = len(p.read_text(encoding="utf-8", errors="replace").splitlines())
        if line_count > limit:
            violations.append(f"{rel}: {line_count} lines exceeds cap {limit} ({hint})")
    return violations


def check_active_plan_headers(repo_root: Path) -> list[str]:
    violations: list[str] = []
    plans_dir = repo_root / "docs" / "plans"
    if not plans_dir.is_dir():
        return violations
    for p in sorted(plans_dir.glob("*.md")):
        if p.name == "README.md":
            continue
        head = "\n".join(p.read_text(encoding="utf-8", errors="replace").splitlines()[:PLAN_HEADER_SCAN_LINES])
        if "状态：" not in head and "状态:" not in head:
            violations.append(
                f"docs/plans/{p.name}: missing `状态：` metadata header within first {PLAN_HEADER_SCAN_LINES} lines"
            )
    return violations


def run_all_checks(repo_root: Path) -> list[str]:
    violations: list[str] = []
    violations.extend(check_links(repo_root))
    violations.extend(check_deprecated_dirs(repo_root))
    violations.extend(check_docs_root_allowlist(repo_root))
    violations.extend(check_doc_line_caps(repo_root))
    violations.extend(check_active_plan_headers(repo_root))
    return violations


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Check Project.Keynes documentation hygiene.")
    parser.add_argument("--root", type=Path, default=ROOT_DEFAULT, help="Repository root directory")
    args = parser.parse_args(argv)
    violations = run_all_checks(args.root.resolve())
    if violations:
        for v in violations:
            print(f"ERROR: {v}", file=sys.stderr)
        print(f"docs hygiene: {len(violations)} violation(s)", file=sys.stderr)
        return 1
    print("docs hygiene: ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
