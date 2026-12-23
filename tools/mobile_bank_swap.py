#!/usr/bin/env python3
"""mobile_bank_swap.py —— Android / Mobile 导出专用的 FMOD bank 构建期替换（事后必恢复）。

目的：
  Desktop Bank 保持高音质（Vorbis q=88），但移动端 APK/IPA 不应直接打包 ~280 MB 的
  Desktop Bank。本工具在导出 Android/iOS 包前，将工程内 4 个核心 Bank + 11 个时代
  Bank（含 `.godot/imported/` 缓存与 md5 边车）原子切换为 `Audio/ProjectKeynes/Build/Mobile/`
  的深度压缩版本；导出结束后（无论成功失败）按原 SHA256 字节级还原 Desktop 原版。

用法：
  python tools/mobile_bank_swap.py plan
  python tools/mobile_bank_swap.py begin
  python tools/mobile_bank_swap.py end
  python tools/mobile_bank_swap.py restore
  python tools/mobile_bank_swap.py status

环境变量：
  PK_MOBILE_SKIP_BANK_SWAP=1  跳过替换（仅排错用）
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import sys
import time
from dataclasses import asdict, dataclass
from typing import Any

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PROJECT = os.path.join(REPO, "Project", "project-keynes")
BANK_SRC = os.path.join(PROJECT, "assets", "audio", "banks", "Desktop")
MOBILE_BUILD = os.path.join(REPO, "Audio", "ProjectKeynes", "Build", "Mobile")
IMPORTED_DIR = os.path.join(PROJECT, ".godot", "imported")

STATE_DIR = os.path.join(REPO, "tmp", "mobile_bank_swap")
STATE_FILE = os.path.join(STATE_DIR, "state.json")
BACKUP_DIR = os.path.join(STATE_DIR, "backup")
WEB_STATE_FILE = os.path.join(REPO, "tmp", "web_bank_downgrade", "state.json")

CORE_BANKS = ["Master.strings.bank", "Master.bank", "Music.bank", "UI.bank"]
ERA_BANKS = [
    "Music_stone.bank", "Music_agrarian.bank", "Music_kingdom.bank",
    "Music_empire.bank", "Music_exploration.bank",
    "Music_enlightenment.bank", "Music_steam.bank",
    "Music_electric.bank", "Music_atomic.bank",
    "Music_information.bank", "Music_intelligence.bank",
]
ALL_BANKS = CORE_BANKS + ERA_BANKS

SKIP_ENV = "PK_MOBILE_SKIP_BANK_SWAP"
MIN_SAVING_BYTES = 10 * 1024 * 1024


def skipped() -> bool:
    return os.environ.get(SKIP_ENV, "").strip().lower() in ("1", "true", "yes")


def mb(n: int) -> str:
    return f"{n / (1024 * 1024):.2f} MB"


def hash_file(path: str, algo: str) -> str:
    h = hashlib.new(algo)
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def sha256_file(path: str) -> str:
    return hash_file(path, "sha256")


def md5_file(path: str) -> str:
    return hash_file(path, "md5")


def is_valid_bank(path: str) -> tuple[bool, str]:
    try:
        size = os.path.getsize(path)
        if size < 64:
            return False, f"体积过小 ({size} B)"
        with open(path, "rb") as fh:
            head = fh.read(16)
        if head[:4] != b"RIFF":
            return False, f"魔数不是 RIFF ({head[:4]!r})"
        if b"FEV " not in head[8:16]:
            return False, f"RIFF 类型不是 FEV ({head[8:16]!r})"
        return True, "ok"
    except OSError as exc:
        return False, str(exc)


def parse_import_dest(import_path: str) -> str | None:
    if not os.path.exists(import_path):
        return None
    with open(import_path, "r", encoding="utf-8", errors="replace") as fh:
        text = fh.read()
    m = re.search(r'^\s*path="res://([^"]+)"', text, re.MULTILINE)
    if not m:
        return None
    return os.path.join(PROJECT, m.group(1).replace("/", os.sep))


def find_md5_sidecar(dest_path: str | None) -> str | None:
    if not dest_path:
        return None
    base = os.path.basename(dest_path)
    m = re.match(r"^(.+\.bank-[0-9a-f]+)\.", base)
    if not m:
        return None
    cand = os.path.join(IMPORTED_DIR, m.group(1) + ".md5")
    return cand if os.path.exists(cand) else None


def md5_text(src_md5: str, dst_md5: str) -> str:
    return f'source_md5="{src_md5}"\ndest_md5="{dst_md5}"\n'


@dataclass
class BankRecord:
    bank: str
    src: str
    dest: str | None
    sidecar: str | None
    src_sha: str
    src_md5: str
    src_size: int
    dest_sha: str | None
    new_sha: str
    new_md5: str
    new_size: int


def load_state() -> dict[str, Any] | None:
    if not os.path.exists(STATE_FILE):
        return None
    with open(STATE_FILE, "r", encoding="utf-8") as fh:
        return json.load(fh)


def save_state(records: list[BankRecord]) -> None:
    os.makedirs(STATE_DIR, exist_ok=True)
    payload = {
        "created_at": time.strftime("%Y-%m-%d %H:%M:%S"),
        "mobile_build": MOBILE_BUILD,
        "records": [asdict(r) for r in records],
    }
    tmp = STATE_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, indent=2, ensure_ascii=False)
    os.replace(tmp, STATE_FILE)


def restore_from_state(state: dict[str, Any]) -> int:
    errors: list[str] = []
    for rec in state.get("records", []):
        bank = rec["bank"]
        bak_src = os.path.join(BACKUP_DIR, bank + ".orig")
        bak_dest = os.path.join(BACKUP_DIR, bank + ".dest")
        src = rec["src"]
        dest = rec.get("dest")
        sidecar = rec.get("sidecar")

        if not os.path.exists(bak_src):
            errors.append(f"{bank}: 备份缺失 {bak_src}")
            continue
        shutil.copy2(bak_src, src)
        if sha256_file(src) != rec["src_sha"]:
            errors.append(f"{bank}: 还原后源文件 sha256 不符")
        if dest and os.path.exists(bak_dest):
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            shutil.copy2(bak_dest, dest)
            if rec.get("dest_sha") and sha256_file(dest) != rec["dest_sha"]:
                errors.append(f"{bank}: 还原后导入缓存 sha256 不符")
        if sidecar:
            os.makedirs(os.path.dirname(sidecar), exist_ok=True)
            with open(sidecar, "w", encoding="utf-8", newline="\n") as fh:
                fh.write(md5_text(rec["src_md5"], rec["src_md5"]))

    if errors:
        for e in errors:
            print(f"[mobile-bank] 还原失败: {e}", file=sys.stderr)
        return 1

    shutil.rmtree(STATE_DIR, ignore_errors=True)
    print(f"[mobile-bank] 已无损还原全部 {len(state.get('records', []))} 个 Desktop bank")
    return 0


def build_plan() -> tuple[list[BankRecord], list[str]]:
    records: list[BankRecord] = []
    problems: list[str] = []
    if not os.path.isdir(MOBILE_BUILD):
        problems.append(
            f"Mobile bank 目录不存在: {MOBILE_BUILD}（先跑 powershell -File tools\\audio\\Build-FmodBanks.ps1 -Platforms Mobile）"
        )
        return records, problems

    for bank in ALL_BANKS:
        src = os.path.join(BANK_SRC, bank)
        new = os.path.join(MOBILE_BUILD, bank)
        if not os.path.exists(src):
            problems.append(f"{bank}: 工程源文件不存在 {src}")
            continue
        if not os.path.exists(new):
            problems.append(f"{bank}: Mobile 版本不存在 {new}")
            continue
        ok, reason = is_valid_bank(new)
        if not ok:
            problems.append(f"{bank}: Mobile bank 校验失败 ({reason})")
            continue
        dest = parse_import_dest(src + ".import")
        sidecar = find_md5_sidecar(dest)
        dest_sha = sha256_file(dest) if (dest and os.path.exists(dest)) else None
        records.append(BankRecord(
            bank=bank,
            src=src,
            dest=dest,
            sidecar=sidecar,
            src_sha=sha256_file(src),
            src_md5=md5_file(src),
            src_size=os.path.getsize(src),
            dest_sha=dest_sha,
            new_sha=sha256_file(new),
            new_md5=md5_file(new),
            new_size=os.path.getsize(new),
        ))
    return records, problems


def cmd_plan(_args: Any) -> int:
    records, problems = build_plan()
    if problems:
        for p in problems:
            print(f"[mobile-bank] 问题: {p}", file=sys.stderr)
        return 1
    before = sum(r.src_size for r in records)
    after = sum(r.new_size for r in records)
    print("| bank | Desktop | Mobile | 节省 |")
    print("| :--- | ---: | ---: | ---: |")
    for r in records:
        print(f"| {r.bank:<24} | {mb(r.src_size):>9} | {mb(r.new_size):>9} | {mb(r.src_size - r.new_size):>9} |")
    print(f"\n合计: {mb(before)} -> {mb(after)}（节省 {mb(before - after)}，缩减 {(1.0 - after / max(before, 1)) * 100:.1f}%）")
    return 0


def cmd_begin(_args: Any) -> int:
    if skipped():
        print(f"[mobile-bank] 跳过（{SKIP_ENV}=1）")
        return 0
    if os.path.exists(WEB_STATE_FILE):
        print("[mobile-bank] 错误: 检测到 web_bank_downgrade 处于未收尾中间态，请先运行 python tools/web_bank_downgrade.py end", file=sys.stderr)
        return 1
    existing = load_state()
    if existing:
        print("[mobile-bank] 检测到上次中断残留，先自动还原再重新开始...")
        if restore_from_state(existing) != 0:
            return 1

    records, problems = build_plan()
    if problems:
        for p in problems:
            print(f"[mobile-bank] 错误: {p}", file=sys.stderr)
        return 1

    before = sum(r.src_size for r in records)
    after = sum(r.new_size for r in records)
    if before - after < MIN_SAVING_BYTES:
        print(
            f"[mobile-bank] 错误: 仅节省 {mb(before - after)}，低于门槛 {mb(MIN_SAVING_BYTES)}；请确认 Mobile bank 已重新编出。",
            file=sys.stderr,
        )
        return 1

    os.makedirs(BACKUP_DIR, exist_ok=True)
    try:
        for r in records:
            shutil.copy2(r.src, os.path.join(BACKUP_DIR, r.bank + ".orig"))
            if r.dest and r.dest_sha:
                shutil.copy2(r.dest, os.path.join(BACKUP_DIR, r.bank + ".dest"))
        save_state(records)
    except OSError as exc:
        print(f"[mobile-bank] 备份失败: {exc}", file=sys.stderr)
        if os.path.exists(STATE_FILE):
            restore_from_state(load_state() or {})
        return 1

    try:
        for r in records:
            new = os.path.join(MOBILE_BUILD, r.bank)
            shutil.copy2(new, r.src)
            if r.dest:
                shutil.copy2(new, r.dest)
            if r.sidecar:
                with open(r.sidecar, "w", encoding="utf-8", newline="\n") as fh:
                    fh.write(md5_text(r.new_md5, r.new_md5))
    except OSError as exc:
        print(f"[mobile-bank] 写入失败: {exc} —— 立即还原", file=sys.stderr)
        restore_from_state(load_state() or {})
        return 1

    bad: list[str] = []
    for r in records:
        if sha256_file(r.src) != r.new_sha:
            bad.append(f"{r.bank}: 源文件写后 sha256 不符")
        if r.dest and sha256_file(r.dest) != r.new_sha:
            bad.append(f"{r.bank}: 导入缓存写后 sha256 不符")
    if bad:
        for b in bad:
            print(f"[mobile-bank] 校验失败: {b}", file=sys.stderr)
        restore_from_state(load_state() or {})
        return 1

    print(
        f"[mobile-bank] Mobile 压缩 bank 已就位: {mb(before)} -> {mb(after)} "
        f"（节省 {mb(before - after)}）"
    )
    return 0


def cmd_end(_args: Any) -> int:
    if skipped():
        print(f"[mobile-bank] 跳过（{SKIP_ENV}=1）")
        return 0
    state = load_state()
    if not state:
        print("[mobile-bank] 没有待还原的状态")
        return 0
    return restore_from_state(state)


def cmd_restore(_args: Any) -> int:
    state = load_state()
    if not state:
        print("[mobile-bank] 没有待还原的状态")
        return 0
    return restore_from_state(state)


def cmd_status(_args: Any) -> int:
    state = load_state()
    if not state:
        print("[mobile-bank] 空闲：工程内为 Desktop 原版 bank")
    else:
        print(f"[mobile-bank] 处于 Mobile 导出中间态（创建于 {state.get('created_at')}）")
    for bank in ALL_BANKS:
        src = os.path.join(BANK_SRC, bank)
        if not os.path.exists(src):
            print(f"  {bank:<24} 缺失")
            continue
        size = os.path.getsize(src)
        tag = "Mobile" if state and any(
            r["bank"] == bank and size == r["new_size"] for r in state["records"]
        ) else "Desktop"
        print(f"  {bank:<24} {mb(size):>10}  [{tag}]")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Android / Mobile 导出专用的 FMOD bank 构建期替换工具")
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("plan", help="预演体积变化（不改文件）").set_defaults(func=cmd_plan)
    sub.add_parser("begin", help="备份 Desktop bank 并切到 Mobile 压缩版").set_defaults(func=cmd_begin)
    sub.add_parser("end", help="无损还原 Desktop 原版 bank").set_defaults(func=cmd_end)
    sub.add_parser("restore", help="强制从备份还原 Desktop bank").set_defaults(func=cmd_restore)
    sub.add_parser("status", help="查看当前工程 bank 状态").set_defaults(func=cmd_status)
    args = parser.parse_args()
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
