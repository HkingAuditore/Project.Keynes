#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""web_tex_downgrade.py —— Web 导出专用的纹理降规格（构建期临时改，事后必恢复）。

问题
----
Web pck 里 `.ctex` 占 154.6 MB：**全部** 2D 纹理都是 `compress/mode=0`（无损 WebP），
一张 1254² 的手绘 UI 图单独就有 2.5 MB。gzip 对此无能为力（实测只有 0.45%），
所以只能降内容规格；桌面端必须一个字节都不变。

方案
----
Godot 4 的 `.import` 没有"按平台"的参数段（见报告 §2 的证据），所以走
**构建期重导入**：

    begin  : 备份 .import -> 按策略改 [params] -> `godot --headless --import`
    export : 原样跑原有导出（此时 .godot/imported/ 里是 web 规格的 ctex）
    end    : 还原 .import -> 再 `--import` 一次，把本机缓存恢复成桌面规格

`end` 必须在成功和失败两条路径上都被调用（scripts/Build-Web.cmd 的 `:fail` 里也要有）。
如果构建进程被 Ctrl-C 杀掉，`begin` 会在下次运行时发现残留状态并**先自动还原**
（self-healing）；也可以手动 `python tools\\web_tex_downgrade.py restore`。

安全阀
------
    PK_WEB_SKIP_TEXTURE_DOWNGRADE=1   begin/end 都是 no-op（exit 0）
    任何一步失败：立刻还原 .import 并 exit 1（绝不留下半改状态）
    还原后校验 sha256 与备份一致，并校验 ctex 体积回到 before 值

用法
----
    python tools\\web_tex_downgrade.py plan              # 只看策略命中，不动磁盘
    python tools\\web_tex_downgrade.py begin --godot <exe>
    python tools\\web_tex_downgrade.py end   --godot <exe>
    python tools\\web_tex_downgrade.py restore --godot <exe>
    python tools\\web_tex_downgrade.py status
