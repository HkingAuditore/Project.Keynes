#!/usr/bin/env python3
"""Forbid Git LFS configuration, LFS pointers, and committed FMOD .bank binaries.

This repository does NOT use Git LFS (see docs/build-from-source.md §6 and §10.4).
Large FMOD soundbanks are distributed via GitHub Releases using
``tools/audio/soundbank_release.py`` rather than committed to Git or Git LFS.

This static guard fails closed (exit 1) when:
1. Any tracked ``.gitattributes`` file enables Git LFS (``filter=lfs``,
   ``diff=lfs``, or ``merge=lfs`` on a non-comment line).
2. Any FMOD ``.bank`` binary under ``Audio/ProjectKeynes/Build/`` or
   ``Project/project-keynes/assets/audio/banks/`` is tracked in Git.
3. Any staged file contains a Git LFS pointer header
   (``version https://git-lfs.github.com/spec/v1``).
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

LFS_ATTR_RE = re.compile(r"(?:^|\s)(?:filter|diff|merge)=lfs(?:\s|$)", re.IGNORECASE)
FORBIDDEN_BANK_PREFIXES = (
    "Audio/ProjectKeynes/Build/",
    "Project/project-keynes/assets/audio/banks/",
)
LFS_POINTER_PREFIX = b"version https://git-lfs.github.com/spec/v1"
LFS_POINTER_OID = b"oid sha256:"


def git(root: Path, *args: str) -> bytes:
    result = subprocess.run(["git", *args], cwd=str(root), capture_output=True, check=False)
    if result.returncode != 0:
        message = result.stderr.decode("utf-8", "replace").strip()
        raise RuntimeError(f"git {' '.join(args)} failed ({result.returncode}): {message}")
    return result.stdout


def validate_gitattributes_text(path: str, text: str) -> list[str]:
    """Return error messages for any non-comment line enabling Git LFS."""
    errors: list[str] = []
    for lineno, raw_line in enumerate(text.splitlines(), start=1):
        stripped = raw_line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if LFS_ATTR_RE.search(stripped):
            errors.append(
                f"{path}:{lineno}: Git LFS attribute is forbidden in this repository: {stripped}"
            )
    return errors


def validate_tracked_paths(paths: list[str]) -> list[str]:
    """Return error messages for any tracked FMOD .bank path."""
    errors: list[str] = []
    for raw_path in paths:
        norm = raw_path.replace("\\", "/")
        if not norm.lower().endswith(".bank"):
            continue
        if any(norm.startswith(prefix) for prefix in FORBIDDEN_BANK_PREFIXES):
            errors.append(
                f"{norm}: FMOD .bank binaries must not be committed to Git or Git LFS "
                f"(publish via GitHub Releases with tools/audio/soundbank_release.py)."
            )
    return errors


def is_lfs_pointer_bytes(data: bytes) -> bool:
    """Return True when raw file bytes look like a Git LFS pointer file."""
    if not data or len(data) > 1024:
        return False
    head = data.replace(b"\r\n", b"\n")
    return head.startswith(LFS_POINTER_PREFIX + b"\n") and LFS_POINTER_OID in head


def check_repo(root: Path) -> list[str]:
    errors: list[str] = []

    raw_tracked = git(root, "ls-files", "-z").decode("utf-8", "replace")
    tracked = [p for p in raw_tracked.split("\0") if p]

    # 1. Check every tracked .gitattributes file in the working tree / index.
    for rel in tracked:
        if Path(rel).name == ".gitattributes":
            full = root / rel
            if full.is_file():
                text = full.read_text(encoding="utf-8", errors="replace")
            else:
                text = git(root, "show", f":{rel}").decode("utf-8", "replace")
            errors.extend(validate_gitattributes_text(rel, text))

    # 2. Check tracked FMOD .bank paths.
    errors.extend(validate_tracked_paths(tracked))

    # 3. Check staged files for Git LFS pointer content.
    raw_staged = git(root, "diff", "--cached", "--name-only", "--diff-filter=ACMR", "-z")
    staged = [p for p in raw_staged.decode("utf-8", "replace").split("\0") if p]
    for rel in staged:
        blob_size = int(git(root, "cat-file", "-s", f":{rel}").decode("ascii", "replace").strip())
        if blob_size <= 1024:
            blob = git(root, "cat-file", "blob", f":{rel}")
            if is_lfs_pointer_bytes(blob):
                errors.append(f"{rel}: staged file is a Git LFS pointer (forbidden).")

    return errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Forbid Git LFS and committed FMOD .bank binaries.")
    parser.add_argument("--root", type=Path, default=ROOT, help="Repository root to inspect.")
    args = parser.parse_args(argv)

    try:
        errors = check_repo(args.root)
    except Exception as exc:
        print(f"check_no_git_lfs: ERROR: {exc}", file=sys.stderr)
        return 1

    if errors:
        print("check_no_git_lfs: FAILED", file=sys.stderr)
        for item in errors:
            print(f"  - {item}", file=sys.stderr)
        print(
            "Policy: Git LFS is disabled for this repository. Distribute FMOD .bank assets "
            "via GitHub Releases (see docs/build-from-source.md §6 and §10.4).",
            file=sys.stderr,
        )
        return 1

    print("check_no_git_lfs: OK (0 LFS attributes, 0 tracked FMOD .bank binaries, 0 staged LFS pointers)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
