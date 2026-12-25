#!/usr/bin/env python3
"""Project.Keynes OTA release tool (Phase 1: cumulative .pck patches + Ed25519 + COS).

Subcommands:
  keygen             Generate an Ed25519 keypair (private key kept outside git).
  snapshot-baseline  Record a file-hash baseline for a native release version.
  build-patch        Diff against a baseline, enforce ABI gate, and pack a .pck.
  sign-manifest      Sign updates.json with Ed25519 and write updates.json.sig.
  upload-cos         Upload updates.json, .sig, and patch .pck via coscmd.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
PROJECT_DIR = REPO_ROOT / "Project" / "project-keynes"
NATIVE_MANIFEST = PROJECT_DIR / "data" / "native_binding_manifest.json"

EXCLUDED_DIRS = {
    ".git", ".godot", "tmp", "tests", "test_output", "tools", "docs", "android",
    "addons", "_debug_atlas",
}
SAFE_PATCH_RE = re.compile(r"^[A-Za-z0-9._-]+\.pck$")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def is_safe_patch_filename(name: str) -> bool:
    if not name or len(name) > 128 or name.startswith(".") or ".." in name:
        return False
    return bool(SAFE_PATCH_RE.match(name))


def _load_ed25519_backend():
    try:
        from cryptography.hazmat.primitives.asymmetric.ed25519 import (
            Ed25519PrivateKey,
            Ed25519PublicKey,
        )
        from cryptography.hazmat.primitives import serialization
        return ("cryptography", Ed25519PrivateKey, Ed25519PublicKey, serialization)
    except ImportError:
        pass
    raise RuntimeError(
        "Python package 'cryptography' is required for Ed25519 signing. "
        "Install with: python -m pip install cryptography"
    )


def ed25519_keygen() -> tuple[bytes, bytes]:
    _, priv_cls, _, ser = _load_ed25519_backend()
    priv = priv_cls.generate()
    priv_raw = priv.private_bytes(ser.Encoding.Raw, ser.PrivateFormat.Raw, ser.NoEncryption())
    pub_raw = priv.public_key().public_bytes(ser.Encoding.Raw, ser.PublicFormat.Raw)
    return priv_raw, pub_raw


def ed25519_sign(message: bytes, priv_raw: bytes) -> bytes:
    if len(priv_raw) != 32:
        raise ValueError("Ed25519 private key must be 32 raw bytes")
    _, priv_cls, _, _ = _load_ed25519_backend()
    priv = priv_cls.from_private_bytes(priv_raw)
    return priv.sign(message)


def ed25519_verify(message: bytes, sig_raw: bytes, pub_raw: bytes) -> bool:
    if len(sig_raw) != 64 or len(pub_raw) != 32:
        return False
    _, _, pub_cls, _ = _load_ed25519_backend()
    try:
        pub_cls.from_public_bytes(pub_raw).verify(sig_raw, message)
        return True
    except Exception:
        return False


def collect_project_files(project_dir: Path) -> dict[str, str]:
    """Return { 'res://relative/path': sha256 } for patchable project assets."""
    result: dict[str, str] = {}
    for root, dirs, files in os.walk(project_dir):
        rel_root = Path(root).relative_to(project_dir)
        dirs[:] = sorted(d for d in dirs if d not in EXCLUDED_DIRS and not d.startswith("."))
        for fname in sorted(files):
            if fname.endswith((".bak", ".tmp", ".uid")) or ".bak-" in fname:
                continue
            full = Path(root) / fname
            rel = (rel_root / fname).as_posix()
            result[f"res://{rel}"] = sha256_file(full)
    return result


def compute_diff_files(baseline_files: dict[str, str], current_files: dict[str, str]) -> list[str]:
    changed = []
    for res_path, digest in sorted(current_files.items()):
        if baseline_files.get(res_path) != digest:
            changed.append(res_path)
    return changed


def expand_imported_artifacts(project_dir: Path, res_paths: list[str]) -> list[dict[str, str]]:
    """Map changed res:// files to PCK entries, including .godot/imported targets from .import."""
    entries: dict[str, str] = {}
    for res_path in res_paths:
        rel = res_path.removeprefix("res://")
        abs_src = project_dir / rel
        if not abs_src.is_file():
            continue
        entries[res_path] = str(abs_src.resolve())
        if rel.endswith(".import"):
            text = abs_src.read_text(encoding="utf-8", errors="ignore")
            for m in re.finditer(r'path="(res://\.godot/imported/[^"]+)"', text):
                imp_res = m.group(1)
                imp_abs = project_dir / imp_res.removeprefix("res://")
                if imp_abs.is_file():
                    entries[imp_res] = str(imp_abs.resolve())
    return [{"pck_path": k, "src_path": v} for k, v in sorted(entries.items())]


def validate_abi_gate(baseline_abi: str, current_abi: str) -> None:
    if not baseline_abi or not current_abi:
        raise ValueError("Missing native_abi_hash; cannot verify ABI compatibility.")
    if baseline_abi != current_abi:
        raise ValueError(
            f"ABI mismatch: baseline={baseline_abi} current={current_abi}. "
            "C++ native bindings changed; ship a native release instead of a .pck patch."
        )