"""

from __future__ import annotations

import argparse
import fnmatch
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from typing import Any

# --------------------------------------------------------------------------
# 策略
# --------------------------------------------------------------------------
# 依据：tools/pck_audit.py 的实测 Top 表（见 tmp/next/web_texture_downgrade_IMPL.md）。
#   实测：所有 2D 纹理 mode=0（无损 WebP），1254^2 手绘图 2.5 MB、1536^2 图 2.9 MB。
#   所以主要杠杆不是降分辨率，而是把无损换成 lossy WebP：
#   同一张图 q=0.68~0.72 大约剩 1/8~1/12 字节，1080p（预设已把 devicePixelRatio
#   固定成 1）下基本看不出来。
#
# 规则按 glob 匹配源资源 res:// 路径，**后面的规则覆盖前面的**。
#
# keys：
#   "compress/mode"          0=Lossless 1=Lossy 2=VRAM 3=VRAM-uncompressed 4=BasisU
#   "compress/lossy_quality" 仅 mode=1 生效（WebP 质量）
#   "process/size_limit"     0=原尺寸；>0 按最长边缩到该值
#   "mipmaps/generate"       数组/3D 用途要保留，UI 图本来是 false 就别开
DEFAULT_2D_QUALITY = "0.18"
RULES: list[tuple[str, dict[str, str], int]] = [
    # 默认 WebP 压缩。普通 2D 的质量由 policy_for 统一设置。
    ("res://assets/**", {"compress/mode": "1", "compress/lossy_quality": "0.55"}, 0),

    # 2D 数组纹理（地面覆盖 / 树冠，按 sprite 采样）。法线一旦出块状伪影会毁掉受光，
    # 近景地图精灵保持高压缩质量（q=0.90），mipmaps 保留（远处 minify 靠它）。
    # 注意：已经是 s3tc+etc2 双套的 albedo 数组会被 is_vram_variant() 挡掉，不改 mode。
    ("res://assets/textures/resource_art/**",
     {"compress/mode": "1", "compress/lossy_quality": "0.90"}, 0),

    # 法线：质量档不能低于 0.90（强损会在受光上出带状脏影，得不偿失）。
    # 这两条必须排在 resource_art/** 之后才生效。
    ("res://assets/textures/resource_art/cover_normal.png",
     {"compress/mode": "1", "compress/lossy_quality": "0.90"}, 0),
    ("res://assets/textures/resource_art/crown_normal.png",
     {"compress/mode": "1", "compress/lossy_quality": "0.92"}, 0),

    # 天气层小图（雨滴/雪花，只有 alpha 信息）：动 mode 省不了几 KB 还可能糊边
    ("res://assets/textures/weather/**", {}, 0),
    ("res://textures/weather/**", {}, 0),

    # 贸易车辆等地图 vfx 精灵图集：近景放大可见，给高画质档（单图体积很小）
    ("res://assets/vfx/**", {"compress/mode": "1", "compress/lossy_quality": "0.90"}, 0),
]

# Web 2D 最长边上限，首条匹配的规则生效。图集和九切片沿用桌面逻辑尺寸。
WEB_2D_SIZE_LIMITS = [
    ("res://assets/icons/paper/*", 512),
    ("res://assets/icons/era/*", 128),
    ("res://assets/military/*", 1024),
    ("res://assets/ui/annual_chronicle/chronicle_chapter_emblems.png", 512),
    ("res://assets/ui/annual_chronicle/chronicle_pencil_badge.png", 512),
    ("res://assets/ui/annual_chronicle/annual_seal.png", 384),
    ("res://assets/ui/annual_chronicle/*", 768),
    ("res://assets/ui/ideology_*/*", 512),
    ("res://assets/ui/tabletop/desk.webp", 896),
    ("res://assets/ui/tabletop/harbour.webp", 896),
    ("res://assets/ui/tabletop/*", 512),
    ("res://assets/ui/menu_atlas_v1/*", 640),
    ("res://assets/ui/family_workspace/*", 512),
    ("res://assets/ui/dossier_shell/*", 512),
    ("res://assets/ui/country_status/*", 192),
    ("res://assets/vfx/*", 512),
]

# 明确不动的路径。命中即跳过并给出理由。
KEEP: list[tuple[str, str]] = [
    ("res://assets/fonts/**", "字体：子集化由 Build-Web 另一条钩子负责，这里不碰"),
    ("res://assets/textures/loading_prebaked_v1/**",
     "预烘焙 .res 由 export_presets 的 exclude_filter 处理（见报告 §5）"),
    ("res://assets/textures/terrain_materials/**", "Web 预设排除原图，运行时读预烘焙材质"),
    ("res://assets/textures/terrain_micro_data.png", "着色器读取 RGBA 数据通道"),
    ("res://assets/textures/resource_art/source/**", "原图源，游戏不直接引用"),
    ("res://**.svg", "矢量图标：光栅化后是锐利线稿，lossy 反而出振铃，且单文件 < 2 KB"),
]

# 给小型资源保留原导入格式，纹理数组沿用既有门槛。
MIN_2D_BYTES = 16 * 1024
MIN_ARRAY_BYTES = 128 * 1024

# ---- 预烘焙材质 .res（默认保留 1024 / 512 原尺寸，仅在显式开启时缩小）------
# PC-Web 中/高画质使用 material_1024_*.res，低画质与移动浏览器使用 material_512_*.res。
# 默认不再把 material_512_* 重烘焙降到 256²，避免地面近景糊成色块；
# 如需极限压缩包体，可显式设 PK_WEB_SHRINK_TERRAIN_MATERIALS=1 恢复 512->256 stub。
RES_STUB_CANDIDATES = [
    f"assets/textures/loading_prebaked_v1/material_512_{i}.res" for i in range(4)
]
# Web 中/高画质实际读的是 material_1024_*（21.3 MB）。默认原样保留；要临时降采样时设
# PK_WEB_TERRAIN_STUB_1024=<目标边长，如 256>：文件内容在导出期被缩小、文件名不变，
# 导出后由同一套备份/还原逻辑恢复原值。源 PNG 与本目录的 1024 那套不做永久修改。
RES_STUB_1024_CANDIDATES = [
    f"assets/textures/loading_prebaked_v1/material_1024_{i}.res" for i in range(4)
]
RES_STUB_TARGETS: list[str] = []
RES_STUB_SCRIPT = "res://tools/web_tex_stub_loading_materials.gd"


def terrain_stub_1024_size() -> str:
    raw = os.environ.get("PK_WEB_TERRAIN_STUB_1024", "").strip()
    return raw if raw.isdigit() else ""


def active_res_stub_targets() -> list[str]:
    targets = list(RES_STUB_TARGETS)
    if os.environ.get("PK_WEB_SHRINK_TERRAIN_MATERIALS") == "1":
        targets += RES_STUB_CANDIDATES
    if terrain_stub_1024_size():
        targets += RES_STUB_1024_CANDIDATES
    return targets


def active_res_stub_sizes() -> str:
    sizes: list[str] = []
    if os.environ.get("PK_WEB_SHRINK_TERRAIN_MATERIALS") == "1":
        sizes.append("512")
    if terrain_stub_1024_size():
        sizes.append("1024")
    return ",".join(sizes) if sizes else "512"

# ---- 源图分辨率上限（web-only，仅"单张整图"）--------------------------------
# 只允许**单张整图**：图集（AtlasTexture）缩小后 .tres 里的 region 会整体错位。
# `assets/icons/paper/*.png` 是 1254^2 图集，region 实测约 197x178（已经小于 256），
# 所以那里的图集一律**不缩**，只降 lossy 质量（规则见 RULES 的 assets/icons/**）。
# `assets/icons/era/era_*.png` 是 1254^2 单张整图，`scripts/ui/components/era_indicator.gd`
# 直接 load()，显示面 UITokens.ERA_BADGE_SIZE = 220 px，缩到 256 完全够。
MAX_DIM_RULES: list[tuple[str, int]] = [
    # [2026-11-01 定案] era 徽章（1254² -> 256²）已由用户认可，作为**永久降采样**留在
    # 仓库里（源 PNG 就是 256² 了），不再进 web-only 的构建期缩放/还原流程。
    # 这里留空表 + 机制，将来要临时缩别的"整图"资源时再填。
]

# ---- 按倍率缩放（web-only，单张整图）---------------------------------------
# Web 的地表覆盖、树冠和动物图集默认缩至原图边长的 1/4；车船图集保持原尺寸。
# 设置 PK_WEB_RESOURCE_ART_SCALE=1 可恢复 Web 的原图尺寸。
RESOURCE_ART_SCALE = 0.25
SCALE_RULES: list[tuple[str, str, float]] = [
    ("assets/textures/resource_art/cover_albedo.png", "PK_WEB_RESOURCE_ART_SCALE", RESOURCE_ART_SCALE),
    ("assets/textures/resource_art/cover_normal.png", "PK_WEB_RESOURCE_ART_SCALE", RESOURCE_ART_SCALE),
    ("assets/textures/resource_art/crown_atlas.png", "PK_WEB_RESOURCE_ART_SCALE", RESOURCE_ART_SCALE),
    ("assets/textures/resource_art/crown_normal.png", "PK_WEB_RESOURCE_ART_SCALE", RESOURCE_ART_SCALE),
    ("assets/textures/resource_art/fauna_atlas.png", "PK_WEB_RESOURCE_ART_SCALE", RESOURCE_ART_SCALE),
    ("assets/vfx/trade/vehicles_topdown_v2.png", "PK_WEB_TRADE_VEHICLE_SCALE", 1.0),
]

# 平铺采样的贴图：缩小时必须用环绕卷积，否则左右/上下边不再连续（tiling seam 翻倍，
# 肉眼就是地图上的格线）。cover_* 是 16 层无缝地表覆盖层；crown/fauna 是精灵图集，
# 不按 tile 采样，用普通 resize。
TILED_PATTERNS: list[str] = [
    "assets/textures/resource_art/cover_*.png",
]

# 只处理这些 importer 的 .import（其余 font_data/script 一律不碰）
TARGET_IMPORTERS = {"texture", "2d_array_texture"}

STATE_DIRNAME = "web_tex_downgrade"


# --------------------------------------------------------------------------
# .import 读写
# --------------------------------------------------------------------------
SECTION_RE = re.compile(r"^\[([^\]]+)\]\s*$")


@dataclass
class ImportFile:
    res_path: str
    abspath: str
    importer: str = ""
    params: dict[str, str] = field(default_factory=dict)
    dests: list[str] = field(default_factory=list)
    raw: bytes = b""

    @classmethod
    def load(cls, res_path: str, abspath: str) -> "ImportFile":
        with open(abspath, "rb") as fh:
            raw = fh.read()
        text = raw.decode("utf-8", "surrogateescape")
        importer = ""
        params: dict[str, str] = {}
        dests: list[str] = []
        section = ""
        for line in text.splitlines():
            s = line.strip()
            m = SECTION_RE.match(s)
            if m:
                section = m.group(1)
                continue
            if section == "remap" and s.startswith("importer="):
                importer = s.split("=", 1)[1].strip().strip('"')
            elif section == "remap" and s.startswith("path") and "=" in s:
                v = s.split("=", 1)[1].strip().strip('"')
                if v.startswith("res://"):
                    dests.append(v)
            elif section == "deps" and s.startswith("dest_files="):
                body = s.split("=", 1)[1].strip().strip("[]")
                for part in body.split(","):
                    part = part.strip().strip('"')
                    if part.startswith("res://"):
                        dests.append(part)
            elif section == "params" and "=" in s:
                k, v = s.split("=", 1)
                params[k.strip()] = v.strip().strip('"')
        seen: set[str] = set()
        dests = [d for d in dests if not (d in seen or seen.add(d))]
        return cls(res_path, abspath, importer, params, dests, raw)

    def patched(self, changes: dict[str, str], removals: tuple[str, ...] = ()) -> bytes:
        """只改 [params] 里指定的键，其余字节原样保留（行尾/顺序/其它键都不动）。

        removals 里的键会被整行删掉（还原一个"原本不存在"的键时用）。
        """
        if not changes and not removals:
            return self.raw
        text = self.raw.decode("utf-8", "surrogateescape")
        nl = "\r\n" if "\r\n" in text else "\n"
        lines = text.split(nl)
        out: list[str] = []
        section = ""
        params_at = -1
        set_keys: set[str] = set()
        for line in lines:
            s = line.strip()
            m = SECTION_RE.match(s)
            if m:
                section = m.group(1)
                if section == "params":
                    params_at = len(out)
                out.append(line)
                continue
            if section == "params" and "=" in s:
                key = s.split("=", 1)[0].strip()
                if key in removals:
                    continue
                if key in changes:
                    out.append(f"{key}={changes[key]}")
                    set_keys.add(key)
                    continue
            out.append(line)
        missing = [k for k in changes if k not in set_keys]
        if missing:
            if params_at < 0:
                raise RuntimeError(f"{self.res_path}: .import 里没有 [params] 段")
            insert_at = len(out)
            for i in range(params_at + 1, len(out)):
                if SECTION_RE.match(out[i].strip()):
                    insert_at = i
                    break
            for off, key in enumerate(missing):
                out.insert(insert_at + off, f"{key}={changes[key]}")
        return nl.join(out).encode("utf-8", "surrogateescape")


# --------------------------------------------------------------------------
# 策略求值
# --------------------------------------------------------------------------
def is_vram_variant(imp: ImportFile) -> bool:
    """`.import` 已经有 path.s3tc / path.etc2 -> 该资源带 VRAM 变体。

    这种资源不能改 compress/mode：改完 [remap] 里的 path.s3tc / path.etc2 会指向
    不再生成的产物，运行时 "Can't open file"。收益也不值得——这类图已经是
    0.5 B/px 的块压缩，唯一能降的是分辨率。
    """
    for d in imp.dests:
        name = os.path.basename(d).lower()
        if ".s3tc." in name or ".etc2." in name or ".astc." in name or ".bptc." in name:
            return True
    return False


# ---- 布局输入豁免（web-only，2026-12-09）-------------------------------------
# 图集（AtlasTexture.region）与九宫格的像素边距都是**布局输入**：源图一缩，
# .tres/.tscn 里写死的 region / margin 仍按原坐标取像素，图标就裁错格。
# 11-11 的警告被 11-28 的 61234b79b 删掉后，WEB_2D_SIZE_LIMITS 又把 icons/paper
# 这类图集压回 512 —— 结果是写死的 region 全部错位。
# 这里在构建期扫一遍 .tres/.tscn，凡是「被 region / 九宫格边距引用」的贴图一律
# 不缩分辨率（lossy 质量照压），不改任何源码、也不需要导出后还原。
LAYOUT_INPUT_TEXTURES: set[str] = set()

_MARGIN_RE = re.compile(
    r"(?:texture_margin|patch_margin)_(?:left|top|right|bottom)\s*=\s*([0-9.]+)")


def _ext_resource_paths(text: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for line in text.splitlines():
        if not line.startswith("[ext_resource"):
            continue
        m_path = re.search(r'path="(res://[^"]+)"', line)
        m_id = re.search(r'id="([^"]+)"', line)
        if m_path and m_id:
            out[m_id.group(1)] = m_path.group(1)
    return out


def collect_layout_input_textures(project: str) -> set[str]:
    """返回「布局输入」贴图的 res:// 集合（构建期扫描，不写回仓库）。"""
    found: set[str] = set()
    for root, dirs, files in os.walk(project):
        dirs[:] = [d for d in dirs if d not in (".godot", "android", ".git")]
        for name in files:
            if not name.endswith((".tres", ".tscn")):
                continue
            try:
                with open(os.path.join(root, name), "r", encoding="utf-8",
                          errors="replace") as fh:
                    text = fh.read()
            except OSError:
                continue
            ids = _ext_resource_paths(text)
            if 'type="AtlasTexture"' in text:
                for m in re.finditer(r'atlas\s*=\s*ExtResource\("([^"]+)"\)', text):
                    res = ids.get(m.group(1))
                    if res:
                        found.add(res)
            if 'type="StyleBoxTexture"' in text:
                if any(float(v) > 0.0 for v in _MARGIN_RE.findall(text)):
                    for m in re.finditer(r'texture\s*=\s*ExtResource\("([^"]+)"\)', text):
                        res = ids.get(m.group(1))
                        if res:
                            found.add(res)
            if 'type="NinePatchRect"' in text:
                for block in re.split(r"\n(?=\[node )", text):
                    if 'type="NinePatchRect"' not in block:
                        continue
                    if not any(float(v) > 0.0 for v in _MARGIN_RE.findall(block)):
                        continue
                    m = re.search(r'texture\s*=\s*ExtResource\("([^"]+)"\)', block)
                    if not m:
                        continue
                    res = ids.get(m.group(1))
                    if res:
                        found.add(res)
    print(f"[tex] 布局输入豁免 {len(found)} 张（图集 region / 九宫格边距），保持原分辨率")
    return found


