#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""sync_bank_imports.py —— 补齐 `assets/audio/banks/Desktop/*.bank` 的 Godot 导入缓存。

为什么需要它
------------
`.bank` 的导入器 `godot.fmod.bank` 由 FmodGodot 这个纯 GDExtension 提供，没有
`plugin.cfg`。没有 EditorPlugin 就不会在扫描时**自动**给新文件生成 `.import`，
所以新拆出来的 `Music_<era>.bank` 即使扩展已注册也不会被导入（实测：连跑两遍
`godot --headless --import` 仍然只有旧的 4 个）。

好消息是这个导入器只做逐字节拷贝，规则完全可推：
    dest 文件名 = "<源文件名>-" + md5("res://<相对路径>") + ".bank"
    .md5 边车   = source_md5 / dest_md5 都是源文件 md5
（已用现有的 Master/UI/Music 三个 bank 反推验证过。）

于是这里按同一规则把缺失的 `.import`、`.godot/imported/*.bank`、`.md5` 一并生成，
让新版 bank 与旧版在 Godot 眼里没有任何区别。已有的 `.import` 一律不覆盖。

用法
----
    python tools\\audio\\sync_bank_imports.py            # 补齐缺失项
    python tools\\audio\\sync_bank_imports.py --check    # 只报告
"""

from __future__ import annotations

import argparse
import hashlib
import os
import shutil
import sys
import uuid

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PROJECT = os.path.join(REPO, "Project", "project-keynes")
BANK_SRC = os.path.join(PROJECT, "assets", "audio", "banks", "Desktop")
IMPORTED = os.path.join(PROJECT, ".godot", "imported")
UID_NS = uuid.UUID("3f6a1d92-8c47-4e51-b2d9-7a0c5e4f1b83")

IMPORT_TMPL = """[remap]

importer="godot.fmod.bank"
type="FmodBank"
uid="uid://{uid}"
path="res://.godot/imported/{dest}"
{deps}
[params]


"""


def md5_hex(text: str) -> str:
    return hashlib.md5(text.encode("utf-8")).hexdigest()


def file_md5(path: str) -> str:
    h = hashlib.md5()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def make_uid(res_path: str) -> str:
    # Godot 的 uid:// 是 base32（字母表 0-9a-v）。这里只需要"唯一且稳定"，
    # 用 uuid5 取低 64 位转成同样字母表即可，格式合法、不会让引擎报错。
    raw = uuid.uuid5(UID_NS, res_path).int & 0xFFFFFFFFFFFFFFFF
    alphabet = "0123456789abcdefghijklmnopqrstuv"
    out = []
    while raw:
        raw, rem = divmod(raw, 32)
        out.append(alphabet[rem])
    return "".join(reversed(out)) or "0"


def sync(bank: str, *, check_only: bool, platform: str = "Desktop") -> str:
    src = os.path.join(PROJECT, "assets", "audio", "banks", platform, bank)
    if not os.path.exists(src):
        return "missing"
    res_path = f"res://assets/audio/banks/{platform}/{bank}"
    h = md5_hex(res_path)
    dest_name = f"{bank}-{h}.bank"
    dest = os.path.join(IMPORTED, dest_name)
    imp = src + ".import"
    sidecar = os.path.join(IMPORTED, f"{bank}-{h}.md5")

    source_md5 = file_md5(src)
    if os.path.exists(imp) and os.path.exists(dest) and file_md5(dest) == source_md5 and os.path.exists(sidecar):
        return "ok"

    if check_only:
        return "needs-sync"

    if not os.path.exists(imp):
        with open(imp, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(IMPORT_TMPL.format(
                uid=make_uid(res_path),
                dest=dest_name,
                deps='\n[deps]\n\nsource_file="%s"\ndest_files=["res://.godot/imported/%s"]\n'
                     % (res_path, dest_name),
            ))
    os.makedirs(IMPORTED, exist_ok=True)
    if not os.path.exists(dest) or file_md5(dest) != source_md5:
        shutil.copyfile(src, dest)
    with open(sidecar, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(f'source_md5="{source_md5}"\ndest_md5="{source_md5}"\n')
    return "written"


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="补齐 bank 的 Godot 导入缓存")
    ap.add_argument("--check", action="store_true", help="只报告，不写盘")
    ap.add_argument("--from-build", action="store_true", help="从本地 Audio/ProjectKeynes/Build 同步 Desktop 和 Mobile（先通过 Release 或 FMOD 补齐）")
    args = ap.parse_args(argv)

    if args.from_build:
        from_build = os.path.join(REPO, "Audio", "ProjectKeynes", "Build")
        expected = {"Master.bank", "Master.strings.bank", "Music.bank", "UI.bank"} | {
            f"Music_{era}.bank" for era in ("stone", "agrarian", "kingdom", "empire",
                "exploration", "enlightenment", "steam", "electric", "atomic", "information", "intelligence")}
        for platform in ("Desktop", "Mobile"):
            source = os.path.join(from_build, platform)
            if not os.path.isdir(source) or set(f for f in os.listdir(source) if f.endswith(".bank")) != expected:
                print(
                    f"[bankimport] missing/incomplete {platform} banks: {source}\n"
                    f"[bankimport] restore from GitHub Release via: "
                    f"python tools/audio/soundbank_release.py fetch --tag <release-tag> --sync\n"
                    f"[bankimport] or rebuild locally via: scripts/Build-FMOD-Banks.cmd",
                    file=sys.stderr,
                )
                return 1
            for bank in sorted(expected):
                with open(os.path.join(source, bank), "rb") as fh:
                    if fh.read(4) != b"RIFF":
                        print(f"[bankimport] invalid/LFS pointer: {platform}/{bank}", file=sys.stderr)
                        return 1
        for platform in ("Desktop", "Mobile"):
            target = os.path.join(PROJECT, "assets", "audio", "banks", platform)
            if not args.check:
                os.makedirs(target, exist_ok=True)
            for bank in sorted(expected):
                source = os.path.join(from_build, platform, bank)
                dest = os.path.join(target, bank)
                if not os.path.exists(dest) or file_md5(dest) != file_md5(source):
                    if args.check:
                        print(f"[bankimport] stale {platform}/{bank}")
                        return 1
                    shutil.copyfile(source, dest)
                # Desktop banks are imported by FmodGodot; Mobile bank paths
                # are shipped directly by its exporter and only need byte sync.
                if platform == "Desktop":
                    state = sync(bank, check_only=args.check, platform=platform)
                    if args.check and state != "ok":
                        print(f"[bankimport] stale import {platform}/{bank}")
                        return 1
        print("[bankimport] Desktop/Mobile 30 bank files synchronized")
        return 0

    if not os.path.isdir(BANK_SRC):
        print(f"找不到 bank 目录: {BANK_SRC}", file=sys.stderr)
        return 1

    banks = sorted(f for f in os.listdir(BANK_SRC) if f.endswith(".bank"))
    pending = 0
    for bank in banks:
        state = sync(bank, check_only=args.check)
        if state in ("needs-sync", "missing"):
            pending += 1
        print(f"[bankimport] {bank:<24} {state}")
    if args.check:
        print(f"[bankimport] {pending} 个待补齐")
        return 1 if pending else 0
    print(f"[bankimport] 完成（共 {len(banks)} 个 bank）")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
