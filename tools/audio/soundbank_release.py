#!/usr/bin/env python3
"""Package, verify, and fetch FMOD SoundBank bundles via GitHub Releases.

Policy (docs/build-from-source.md §6 & §10.4):
- This repository does NOT use Git LFS.
- Baked FMOD ``.bank`` binaries under ``Audio/ProjectKeynes/Build/`` and
  ``Project/project-keynes/assets/audio/banks/`` are NOT committed to Git.
- SoundBanks are published as a single versioned zip asset on GitHub Releases
  and restored locally with this script.

Examples:
    # 1) Package local Audio/ProjectKeynes/Build into tmp/soundbanks-release/
    python tools/audio/soundbank_release.py pack --tag audio-banks-20261223

    # 2) Restore from a GitHub Release tag and sync into Godot project
    python tools/audio/soundbank_release.py fetch --tag audio-banks-20261223 --sync

    # 3) Restore from a local zip archive (offline / air-gapped)
    python tools/audio/soundbank_release.py fetch --archive tmp/soundbanks-release/ProjectKeynes-soundbanks.zip --sync
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
import posixpath
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
BUILD_ROOT = REPO / "Audio" / "ProjectKeynes" / "Build"
DEFAULT_OUT_DIR = REPO / "tmp" / "soundbanks-release"
DEFAULT_GITHUB_REPO = "HkingAuditore/Project.Keynes"
ARCHIVE_NAME = "ProjectKeynes-soundbanks.zip"
SHA256_NAME = "ProjectKeynes-soundbanks.sha256"
MANIFEST_NAME = "ProjectKeynes-soundbanks.manifest.json"

PLATFORMS = ("Desktop", "Mobile", "HTML5")
ERAS = (
    "stone",
    "agrarian",
    "kingdom",
    "empire",
    "exploration",
    "enlightenment",
    "steam",
    "electric",
    "atomic",
    "information",
    "intelligence",
)
EXPECTED_BANKS = tuple(
    sorted({"Master.bank", "Master.strings.bank", "Music.bank", "UI.bank"} | {f"Music_{era}.bank" for era in ERAS})
)
EXPECTED_ARCHIVE_PATHS = frozenset(
    f"Audio/ProjectKeynes/Build/{platform}/{bank}"
    for platform in PLATFORMS
    for bank in EXPECTED_BANKS
)
LFS_POINTER_PREFIX = b"version https://git-lfs.github.com/spec/v1"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def validate_bank_header(path_label: str, header: bytes) -> None:
    """Reject empty files, Git LFS pointers, or non-RIFF FMOD banks."""
    if header.startswith(LFS_POINTER_PREFIX):
        raise ValueError(f"{path_label}: Git LFS pointer detected (forbidden)")
    if len(header) < 4 or header[:4] != b"RIFF":
        raise ValueError(f"{path_label}: invalid FMOD bank header (expected RIFF)")


def validate_archive_member_path(member_name: str) -> str:
    """Validate and normalize a zip member path; reject traversal or unexpected files."""
    if "\\" in member_name or member_name.startswith("/") or ":" in member_name:
        raise ValueError(f"Unsafe archive member path: {member_name}")
    normalized = posixpath.normpath(member_name)
    if normalized in ("", ".") or normalized.startswith("../") or "/../" in normalized:
        raise ValueError(f"Path traversal in archive member: {member_name}")
    if normalized != member_name:
        raise ValueError(f"Non-canonical archive member path: {member_name}")
    if normalized not in EXPECTED_ARCHIVE_PATHS:
        raise ValueError(f"Unexpected archive member: {member_name}")
    return normalized


def pack_soundbanks(
    build_root: Path,
    out_dir: Path,
    *,
    tag: str,
    repo_slug: str = DEFAULT_GITHUB_REPO,
) -> dict:
    entries: list[dict] = []
    files_to_pack: list[tuple[Path, str]] = []

    for platform in PLATFORMS:
        plat_dir = build_root / platform
        if not plat_dir.is_dir():
            raise FileNotFoundError(f"Missing platform build directory: {plat_dir}")
        for bank in EXPECTED_BANKS:
            src = plat_dir / bank
            if not src.is_file():
                raise FileNotFoundError(f"Missing bank file: {src}")
            with src.open("rb") as fh:
                header = fh.read(64)
            rel_arc = f"Audio/ProjectKeynes/Build/{platform}/{bank}"
            validate_bank_header(rel_arc, header)
            digest = sha256_file(src)
            size = src.stat().st_size
            entries.append({"path": rel_arc, "bytes": size, "sha256": digest})
            files_to_pack.append((src, rel_arc))

    out_dir.mkdir(parents=True, exist_ok=True)
    archive_path = out_dir / ARCHIVE_NAME
    with zipfile.ZipFile(archive_path, "w", compression=zipfile.ZIP_STORED) as zf:
        for src, rel_arc in files_to_pack:
            zf.write(src, arcname=rel_arc)

    archive_sha = sha256_file(archive_path)
    archive_bytes = archive_path.stat().st_size

    sha_path = out_dir / SHA256_NAME
    sha_path.write_text(f"{archive_sha}  {ARCHIVE_NAME}\n", encoding="utf-8", newline="\n")

    manifest = {
        "schema": "project-keynes.soundbanks.v1",
        "tag": tag,
        "repo": repo_slug,
        "archive": ARCHIVE_NAME,
        "archive_bytes": archive_bytes,
        "archive_sha256": archive_sha,
        "platforms": list(PLATFORMS),
        "file_count": len(entries),
        "files": entries,
    }
    manifest_path = out_dir / MANIFEST_NAME
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    return manifest


def extract_archive_safe(archive_path: Path, repo_root: Path, *, expected_sha256: str | None = None) -> int:
    if not archive_path.is_file():
        raise FileNotFoundError(f"Archive not found: {archive_path}")

    actual_sha = sha256_file(archive_path)
    if expected_sha256 is not None:
        want = expected_sha256.strip().lower()
        if actual_sha.lower() != want:
            raise ValueError(f"SHA256 mismatch for {archive_path.name}: expected {want}, got {actual_sha}")

    with zipfile.ZipFile(archive_path, "r") as zf:
        infos = [info for info in zf.infolist() if not info.is_dir()]
        seen: set[str] = set()
        for info in infos:
            norm = validate_archive_member_path(info.filename)
            if norm in seen:
                raise ValueError(f"Duplicate archive member: {norm}")
            seen.add(norm)
            with zf.open(info, "r") as fh:
                validate_bank_header(norm, fh.read(64))

        missing = sorted(EXPECTED_ARCHIVE_PATHS - seen)
        if missing:
            raise ValueError(f"Archive is missing {len(missing)} required bank files (e.g. {missing[0]})")

        # Stage into a temp dir first so extraction is all-or-nothing.
        with tempfile.TemporaryDirectory(prefix="pk_banks_") as tmp_dir:
            tmp_root = Path(tmp_dir)
            for info in infos:
                norm = info.filename
                dst_tmp = tmp_root / norm
                dst_tmp.parent.mkdir(parents=True, exist_ok=True)
                with zf.open(info, "r") as src_fh, dst_tmp.open("wb") as dst_fh:
                    shutil.copyfileobj(src_fh, dst_fh, length=1 << 20)

            for norm in sorted(seen):
                src_tmp = tmp_root / norm
                final_dst = repo_root / norm
                final_dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(src_tmp, final_dst)

    return len(seen)


def download_file(url: str, dest: Path) -> None:
    if not url.startswith("https://"):
        raise ValueError(f"Only https:// URLs are allowed for soundbank downloads: {url}")
    req = urllib.request.Request(url, headers={"User-Agent": "ProjectKeynes-SoundbankFetch/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp, dest.open("wb") as fh:
        shutil.copyfileobj(resp, fh, length=1 << 20)


def cmd_pack(args: argparse.Namespace) -> int:
    tag = args.tag or f"audio-banks-{dt.date.today().strftime('%Y%m%d')}"
    manifest = pack_soundbanks(args.build_root, args.out_dir, tag=tag, repo_slug=args.repo)
    archive_path = args.out_dir / ARCHIVE_NAME
    sha_path = args.out_dir / SHA256_NAME
    manifest_path = args.out_dir / MANIFEST_NAME
    print(f"[soundbank] Packed {manifest['file_count']} banks -> {archive_path} ({manifest['archive_bytes'] / (1024 * 1024):.2f} MiB)")
    print(f"[soundbank] SHA256: {manifest['archive_sha256']}")
    print("[soundbank] Upload to GitHub Releases (never commit .bank to Git or Git LFS):")
    print(
        f'  gh release create "{tag}" "{archive_path}" "{sha_path}" "{manifest_path}" '
        f'--repo "{args.repo}" --title "FMOD SoundBanks ({tag})" '
        f'--notes "Prebuilt FMOD Desktop/Mobile/HTML5 soundbanks (45 files, no Git LFS)."'
    )
    return 0


def cmd_fetch(args: argparse.Namespace) -> int:
    expected_sha = args.sha256
    if args.archive:
        count = extract_archive_safe(args.archive, args.repo_root, expected_sha256=expected_sha)
    else:
        url = args.url
        if not url:
            if not args.tag:
                raise ValueError("Provide one of --archive, --tag, or --url")
            url = f"https://github.com/{args.repo}/releases/download/{args.tag}/{ARCHIVE_NAME}"
        with tempfile.TemporaryDirectory(prefix="pk_banks_dl_") as tmp_dir:
            tmp_zip = Path(tmp_dir) / ARCHIVE_NAME
            print(f"[soundbank] Downloading {url} ...")
            download_file(url, tmp_zip)
            if not expected_sha and args.tag:
                sha_url = f"https://github.com/{args.repo}/releases/download/{args.tag}/{SHA256_NAME}"
                tmp_sha = Path(tmp_dir) / SHA256_NAME
                try:
                    download_file(sha_url, tmp_sha)
                    expected_sha = tmp_sha.read_text(encoding="utf-8").strip().split()[0]
                except Exception:
                    pass
            count = extract_archive_safe(tmp_zip, args.repo_root, expected_sha256=expected_sha)

    print(f"[soundbank] Restored {count} verified FMOD banks into {args.repo_root / 'Audio' / 'ProjectKeynes' / 'Build'}")
    if args.sync:
        sync_script = args.repo_root / "tools" / "audio" / "sync_bank_imports.py"
        result = subprocess.run([sys.executable, str(sync_script), "--from-build"], check=False)
        return result.returncode
    return 0


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(description="Package and fetch FMOD SoundBanks via GitHub Releases (no Git LFS).")
    sub = ap.add_subparsers(dest="command", required=True)

    p_pack = sub.add_parser("pack", help="Validate and zip local Audio/ProjectKeynes/Build/*.bank for GitHub Release.")
    p_pack.add_argument("--tag", default="", help="Release tag name (default: audio-banks-YYYYMMDD).")
    p_pack.add_argument("--repo", default=DEFAULT_GITHUB_REPO, help="GitHub owner/repo slug.")
    p_pack.add_argument("--build-root", type=Path, default=BUILD_ROOT, help="Source FMOD Build directory.")
    p_pack.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR, help="Output directory for zip/sha256/manifest.")
    p_pack.set_defaults(func=cmd_pack)

    p_fetch = sub.add_parser("fetch", help="Restore verified FMOD SoundBanks from GitHub Release or local zip.")
    p_fetch.add_argument("--archive", type=Path, help="Local ProjectKeynes-soundbanks.zip path.")
    p_fetch.add_argument("--tag", help="GitHub Release tag (e.g. audio-banks-20261223).")
    p_fetch.add_argument("--url", help="Explicit https:// download URL for ProjectKeynes-soundbanks.zip.")
    p_fetch.add_argument("--sha256", help="Expected SHA256 hex digest of the zip archive.")
    p_fetch.add_argument("--repo", default=DEFAULT_GITHUB_REPO, help="GitHub owner/repo slug.")
    p_fetch.add_argument("--repo-root", type=Path, default=REPO, help="Repository root to restore into.")
    p_fetch.add_argument("--sync", action="store_true", help="Also run sync_bank_imports.py --from-build after restore.")
    p_fetch.set_defaults(func=cmd_fetch)

    return ap


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except Exception as exc:
        print(f"[soundbank] ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