# ---- B 方案：布局输入按比例改写（web-only，2026-12-09）----------------------
# 图集/九宫格的 region 与像素边距是**布局输入**：源图缩到 512，region 仍按 1254 的
# 原坐标取像素就会裁错格（12-07 那版 520 个 region 全错）。这里在导出前把 region、
# AtlasTexture.margin、texture_margin_*、patch_margin_* 按同一比例缩放，导出后按字节
# 还原并逐个 sha256 校验 —— 两套压缩格式都保留，pck 回到 84 MB 量级。
# 想退回"图集不缩分辨率"（C 方案）：设 PK_WEB_KEEP_LAYOUT_RESOLUTION=1。
KEEP_LAYOUT_RESOLUTION = os.environ.get("PK_WEB_KEEP_LAYOUT_RESOLUTION") == "1"
SCENE_BACKUP_DIRNAME = "scene_backup"

_REGION_LINE_RE = re.compile(
    r'^(?P<indent>[ \t]*)region[ \t]*=[ \t]*Rect2\([ \t]*(?P<x>-?[\d.]+)[ \t]*,[ \t]*'
    r'(?P<y>-?[\d.]+)[ \t]*,[ \t]*(?P<w>-?[\d.]+)[ \t]*,[ \t]*(?P<h>-?[\d.]+)[ \t]*\)[ \t]*(?P<cr>\r?)$',
    re.M)
_ATLAS_MARGIN_RE = re.compile(
    r'^(?P<indent>[ \t]*)margin[ \t]*=[ \t]*Rect2\([ \t]*(?P<x>-?[\d.]+)[ \t]*,[ \t]*'
    r'(?P<y>-?[\d.]+)[ \t]*,[ \t]*(?P<w>-?[\d.]+)[ \t]*,[ \t]*(?P<h>-?[\d.]+)[ \t]*\)[ \t]*(?P<cr>\r?)$',
    re.M)
_PIXEL_MARGIN_RE = re.compile(
    r'^(?P<indent>[ \t]*)(?P<key>(?:texture_margin|patch_margin)_(?:left|top|right|bottom))'
    r'[ \t]*=[ \t]*(?P<value>-?[\d.]+)[ \t]*(?P<cr>\r?)$', re.M)