def cmd_keygen(args: argparse.Namespace) -> int:
    priv_raw, pub_raw = ed25519_keygen()
    out_priv = Path(args.out_private).expanduser()
    out_priv.parent.mkdir(parents=True, exist_ok=True)
    out_priv.write_text(priv_raw.hex() + "\n", encoding="utf-8")
    print(f"Private key written (KEEP SECRET, DO NOT COMMIT): {out_priv}")
    print(f"Public key hex (embed in ota_build_meta.json):   {pub_raw.hex()}")
    return 0


def cmd_snapshot_baseline(args: argparse.Namespace) -> int:
    project_dir = Path(args.project_dir).resolve()
    manifest_file = project_dir / "data" / "native_binding_manifest.json"
    abi_hash = sha256_file(manifest_file)
    files = collect_project_files(project_dir)
    payload = {
        "schemaVersion": 1,
        "native_version": args.native_version,
        "platform": args.platform,
        "native_abi_hash": abi_hash,
        "file_count": len(files),
        "files": files,
    }
    out = Path(args.out).resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"Baseline snapshot written: {out} ({len(files)} files, abi={abi_hash[:12]})")
    return 0


def cmd_build_patch(args: argparse.Namespace) -> int:
    project_dir = Path(args.project_dir).resolve()
    baseline = json.loads(Path(args.baseline).read_text(encoding="utf-8"))
    current_abi = sha256_file(project_dir / "data" / "native_binding_manifest.json")
    validate_abi_gate(baseline.get("native_abi_hash", ""), current_abi)

    out_pck = Path(args.out_pck).resolve()
    if not is_safe_patch_filename(out_pck.name):
        raise ValueError(f"Unsafe patch filename: {out_pck.name}")

    current_files = collect_project_files(project_dir)
    changed = compute_diff_files(baseline.get("files", {}), current_files)
    if not changed:
        print("No changed files compared to baseline; refusing to emit empty patch.", file=sys.stderr)
        return 2

    entries = expand_imported_artifacts(project_dir, changed)
    pack_manifest = out_pck.with_suffix(".pack_manifest.json")
    pack_manifest.parent.mkdir(parents=True, exist_ok=True)
    pack_manifest.write_text(json.dumps({"files": entries}, indent=2), encoding="utf-8")

    godot_bin = args.godot_bin or os.environ.get("GODOT_BIN", "")
    if not godot_bin:
        raise RuntimeError("Set --godot-bin or GODOT_BIN to invoke Godot PCKPacker.")

    cmd = [
        godot_bin, "--headless", "--path", str(project_dir),
        "--script", "tools/ota/pack_pck.gd", "--",
        f"--manifest={pack_manifest}", f"--out={out_pck}",
    ]
    proc = subprocess.run(cmd, check=False)
    if proc.returncode != 0:
        return proc.returncode

    digest = sha256_file(out_pck)
    print(f"Patch built: {out_pck} ({out_pck.stat().st_size} bytes, sha256={digest})")
    return 0


def cmd_sign_manifest(args: argparse.Namespace) -> int:
    manifest_path = Path(args.manifest).resolve()
    raw = manifest_path.read_bytes()
    # Validate JSON before signing.
    json.loads(raw.decode("utf-8"))
    priv_hex = Path(args.private_key).expanduser().read_text(encoding="utf-8").strip()
    priv_raw = bytes.fromhex(priv_hex)
    sig_raw = ed25519_sign(raw, priv_raw)
    sig_path = Path(args.out_sig).resolve() if args.out_sig else manifest_path.with_suffix(".json.sig")
    sig_path.write_text(sig_raw.hex() + "\n", encoding="utf-8")
    print(f"Signed {manifest_path} -> {sig_path}")
    return 0


def is_safe_relative_path(rel: str) -> bool:
    if not rel or len(rel) > 260 or rel.startswith(("/", "\\")) or ":" in rel or "\x00" in rel:
        return False
    norm = rel.replace("\\", "/")
    for seg in norm.split("/"):
        if seg in ("", ".", ".."):
            return False
    return True


def build_native_manifest_dict(
    export_dir: Path,
    native_version: str,
    version_code: int,
    platform: str,
    entrypoint: str,
    base_url: str,
) -> dict:
    if version_code <= 0 or not native_version:
        raise ValueError("Invalid native_version or version_code")
    if not is_safe_relative_path(entrypoint):
        raise ValueError(f"Unsafe entrypoint: {entrypoint}")
    skip_names = {"README.txt", "build_info.json", "launcher_config.json"}
    files = []
    base = base_url.rstrip("/")
    for root, dirs, fnames in os.walk(export_dir):
        dirs[:] = sorted(d for d in dirs if not d.startswith("_ota_"))
        for fname in sorted(fnames):
            if fname in skip_names or fname.endswith((".tmp", ".bak")):
                continue
            full = Path(root) / fname
            rel = full.relative_to(export_dir).as_posix()
            if not is_safe_relative_path(rel):
                raise ValueError(f"Unsafe exported path: {rel}")
            digest = sha256_file(full)
            files.append({
                "path": rel,
                "sha256": digest,
                "size": full.stat().st_size,
                "url": f"{base}/ota/native/{native_version}/{platform}/files/{digest}",
            })
    if not any(f["path"] == entrypoint for f in files):
        raise ValueError(f"Entrypoint not found in export_dir: {entrypoint}")
    return {
        "schemaVersion": 1,
        "nativeVersion": native_version,
        "versionCode": version_code,
        "platform": platform,
        "entrypoint": entrypoint,
        "files": files,
    }