def _png_pixel_size(path: str) -> tuple[int, int] | None:
    try:
        with open(path, "rb") as fh:
            head = fh.read(33)
    except OSError:
        return None
    if len(head) < 33 or head[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    width = int.from_bytes(head[16:20], "big")
    height = int.from_bytes(head[20:24], "big")
    if width <= 0 or height <= 0:
        return None
    return width, height


def _scaled_rect(m: re.Match[str], scale: float, ints: bool = True) -> str:
    indent = m.group("indent")
    x = float(m.group("x")) * scale
    y = float(m.group("y")) * scale
    w = float(m.group("w")) * scale
    h = float(m.group("h")) * scale
    cr = m.groupdict().get("cr") or ""
    if ints:
        return (f"{indent}region = Rect2({int(round(x))}, {int(round(y))}, "
                f"{max(1, int(round(w)))}, {max(1, int(round(h)))}){cr}")
    return (f"{indent}margin = Rect2({int(round(x))}, {int(round(y))}, "
            f"{max(0, int(round(w)))}, {max(0, int(round(h)))}){cr}")


def plan_scene_scale(project: str, scale_by_res: dict[str, float]) -> dict[str, str]:
    """返回 {文件绝对路径: 新全文}；只包含真正需要改的文件。

    .tres 的类型写在 [gd_resource] 头上、属性在 [resource] 块里，所以按文件级类型判定；
    .tscn 的图集/九宫格是 [sub_resource]/[node] 块，属性就在块内，按块判定。
    """
    if not scale_by_res:
        return {}
    changed: dict[str, str] = {}
    for root, dirs, files in os.walk(project):
        dirs[:] = [d for d in dirs if d not in (".godot", "android", ".git")]
        for name in files:
            if not name.endswith((".tres", ".tscn")):
                continue
            path = os.path.join(root, name)
            try:
                with open(path, "rb") as fh:
                    raw = fh.read()
            except OSError:
                continue
            text = raw.decode("utf-8", "surrogateescape")
            if "AtlasTexture" not in text and "StyleBoxTexture" not in text \
                    and "NinePatchRect" not in text:
                continue
            ids = _ext_resource_paths(text)
            new = text
            if name.endswith(".tres"):
                m_type = re.search(r'(?m)^\[gd_resource[^\]]*type="([^"]+)"', text)
                rtype = m_type.group(1) if m_type else ""
                if rtype == "AtlasTexture":
                    m_atlas = re.search(r'atlas\s*=\s*ExtResource\("([^"]+)"\)', text)
                    res = ids.get(m_atlas.group(1)) if m_atlas else None
                    scale = scale_by_res.get(res or "", 0.0)
                    if scale:
                        new = _REGION_LINE_RE.sub(lambda m: _scaled_rect(m, scale), new)
                        new = _ATLAS_MARGIN_RE.sub(
                            lambda m: _scaled_rect(m, scale, ints=False), new)
                elif rtype == "StyleBoxTexture":
                    m_tex = re.search(r'texture\s*=\s*ExtResource\("([^"]+)"\)', text)
                    res = ids.get(m_tex.group(1)) if m_tex else None
                    scale = scale_by_res.get(res or "", 0.0)
                    if scale:
                        new = _PIXEL_MARGIN_RE.sub(
                            lambda m: (f"{m.group('indent')}{m.group('key')} = "
                                       f"{float(m.group('value')) * scale:.3f}"
                                       f"{m.groupdict().get('cr') or ''}"), new)
            else:
                parts = re.split(r"(?m)^(?=\[)", text)
                touched = False
                for i, part in enumerate(parts):
                    head = part.split("\n", 1)[0]
                    if 'type="AtlasTexture"' in head:
                        m_atlas = re.search(r'atlas\s*=\s*ExtResource\("([^"]+)"\)', part)
                        res = ids.get(m_atlas.group(1)) if m_atlas else None
                        scale = scale_by_res.get(res or "", 0.0)
                        if not scale:
                            continue
                        piece = _REGION_LINE_RE.sub(lambda m: _scaled_rect(m, scale), part)
                        piece = _ATLAS_MARGIN_RE.sub(
                            lambda m: _scaled_rect(m, scale, ints=False), piece)
                        if piece != part:
                            parts[i] = piece
                            touched = True
                    elif 'type="NinePatchRect"' in head:
                        m_tex = re.search(r'texture\s*=\s*ExtResource\("([^"]+)"\)', part)
                        res = ids.get(m_tex.group(1)) if m_tex else None
                        scale = scale_by_res.get(res or "", 0.0)
                        if not scale:
                            continue
                        piece = _PIXEL_MARGIN_RE.sub(
                            lambda m: (f"{m.group('indent')}{m.group('key')} = "
                                       f"{max(0, int(round(float(m.group('value')) * scale)))}"
                                       f"{m.groupdict().get('cr') or ''}"),
                            part)
                        if piece != part:
                            parts[i] = piece
                            touched = True
                if touched:
                    new = "".join(parts)
            if new != text:
                changed[path] = new
    return changed

def apply_scene_scale(project: str, changed: dict[str, str], backup_root: str) -> list[dict[str, Any]]:
    """备份原文 -> 写入改写后的全文；返回可供 cmd_end 还原的清单。"""
    entries: list[dict[str, Any]] = []
    if not changed:
        return entries
    os.makedirs(backup_root, exist_ok=True)
    for i, path in enumerate(sorted(changed)):
        rel = os.path.relpath(path, project).replace("\\", "/").replace("/", "__")
        dst = os.path.join(backup_root, f"{i:04d}__{rel}")
        shutil.copy2(path, dst)
        sha_before = sha256_file(path)
        if sha256_file(dst) != sha_before:
            raise RuntimeError(f"场景文件备份校验失败: {path}")
        with open(path, "wb") as fh:
            fh.write(changed[path].encode("utf-8", "surrogateescape"))
        entries.append({
            "abspath": path,
            "rel": rel,
            "backup": dst,
            "sha_before": sha_before,
            "sha_after": sha256_file(path),
        })
    return entries


def restore_scene_files(entries: list[dict[str, Any]]) -> None:
    """把 region/margin 改写的文件按字节还原，并逐个 sha256 校验。"""
    for e in entries:
        backup = e.get("backup", "")
        path = e["abspath"]
        expected = e.get("sha_before", "")
        if not backup or not os.path.exists(backup):
            raise RuntimeError(f"缺少场景备份，拒绝继续（状态未知）: {path}")
        if not expected or sha256_file(backup) != expected:
            raise RuntimeError(f"场景备份自身不完整/已损坏，拒绝写回: {backup}")
        if not os.path.isfile(path) or sha256_file(path) != expected:
            _restore_import_bytes(backup, path)
        got = sha256_file(path)
        if got != expected:
            raise RuntimeError(
                "场景文件还原后 sha256 不匹配:\n"
                f"  file     = {path}\n  expected = {expected}\n  got      = {got}")
    if entries:
        print(f"[tex] 已整文件还原 {len(entries)} 个 .tres/.tscn（region/边距，sha256 校验过）")


def policy_for(res_path: str, params: dict[str, str], importer: str,
               imp: ImportFile | None = None, current_bytes: int = -1) -> tuple[dict[str, str], str]:
    """返回 (要改的参数, 说明)。说明里写清命中/跳过原因，供 plan 与报告引用。"""
    for pat, reason in KEEP:
        if fnmatch.fnmatch(res_path, pat):
            return {}, reason
    if importer not in TARGET_IMPORTERS:
        return {}, f"importer={importer or '?'} 不在目标列表"

    resolved: dict[str, str] = {}
    rule_name = ""
    min_bytes = 0
    for pat, kv, floor in RULES:
        if fnmatch.fnmatch(res_path, pat):
            if kv:
                resolved.update(kv)
                rule_name = pat
                min_bytes = max(min_bytes, floor)
            else:
                return {}, f"规则 {pat} 明确不动"

    if not resolved:
        return {}, "无规则命中"

    size_limit = 0
    if importer == "texture":
        if KEEP_LAYOUT_RESOLUTION and res_path in LAYOUT_INPUT_TEXTURES:
            # C 方案（PK_WEB_KEEP_LAYOUT_RESOLUTION=1）：布局输入不缩分辨率
            size_limit = 0
        else:
            size_limit = next((limit for pattern, limit in WEB_2D_SIZE_LIMITS
                               if fnmatch.fnmatchcase(res_path, pattern)), 0)
        resolved["compress/lossy_quality"] = DEFAULT_2D_QUALITY

    threshold = MIN_2D_BYTES if importer == "texture" else MIN_ARRAY_BYTES
    if 0 <= current_bytes < max(threshold, min_bytes):
        resolved.clear()
    desktop_limit = int(params.get("process/size_limit", "0")) if size_limit else 0
    if size_limit and (desktop_limit == 0 or size_limit < desktop_limit):
        resolved["process/size_limit"] = str(size_limit)
    if not resolved:
        return {}, f"当前产物只有 {current_bytes // 1024} KB，低于门槛"

    if imp is not None and is_vram_variant(imp):
        resolved = {k: v for k, v in resolved.items() if k == "process/size_limit"}
        if not resolved:
            return {}, ("已是 s3tc+etc2 双套 VRAM，不改 mode"
                        "（会断 [remap] 的 path.s3tc/path.etc2）")

    changed = {k: v for k, v in resolved.items() if params.get(k, "") != v}
    if not changed:
        return {}, "已是目标规格"
    return changed, f"规则 {rule_name}"


# --------------------------------------------------------------------------
# 工具函数
# --------------------------------------------------------------------------
def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def dest_size(project: str, res_dest: str) -> int:
    p = os.path.join(project, res_dest.replace("res://", "").replace("/", os.sep))
    try:
        return os.path.getsize(p)
    except OSError:
        return -1


def ctex_dimensions(stream: Any) -> tuple[tuple[int, int], tuple[int, int]]:
    header = stream.read(44)
    if len(header) != 44 or header[:8] != b"GST2\x01\0\0\0":
        raise RuntimeError(f"不支持的 Godot 2D 纹理格式: {stream.name}")
    return struct.unpack_from("<II", header, 8), struct.unpack_from("<HH", header, 40)


def preserve_ctex_coordinates(project: str, entry: dict[str, Any]) -> None:
    cap = int(entry["params_changed"]["process/size_limit"])
    for dest, (logical, original_pixels) in entry["ctex_before"].items():
        path = os.path.join(project, dest.removeprefix("res://"))
        with open(path, "r+b") as stream:
            current_logical, web_pixels = ctex_dimensions(stream)
            if min(web_pixels) <= 0 or max(web_pixels) > cap or max(web_pixels) >= max(original_pixels):
                raise RuntimeError(f"{dest}: 缩图尺寸不符 {original_pixels} -> {web_pixels}，上限 {cap}")
            if current_logical != tuple(logical):
                # GST2 分开存放 Texture2D 布局尺寸和实际上传的 Image 像素尺寸。
                stream.seek(8)
                stream.write(struct.pack("<II", *logical))


def human(n: int) -> str:
    if n < 0:
        return "?"
    x = float(n)
    for unit in ("B", "KB", "MB", "GB"):
        if abs(x) < 1024.0 or unit == "GB":
            return f"{n} B" if unit == "B" else f"{x:.2f} {unit}"
        x /= 1024.0
    return f"{x:.2f} GB"


def find_godot(repo: str, explicit: str) -> str:
    if explicit and os.path.isfile(explicit):
        return explicit
    env = os.environ.get("GODOT_BIN", "")
    if env and os.path.isfile(env):
        return env
    # 与 scripts/Build-Web.cmd 一致：<repo>\..\..\Godot_v4.6.2-stable_win64.exe\<exe>
    base = repo
    for _ in range(3):
        for cand in (
            os.path.join(base, "Godot_v4.6.2-stable_win64.exe",
                         "Godot_v4.6.2-stable_win64.exe"),
            os.path.join(base, "Godot_v4.6.2-stable_win64.exe"),
        ):
            if os.path.isfile(cand):
                return cand
        base = os.path.dirname(base)
    raise SystemExit("找不到 Godot 可执行文件，请用 --godot 指定（或设 GODOT_BIN）")


def collect_imports(project: str) -> list[ImportFile]:
    out: list[ImportFile] = []
    skip_dirs = {".git", ".godot", "__pycache__", "tmp", "test_output", "docs", "android"}
    for root, dirs, files in os.walk(project):
        dirs[:] = [d for d in dirs if d not in skip_dirs
                   and not os.path.isfile(os.path.join(root, d, ".gdignore"))]
        rel = os.path.relpath(root, project).replace("\\", "/")
        for fn in files:
            if not fn.endswith(".import"):
                continue
            abspath = os.path.join(root, fn)
            res = "res://" + (f"{rel}/{fn[:-7]}" if rel != "." else fn[:-7])
            try:
                out.append(ImportFile.load(res, abspath))
            except OSError as exc:
                print(f"[warn] 读不了 {abspath}: {exc}", file=sys.stderr)
    out.sort(key=lambda i: i.res_path)
    return out


def run_import(godot: str, project: str, log_path: str) -> None:
    cmd = [godot, "--headless", "--path", project, "--import"]
    t0 = time.time()
    os.makedirs(os.path.dirname(log_path), exist_ok=True)
    with open(log_path, "wb") as log:
        proc = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT)
    dt = time.time() - t0
    if proc.returncode != 0:
        tail = ""
        try:
            with open(log_path, "r", encoding="utf-8", errors="replace") as fh:
                tail = "".join(fh.readlines()[-25:])
        except OSError:
            pass
        raise RuntimeError(f"godot --import 失败 (exit={proc.returncode}, {dt:.1f}s)\n{tail}")
    print(f"[import] ok  {dt:.1f}s  (log: {log_path})")


def _backup_res_stubs(project: str, backup_root: str) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    for rel in active_res_stub_targets():
        path = os.path.join(project, rel.replace("/", os.sep))
        if not os.path.isfile(path):
            print(f"[tex] warn: 找不到 {rel}，跳过", file=sys.stderr)
            continue
        dst = os.path.join(backup_root, "res__" + rel.replace("/", "__"))
        shutil.copy2(path, dst)
        sha = sha256_file(path)
        if sha256_file(dst) != sha:
            raise RuntimeError(f"备份校验失败: {path}")
        out.append({"path": path, "rel": rel, "backup": dst,
                    "sha_before": sha, "size_before": os.path.getsize(path)})
    return out


def _restore_res_stubs(entries: list[dict[str, Any]]) -> None:
    for e in entries:
        if os.path.exists(e["backup"]):
            shutil.copy2(e["backup"], e["path"])
            if sha256_file(e["path"]) != e["sha_before"]:
                raise RuntimeError(f"还原后 sha256 不匹配: {e['path']}")


def _collect_resize_targets(project: str) -> list[dict[str, Any]]:
    """MAX_DIM_RULES / SCALE_RULES 命中的源图（相对工程根的路径 + 目标尺寸策略）。"""
    out: list[dict[str, Any]] = []
    seen: set[str] = set()
    wanted: list[tuple[str, int | None, float | None]] = []
    for pattern, max_dim in MAX_DIM_RULES:
        wanted.append((pattern, max_dim, None))
    for pattern, env_name, default_scale in SCALE_RULES:
        try:
            scale = float(os.environ.get(env_name, "") or default_scale)
        except ValueError:
            print(f"[tex] !! {env_name} 不是数字，按 {default_scale} 处理", file=sys.stderr)
            scale = default_scale
        if scale <= 0.0 or scale >= 1.0:
            print(f"[tex] {env_name}={scale:g} -> 跳过 {pattern}")
            continue
        wanted.append((pattern, None, scale))

    for root, _dirs, files in os.walk(project):
        for name in files:
            abspath = os.path.join(root, name)
            rel = os.path.relpath(abspath, project).replace("\\", "/")
            if rel in seen:
                continue
            if os.path.splitext(rel)[1].lower() not in (".png", ".webp", ".jpg", ".jpeg"):
                continue
            for pattern, max_dim, scale in wanted:
                if fnmatch.fnmatch(rel, pattern):
                    seen.add(rel)
                    out.append({"res_path": "res://" + rel, "rel": rel, "abspath": abspath,
                                "max_dim": max_dim, "scale": scale})
                    break
    return sorted(out, key=lambda e: e["res_path"])


def _resize_source(img, target: tuple[int, int], tiled: bool):
    """缩小源图。平铺贴图用 BOX（area average），其余用 LANCZOS。

    为什么平铺的不能用 LANCZOS：`cover_albedo` 是 16 层无缝地表覆盖层，按 tile 采样。
    实测同一层 512² -> 256² 时：
        原图 seam 9.38 | LANCZOS 18.92 | BICUBIC 17.27 | BILINEAR 15.30 | BOX 14.93
    （seam = 左右边列的平均差，0 表示完美拼接）。LANCZOS 的负瓣会在边缘 ringing，
    seam 翻倍到肉眼可能看到格线；BOX 是 2x2 区域平均，seam 最接近原图且不会有振铃。
    精灵图集（crown/fauna）不按 tile 采样，LANCZOS 的锐度更划算。
    """
    from PIL import Image  # noqa: PLC0415 - 只有构建机需要

    return img.resize(target, Image.BOX if tiled else Image.LANCZOS)


def _stage_resized_sources(project: str, backup_root: str) -> list[dict[str, Any]]:
    """在备份目录准备缩小后的源图，写入恢复清单后才替换工程文件。"""
    targets = _collect_resize_targets(project)
    if not targets:
        return []
    if os.environ.get("PK_WEB_SKIP_SOURCE_RESIZE") == "1":
        print("[tex] PK_WEB_SKIP_SOURCE_RESIZE=1 -> 跳过源图缩放")
        return []
    try:
        from PIL import Image  # noqa: PLC0415 - 构建机才需要 Pillow
    except ImportError as exc:
        raise RuntimeError("源图缩放需要 Pillow：python -m pip install pillow") from exc

    entries: list[dict[str, Any]] = []
    total_before = total_after = 0
    for t in targets:
        src = t["abspath"]
        dst = os.path.join(backup_root, "src__" + t["rel"].replace("/", "__"))
        shutil.copy2(src, dst)
        sha = sha256_file(src)
        if sha256_file(dst) != sha:
            raise RuntimeError(f"源图备份校验失败: {src}")
        entry = {"res_path": t["res_path"], "abspath": src, "backup": dst,
                 "sha_before": sha, "size_before": os.path.getsize(src),
                 "max_dim": t.get("max_dim"), "scale": t.get("scale"), "resized": False}
        with Image.open(src) as img:
            before = img.size
            entry["dims_before"] = list(before)
            if t.get("scale"):
                factor = float(t["scale"])
                target = (max(1, int(round(before[0] * factor))),
                          max(1, int(round(before[1] * factor))))
            else:
                longest = max(before)
                if longest <= int(t["max_dim"]):
                    print(f"[tex] 源图已够小，跳过: {t['rel']} {before}")
                    entries.append(entry)
                    continue
                factor = float(t["max_dim"]) / float(longest)
                target = (max(1, int(round(before[0] * factor))),
                          max(1, int(round(before[1] * factor))))
            work = img.convert("RGBA") if img.mode not in ("RGBA", "RGB") else img.copy()
        tiled = any(fnmatch.fnmatch(t["rel"], pat) for pat in TILED_PATTERNS)
        work = _resize_source(work, target, tiled)
        resized_path = dst + ".resized.png"
        work.save(resized_path, format="PNG", optimize=True)
        entry.update({"resized": True, "dims_after": list(target),
                      "size_after": os.path.getsize(resized_path), "resized_path": resized_path})
        total_before += entry["size_before"]
        total_after += entry["size_after"]
        print(f"[tex] 源图缩小 {t['rel']} {before} -> {target} "
              f"({human(entry['size_before'])} -> {human(entry['size_after'])})")
        entries.append(entry)
    if any(e["resized"] for e in entries):
        print(f"[tex] 源图缩放完成：{sum(1 for e in entries if e['resized'])} 张，"
              f"{human(total_before)} -> {human(total_after)}（pck 体积由重导入后的 ctex 决定）")
    return entries