def cmd_build_native_manifest(args: argparse.Namespace) -> int:
    export_dir = Path(args.export_dir).resolve()
    manifest = build_native_manifest_dict(
        export_dir=export_dir,
        native_version=args.native_version,
        version_code=args.version_code,
        platform=args.platform,
        entrypoint=args.entrypoint,
        base_url=args.base_url,
    )
    out_dir = Path(args.out_dir).resolve()
    files_dir = out_dir / "files"
    files_dir.mkdir(parents=True, exist_ok=True)
    for entry in manifest["files"]:
        src = export_dir / entry["path"]
        dst = files_dir / entry["sha256"]
        if not dst.exists():
            shutil.copy2(src, dst)
    manifest_path = out_dir / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"Native manifest written: {manifest_path} ({len(manifest['files'])} files)")
    return 0


def cmd_upload_cos(args: argparse.Namespace) -> int:
    channel = args.channel
    if channel not in ("staging", "production"):
        raise ValueError(f"Unsupported channel: {channel}")
    manifest_path = Path(args.manifest).resolve()
    sig_path = Path(args.sig).resolve()
    uploads: list[tuple[Path, str, str]] = []
    if args.pck:
        pck_path = Path(args.pck).resolve()
        if not is_safe_patch_filename(pck_path.name):
            raise ValueError(f"Unsafe patch filename: {pck_path.name}")
        remote_pck = f"ota/patches/{args.native_version}/{args.platform}/{pck_path.name}"
        uploads.append((pck_path, remote_pck, "Cache-Control:max-age=604800"))
    # Upload manifest & signature AFTER patch artifact so clients never see a dangling URL.
    uploads.append((sig_path, f"ota/{channel}/updates.json.sig", "Cache-Control:max-age=60, must-revalidate"))
    uploads.append((manifest_path, f"ota/{channel}/updates.json", "Cache-Control:max-age=60, must-revalidate"))

    for local_file, remote_key, cache_header in uploads:
        cmd = ["coscmd", "upload", "-H", cache_header, str(local_file), remote_key]
        if args.dry_run:
            print("[dry-run]", " ".join(cmd))
        else:
            subprocess.run(cmd, check=True)
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Project.Keynes OTA release tool")
    sub = parser.add_subparsers(dest="command", required=True)

    p_kg = sub.add_parser("keygen")
    p_kg.add_argument("--out-private", required=True)
    p_kg.set_defaults(func=cmd_keygen)

    p_sb = sub.add_parser("snapshot-baseline")
    p_sb.add_argument("--native-version", required=True)
    p_sb.add_argument("--platform", required=True)
    p_sb.add_argument("--project-dir", default=str(PROJECT_DIR))
    p_sb.add_argument("--out", required=True)
    p_sb.set_defaults(func=cmd_snapshot_baseline)

    p_bp = sub.add_parser("build-patch")
    p_bp.add_argument("--baseline", required=True)
    p_bp.add_argument("--out-pck", required=True)
    p_bp.add_argument("--project-dir", default=str(PROJECT_DIR))
    p_bp.add_argument("--godot-bin", default="")
    p_bp.set_defaults(func=cmd_build_patch)

    p_sm = sub.add_parser("sign-manifest")
    p_sm.add_argument("--manifest", required=True)
    p_sm.add_argument("--private-key", required=True)
    p_sm.add_argument("--out-sig", default="")
    p_sm.set_defaults(func=cmd_sign_manifest)

    p_nm = sub.add_parser("build-native-manifest")
    p_nm.add_argument("--export-dir", required=True)
    p_nm.add_argument("--native-version", required=True)
    p_nm.add_argument("--version-code", type=int, required=True)
    p_nm.add_argument("--platform", required=True)
    p_nm.add_argument("--entrypoint", required=True)
    p_nm.add_argument("--base-url", required=True)
    p_nm.add_argument("--out-dir", required=True)
    p_nm.set_defaults(func=cmd_build_native_manifest)

    p_up = sub.add_parser("upload-cos")
    p_up.add_argument("--channel", required=True, choices=["staging", "production"])
    p_up.add_argument("--manifest", required=True)
    p_up.add_argument("--sig", required=True)
    p_up.add_argument("--pck", default="")
    p_up.add_argument("--native-version", default="")
    p_up.add_argument("--platform", default="")
    p_up.add_argument("--dry-run", action="store_true")
    p_up.set_defaults(func=cmd_upload_cos)

    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