def _restore_resized_sources(entries: list[dict[str, Any]]) -> None:
    for e in entries:
        if not e.get("resized"):
            continue
        shutil.copy2(e["backup"], e["abspath"])
        if sha256_file(e["abspath"]) != e["sha_before"]:
            raise RuntimeError(f"源图还原后 sha256 不匹配: {e['abspath']}")


def run_res_stub(godot: str, project: str, log_path: str) -> None:
    """跑 Godot 侧的重烘焙脚本（有 PK_WEB_DG_STUB=1 守卫，误跑不会动手）。"""
    env = dict(os.environ)
    env["PK_WEB_DG_STUB"] = "1"
    env["PK_WEB_DG_STUB_SIZES"] = active_res_stub_sizes()
    env.setdefault("PK_WEB_DG_STUB_SIZE", terrain_stub_1024_size() or "256")
    os.makedirs(os.path.dirname(log_path), exist_ok=True)
    t0 = time.time()
    with open(log_path, "wb") as log:
        proc = subprocess.run([godot, "--headless", "--path", project,
                               "--script", RES_STUB_SCRIPT],
                              stdout=log, stderr=subprocess.STDOUT, env=env)
    dt = time.time() - t0
    if proc.returncode != 0:
        tail = ""
        try:
            with open(log_path, "r", encoding="utf-8", errors="replace") as fh:
                tail = "".join(fh.readlines()[-25:])
        except OSError:
            pass
        raise RuntimeError(f"重烘焙 .res 失败 (exit={proc.returncode}, {dt:.1f}s)\n{tail}")
    print(f"[res] 重烘焙 ok  {dt:.1f}s  (log: {log_path})")


# --------------------------------------------------------------------------
# 子命令
# --------------------------------------------------------------------------
def cmd_plan(args: Any, state: str) -> int:
    global LAYOUT_INPUT_TEXTURES
    project = args.project
    LAYOUT_INPUT_TEXTURES = collect_layout_input_textures(project)
    rows = []
    skipped: list[tuple[str, str]] = []
    for imp in collect_imports(project):
        cur = sum(max(0, dest_size(project, d)) for d in imp.dests)
        changes, why = policy_for(imp.res_path, imp.params, imp.importer, imp, cur)
        if not changes:
            if imp.importer in TARGET_IMPORTERS:
                skipped.append((imp.res_path, why))
            continue
        before = cur
        rows.append((imp, changes, why, before))
    if not rows:
        print("没有任何 .import 命中降规格策略。")
        return 0
    print(f"# 计划：{len(rows)} 个资源（当前已导入体积合计 "
          f"{human(sum(r[3] for r in rows))}）\n")
    print("| 源资源 | 改前 | 改后 | 当前体积 | 依据 |")
    print("| --- | --- | --- | ---: | --- |")
    for imp, changes, why, before in sorted(rows, key=lambda r: -r[3]):
        def fmt(d: dict[str, str]) -> str:
            return (f"mode={d.get('compress/mode', '-')} "
                    f"q={d.get('compress/lossy_quality', '-')} "
                    f"最长边={d.get('process/size_limit', '0')}")
        print(f"| `{imp.res_path}` | {fmt(imp.params)} | {fmt({**imp.params, **changes})} | "
              f"{human(before)} | {why} |")
    print(f"\n合计 {len(rows)} 项，当前 {human(sum(r[3] for r in rows))}。")
    stub_targets = active_res_stub_targets()
    res_now = sum(max(0, dest_size(project, r)) for r in stub_targets)
    if res_now > 0:
        print(f"\n另有 prebaked .res {len(stub_targets)} 个：当前 {human(res_now)}"
              f"，导出期重烘焙到 256²（约 1.3 MB）后还原。")
    if skipped and args.verbose:
        print(f"\n## 跳过的纹理（{len(skipped)} 项）\n")
        by_reason: dict[str, int] = {}
        for _p, why in skipped:
            by_reason[why] = by_reason.get(why, 0) + 1
        for why, cnt in sorted(by_reason.items(), key=lambda kv: -kv[1]):
            print(f"- {cnt:4d} 项：{why}")
    return 0


def cmd_begin(args: Any, state: str) -> int:
    global LAYOUT_INPUT_TEXTURES
    if os.environ.get("PK_WEB_SKIP_TEXTURE_DOWNGRADE") == "1":
        print("[tex] PK_WEB_SKIP_TEXTURE_DOWNGRADE=1 -> 跳过降规格")
        return 0

    project = args.project
    LAYOUT_INPUT_TEXTURES = collect_layout_input_textures(project)
    godot = find_godot(args.repo, args.godot)
    manifest_path = os.path.join(state, "manifest.json")

    # 残留状态自愈：上次构建被 Ctrl-C 打断时，先把上次的备份还回去
    if os.path.exists(manifest_path):
        print("[tex] 发现上次未完成的降规格状态 -> 先自动还原")
        rc = cmd_end(args, state)
        if rc != 0:
            print("[tex] !! 自动还原失败，拒绝继续", file=sys.stderr)
            return 1

    entries: list[dict[str, Any]] = []
    scene_entries: list[dict[str, Any]] = []
    to_write: list[tuple[str, bytes]] = []

    imports = collect_imports(project)
    if not args.no_import and any(
        imp.importer == "texture"
        and any(dest_size(project, dest) < 0 for dest in imp.dests)
        and policy_for(imp.res_path, imp.params, imp.importer, imp)[0]
        for imp in imports
    ):
        run_import(godot, project, os.path.join(state, "import_baseline.log"))
        imports = collect_imports(project)

    for imp in imports:
        if args.only and not any(fnmatch.fnmatch(imp.res_path, g) for g in args.only):
            continue
        before = {d: dest_size(project, d) for d in imp.dests}
        cur = sum(max(0, v) for v in before.values())
        changes, why = policy_for(imp.res_path, imp.params, imp.importer, imp, cur)
        ctex_before = {}
        if "process/size_limit" in changes and not args.no_import:
            cap = int(changes["process/size_limit"])
            for dest in imp.dests:
                with open(os.path.join(project, dest.removeprefix("res://")), "rb") as stream:
                    logical, pixels = ctex_dimensions(stream)
                if max(pixels) > cap:
                    ctex_before[dest] = (logical, pixels)
            if not ctex_before:
                del changes["process/size_limit"]
        if not changes:
            continue
        entries.append({
            "res_path": imp.res_path,
            "import_abspath": imp.abspath,
            "importer": imp.importer,
            "params_before": imp.params,
            "params_changed": changes,
            "dests": imp.dests,
            "dest_sizes_before": before,
            "ctex_before": ctex_before,
            "why": why,
        })
        to_write.append((imp.abspath, imp.patched(changes)))

    if not entries:
        print("[tex] 没有资源命中策略，跳过")
        return 0

    # 1) 备份（先备份再落盘：之后任何一步失败都能还原）
    backup_root = os.path.join(state, "backup")
    os.makedirs(backup_root, exist_ok=True)
    for i, e in enumerate(entries):
        src = e["import_abspath"]
        rel = os.path.relpath(src, project).replace("\\", "/").replace("/", "__")
        dst = os.path.join(backup_root, f"{i:04d}__{rel}")
        shutil.copy2(src, dst)
        e["backup"] = dst
        e["import_sha_before"] = sha256_file(src)
        if sha256_file(dst) != e["import_sha_before"]:
            raise RuntimeError(f"备份校验失败: {src}")

    res_entries = _backup_res_stubs(project, backup_root)
    resized_sources = _stage_resized_sources(project, backup_root)

    def save_manifest(totals: dict[str, int] | None = None) -> None:
        payload: dict[str, Any] = {
            "created": time.strftime("%Y-%m-%d %H:%M:%S"),
            "godot": godot,
            "project": project,
            "entries": entries,
            "res_entries": res_entries,
            "resized_sources": resized_sources,
            "scene_entries": scene_entries,
            "import_log": os.path.join(state, "import_begin.log"),
        }
        if totals:
            payload["totals"] = totals
        with open(manifest_path, "w", encoding="utf-8") as fh:
            json.dump(payload, fh, ensure_ascii=False, indent=1)

    save_manifest()
    print(f"[tex] 已备份 {len(entries)} 个 .import + {len(res_entries)} 个 .res -> {backup_root}")

    try:
        for entry in resized_sources:
            if entry["resized"]:
                shutil.copy2(entry["resized_path"], entry["abspath"])
        for path, data in to_write:
            with open(path, "wb") as fh:
                fh.write(data)
        # 记下"我们写下的内容"的 sha：end 用它判断期间有没有别人改过这个文件
        for e in entries:
            e["import_sha_after"] = sha256_file(e["import_abspath"])
        save_manifest()
        print(f"[tex] 已改写 {len(to_write)} 个 .import（web 规格）")
        if KEEP_LAYOUT_RESOLUTION:
            print("[tex] PK_WEB_KEEP_LAYOUT_RESOLUTION=1 -> 布局输入保持原分辨率，不改 region")
        else:
            scale_by_res: dict[str, float] = {}
            for e in entries:
                cap = int(e["params_changed"].get("process/size_limit", "0") or 0)
                if cap <= 0:
                    continue
                src = os.path.join(project,
                                   e["res_path"].removeprefix("res://").replace("/", os.sep))
                size = _png_pixel_size(src)
                if not size:
                    print(f"[tex] !! 读不到源图尺寸，region 不缩放: {e['res_path']}")
                    continue
                longest = max(size)
                if longest > cap:
                    scale_by_res[e["res_path"]] = cap / float(longest)
            changed_scenes = plan_scene_scale(project, scale_by_res)
            scene_entries.extend(apply_scene_scale(
                project, changed_scenes, os.path.join(state, SCENE_BACKUP_DIRNAME)))
            if scene_entries:
                print(f"[tex] 布局输入按比例改写 {len(scene_entries)} 个 .tres/.tscn"
                      f"（覆盖 {len(scale_by_res)} 张被缩纹理的 region/边距）")
            save_manifest()
        if args.no_import:
            print("[tex] --no-import：跳过重导入")
            return 0
        if res_entries:
            run_res_stub(godot, project, os.path.join(state, "res_stub.log"))
        run_import(godot, project, os.path.join(state, "import_begin.log"))

        bad: list[str] = []
        regressed: list[dict[str, Any]] = []
        for e in entries:
            after = {d: dest_size(project, d) for d in e["dests"]}
            e["dest_sizes_after"] = after
            b = sum(max(0, v) for v in e["dest_sizes_before"].values())
            a = sum(max(0, v) for v in after.values())
            if a <= 0:
                bad.append(f"{e['res_path']}: 重导入后没有产物（{after}）")
            elif a > b:
                # 有损 WebP 对少数高频/噪声类贴图反而更差（2026-11-23 实测 4 张
                # terrain_materials 变大 20~30 KB）。这不是"降规格失败"，而是这条
                # 策略对这几张图不成立：它们退回原规格、保留原图，别的照常降。
                # 早期做法是把整包导出打断在这里 —— 为了 4 张图共 ~70 KB，整个
                # web 包一个都不出，代价不对等。
                regressed.append(e)
        res_before = res_after = 0
        for r in res_entries:
            r["size_after"] = os.path.getsize(r["path"])
            res_before += r["size_before"]
            res_after += r["size_after"]
            if r["size_after"] >= r["size_before"]:
                bad.append(f"{r['rel']}: 重烘焙后没有变小 "
                           f"{human(r['size_before'])} -> {human(r['size_after'])}")
        if bad:
            raise RuntimeError("降规格结果异常：\n  " + "\n  ".join(bad[:10]))

        if regressed:
            print(f"[tex] {len(regressed)} 张贴图有损后反而变大，退回原规格（保留原图）：")
            for e in regressed:
                b = sum(max(0, v) for v in e["dest_sizes_before"].values())
                a = sum(max(0, v) for v in e["dest_sizes_after"].values())
                print(f"       {e['res_path'].replace('res://', '')}: {human(b)} -> {human(a)}")
                _restore_import_bytes(e["backup"], e["import_abspath"])
                e["reverted"] = True
            # 退回 .import 之后缓存里还是 web 规格的 ctex，必须再导一遍把产物也换回来；
            # 否则 pck 里装的是"web 参数生成的图"，而我们声明的是"保留原图"。
            run_import(godot, project, os.path.join(state, "import_revert.log"))
            still: list[str] = []
            for e in regressed:
                after = {d: dest_size(project, d) for d in e["dests"]}
                e["dest_sizes_after"] = after
                a = sum(max(0, v) for v in after.values())
                b = sum(max(0, v) for v in e["dest_sizes_before"].values())
                if a != b:
                    still.append(f"{e['res_path']}: 退回原规格后产物没回到原值 "
                                 f"{human(b)} -> {human(a)}")
            if still:
                raise RuntimeError("退回原规格失败：\n  " + "\n  ".join(still[:10]))

        total_before = total_after = 0
        for e in entries:
            if e["ctex_before"] and not e.get("reverted"):
                preserve_ctex_coordinates(project, e)
            total_before += sum(max(0, v) for v in e["dest_sizes_before"].values())
            total_after += sum(max(0, v) for v in e["dest_sizes_after"].values())

        save_manifest({"before": total_before, "after": total_after,
                       "res_before": res_before, "res_after": res_after})
        if regressed:
            print(f"[tex] 上表合计里这 {len(regressed)} 张按原值计入（节省 0）")
        print(f"[tex] texture 降规格：{human(total_before)} -> {human(total_after)}"
              f"（省 {human(total_before - total_after)}，"
              f"{(total_before - total_after) / max(1, total_before) * 100:.1f}%）")
        if res_entries:
            print(f"[tex] prebaked .res：{human(res_before)} -> {human(res_after)}"
                  f"（省 {human(res_before - res_after)}）")
        top = sorted(entries,
                     key=lambda e: -(sum(max(0, v) for v in e["dest_sizes_before"].values()) -
                                     sum(max(0, v) for v in e["dest_sizes_after"].values())))[:15]
        print(f"\n{'源资源':64s} {'之前':>10s} {'之后':>10s} {'省':>10s}")
        for e in top:
            b = sum(max(0, v) for v in e["dest_sizes_before"].values())
            a = sum(max(0, v) for v in e["dest_sizes_after"].values())
            print(f"{e['res_path'].replace('res://', '')[:64]:64s} "
                  f"{human(b):>10s} {human(a):>10s} {human(b - a):>10s}")
        return 0
    except BaseException:
        # 还原源文件和导入缓存。还原失败时保留清单供下次恢复。
        print("[tex] !! 降规格失败，立刻还原", file=sys.stderr)
        if cmd_end(args, state) != 0:
            print("[tex] !! 自动还原未完成，请运行 restore", file=sys.stderr)
        raise


def _restore_import_bytes(backup: str, path: str) -> None:
    # Replace the directory entry instead of truncating a file Godot just mapped.
    fd, staged = tempfile.mkstemp(dir=os.path.dirname(path), suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as destination, open(backup, "rb") as original:
            destination.write(original.read())
        os.replace(staged, path)
    finally:
        if os.path.exists(staged):
            os.remove(staged)


def _restore_files(entries: list[dict[str, Any]]) -> None:
    """把 .import **整文件**还原成 begin 之前的样子，并用整文件 sha256 校验。

    2026-11-01 事故（必须记住）：早期版本在"构建窗口内有人改过同一个文件"时会退化成
    "只把我们改过的键还原、别人的改动保留"。那不是安全策略，而是**制造混合态**：
    当时 77 个 .import 被并行工具改成了 web 变体，end 只回滚了我们那几个键，于是
    paper 图集留下 `vram_texture: true` + `path.bptc/astc` —— 下一次构建每个 UI 图集
    都会多带一份 s3tc/astc 变体（+5~10 MB），桌面导入设置也被悄悄改掉。

    整文件还原才是唯一正确解：begin 前备份的是原件，end 把原件字节写回，
    "桌面/编辑器字节级不变"就自动成立，不需要读懂别人改了什么。校验用备份的整文件
    sha256；不一致就抛错中止 —— 宁可不还原，也不要带着脏状态继续导出。
    """
    restored = 0
    for e in entries:
        backup = e.get("backup", "")
        path = e["import_abspath"]
        expected = e.get("import_sha_before", "")
        if not backup or not os.path.exists(backup):
            raise RuntimeError(f"缺少 .import 备份，拒绝继续（状态未知）: {path}")
        if not expected or sha256_file(backup) != expected:
            raise RuntimeError(f"备份文件自身不完整/已损坏，拒绝写回: {backup}")
        if not os.path.isfile(path) or sha256_file(path) != expected:
            _restore_import_bytes(backup, path)
        got = sha256_file(path)
        if got != expected:
            raise RuntimeError(
                "整文件还原后 sha256 不匹配，已中止（导入缓存可能处于混合态）:\n"
                f"  file     = {path}\n  expected = {expected}\n  got      = {got}\n"
                "  处理：python tools\\web_tex_downgrade.py restore，"
                "或对该文件 git checkout -- 恢复 HEAD 版本")
        restored += 1
    if restored:
        print(f"[tex] 已整文件还原 {restored} 个 .import（每个都用 sha256 校验过）")


def cmd_end(args: Any, state: str) -> int:
    manifest_path = os.path.join(state, "manifest.json")
    if os.environ.get("PK_WEB_SKIP_TEXTURE_DOWNGRADE") == "1":
        print("[tex] PK_WEB_SKIP_TEXTURE_DOWNGRADE=1 -> 无需还原")
        return 0
    if not os.path.exists(manifest_path):
        print("[tex] 没有待还原的降规格状态（无需操作）")
        return 0

    with open(manifest_path, "r", encoding="utf-8") as fh:
        manifest = json.load(fh)
    entries = manifest["entries"]
    res_entries = manifest.get("res_entries", [])
    project = manifest.get("project", args.project)
    godot = manifest.get("godot") or find_godot(args.repo, args.godot)

    # 1) 先还原文件（.import 整文件写回 + 整文件 sha 校验；.res 直接复制回去）
    #    还原失败必须大声中止：带着混合态的 .import 去导出，等于把脏状态写进包体。
    try:
        _restore_files(entries)
        _restore_res_stubs(res_entries)
        if res_entries:
            print(f"[tex] 已还原 {len(res_entries)} 个 prebaked .res")
        resized_sources = manifest.get("resized_sources", [])
        _restore_resized_sources(resized_sources)
        if any(e.get("resized") for e in resized_sources):
            print(f"[tex] 已还原 {sum(1 for e in resized_sources if e.get('resized'))} 张被缩小的源图")
        restore_scene_files(manifest.get("scene_entries", []))
    except RuntimeError as exc:
        print(f"[tex] !! prebaked .res / 源图 / region 还原失败：{exc}", file=sys.stderr)
        return 1

    # 2) 把本机导入缓存也恢复成桌面规格
    if args.no_import:
        print("[tex] --no-import：跳过还原后的重导入（本机缓存仍是 web 规格！）")
    else:
        try:
            run_import(godot, project, os.path.join(state, "import_end.log"))
        except RuntimeError as exc:
            print(f"[tex] !! 还原后重导入失败：{exc}", file=sys.stderr)
            print("[tex]    .import 已还原，但 .godot/imported 仍是 web 规格；"
                  "请手动跑一次 `godot --headless --path <project> --import`",
                  file=sys.stderr)
            return 1

    # 3) 校验 ctex 体积回到 before
    drift: list[str] = []
    for e in entries:
        now = {d: dest_size(project, d) for d in e["dests"]}
        before = e.get("dest_sizes_before", {})
        for d, b in before.items():
            if b <= 0:
                continue
            a = now.get(d, -1)
            if a != b:
                drift.append(f"{e['res_path']} [{os.path.basename(d)}] {human(b)} -> {human(a)}")
    if drift:
        print(f"[tex] !! 还原后仍有 {len(drift)} 个产物体积与原始不一致（缓存可能没重建）：",
              file=sys.stderr)
        for line in drift[:10]:
            print("    " + line, file=sys.stderr)
        print("[tex]    再跑一次 `--import` 或用编辑器打开工程即可修复。", file=sys.stderr)
        return 1

    shutil.rmtree(state, ignore_errors=True)
    if args.no_import:
        print(f"[tex] 已还原 .import/.res（{len(entries)} 项）；--no-import 所以没重建缓存")
    else:
        print(f"[tex] 已还原 .import 并重建桌面缓存（{len(entries)} 项，产物体积全部回到原值）")
    return 0


def cmd_status(args: Any, state: str) -> int:
    manifest_path = os.path.join(state, "manifest.json")
    if not os.path.exists(manifest_path):
        print("当前没有降规格状态（干净）。")
        return 0
    with open(manifest_path, "r", encoding="utf-8") as fh:
        m = json.load(fh)
    tot = m.get("totals") or {}
    print(f"发现未完成状态：{m.get('created')}，{len(m['entries'])} 个 .import 处于 web 规格")
    if tot:
        print(f"  实测：{human(tot.get('before', 0))} -> {human(tot.get('after', 0))}")
    print("  本机 .import 现在**不是**桌面规格，请运行："
          "python tools\\web_tex_downgrade.py restore")
    return 0


# --------------------------------------------------------------------------
def main(argv: list[str]) -> int:
    repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ap = argparse.ArgumentParser(description="Web 导出专用纹理降规格（构建期临时改 + 事后恢复）")
    ap.add_argument("action", choices=["plan", "begin", "end", "restore", "status"])
    ap.add_argument("--repo", default=repo)
    ap.add_argument("--project", default=os.path.join(repo, "Project", "project-keynes"))
    ap.add_argument("--godot", default="", help="Godot 可执行文件；缺省用 GODOT_BIN 或同级目录")
    ap.add_argument("--state", default="", help=f"状态目录（默认 tmp/{STATE_DIRNAME}）")
    ap.add_argument("--only", action="append", default=[],
                    help="只处理匹配的 res:// glob（可多次给；实验用）")
    ap.add_argument("--no-import", action="store_true", help="不跑 godot --import（调试用）")
    ap.add_argument("--verbose", action="store_true", help="plan 时列出跳过原因统计")
    args = ap.parse_args(argv)
    state = args.state or os.path.join(repo, "tmp", STATE_DIRNAME)

    try:
        if args.action == "plan":
            return cmd_plan(args, state)
        if args.action == "begin":
            return cmd_begin(args, state)
        if args.action in ("end", "restore"):
            return cmd_end(args, state)
        return cmd_status(args, state)
    except RuntimeError as exc:
        print(f"[tex] ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
