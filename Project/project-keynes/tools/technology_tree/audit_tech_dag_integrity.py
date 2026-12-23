# -*- coding: utf-8 -*-
"""科技树 DAG 与经济内容强约束审计器（M1 统一红线）。

校验 5 条系统不变量（全部基于硬前置祖先闭包 ancestors(tech) = {tech} ∪ hard_prereqs* ∪ starting_techs）：
  1. [R1 效果必有主] modifier_terms 引用的商品 / 建筑 / 部门，必须已被 ancestors(tech) 保证解锁。
     - country.output.good.<g>_factor       -> good <g> 在 ancestors(tech) 内已解锁
     - country.output.building.<b>_factor   -> building <b> 在 ancestors(tech) 内已解锁
     - country.output.agriculture_factor    -> 农耕代及以上需 ancestors(tech) 内已解锁至少一座农田建筑(activity.farming)
  2. [R2 建材保底性] 建筑每个建材槽（展开 construction_category_ids / 显式候选后），
     至少存在 1 个候选建材在 ancestors(main_tech) 内已解锁。
  3. [R3 工艺可达性] 建筑每个投入槽（展开 input_category_ids / 显式候选后）、产出、资源，
     至少存在 1 个候选在 ancestors(main_tech) 内已解锁。
  4. [R4 零隐形锁] 建筑的 required_technology_tags 必须全部 ∈ ancestors(main_tech)。
  5. [R5 升级连续性] 建筑的 predecessor_building_ids 至少有一个解锁科技 ∈ ancestors(main_tech)。

用法：
  python audit_tech_dag_integrity.py            # 生成报告并打印汇总
  python audit_tech_dag_integrity.py --check    # 存在 error 时退出码 1（CI 模式）
"""
import glob
import io
import json
import os
import re
import sys
from collections import defaultdict

if sys.stdout.encoding and sys.stdout.encoding.lower() != "utf-8":
    sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
DATA_DIR = os.path.normpath(os.path.join(TOOLS_DIR, "..", "..", "data"))
TECH_JSON = os.path.join(DATA_DIR, "technology", "technology_network.json")
BUILDING_DIR = os.path.join(DATA_DIR, "economy", "buildings")
GOOD_DIR = os.path.join(DATA_DIR, "goods")
RESOURCE_DIR = os.path.join(DATA_DIR, "resources")
REPORT_PATH = os.path.join(TOOLS_DIR, "tech_dag_integrity_audit.md")


def pstr(s):
    return re.findall(r'"([^"]*)"', s or "")


def pint(s):
    if s is None:
        return []
    m = re.search(r"\(([^)]*)\)", s)
    return [int(x) for x in re.findall(r"-?\d+", m.group(1) if m else s)]


def gf(text, name):
    m = re.search(r"^%s\s*=\s*(.*)$" % re.escape(name), text, re.M)
    return m.group(1).strip() if m else None


def pval(text, name):
    raw = gf(text, name)
    if raw is None:
        return ""
    return raw.strip().replace('&"', "").replace('"', "")


def load_network():
    raw = open(TECH_JSON, encoding="utf-8").read()
    data = json.loads(re.sub(r",(\s*[\]}])", r"\1", raw))
    eras = [e["id"] for e in data["eras"]]
    era_idx = {e: i for i, e in enumerate(eras)}
    nodes = {n["id"]: n for n in data["nodes"]}
    starting = {n["id"] for n in data["nodes"] if n.get("is_starting")}
    return data, eras, era_idx, nodes, starting


def load_goods():
    goods = {}
    cat_members = defaultdict(list)
    for p in sorted(glob.glob(os.path.join(GOOD_DIR, "*.tres"))):
        t = open(p, encoding="utf-8").read()
        gid = pval(t, "id")
        if not gid:
            continue
        q_raw = gf(t, "production_quality_level")
        q = int(re.findall(r"-?\d+", q_raw)[0]) if q_raw and re.findall(r"-?\d+", q_raw) else 0
        tags = [x for x in pstr(gf(t, "technology_tags")) if x.startswith("tech.")]
        cats = pstr(gf(t, "substitution_category_ids"))
        goods[gid] = {
            "name": pval(t, "display_name"),
            "q": q,
            "tags": tags,
            "cats": cats,
            "path": p,
        }
        for c in cats:
            cat_members[c].append(gid)
    return goods, cat_members


def load_resources():
    resources = {}
    for p in sorted(glob.glob(os.path.join(RESOURCE_DIR, "*.tres"))):
        t = open(p, encoding="utf-8").read()
        rid = pval(t, "id")
        if not rid:
            continue
        tags = [x for x in pstr(gf(t, "discovery_technology_tags")) if x.startswith("tech.")]
        resources[rid] = {
            "name": pval(t, "display_name"),
            "tags": tags,
            "path": p,
        }
    return resources


def load_buildings():
    buildings = {}
    for p in sorted(glob.glob(os.path.join(BUILDING_DIR, "*.tres"))):
        t = open(p, encoding="utf-8").read()
        bid = pval(t, "id")
        if not bid:
            continue
        buildings[bid] = {
            "id": bid,
            "name": pval(t, "display_name"),
            "sector": pval(t, "economic_sector_id"),
            "semantic_tags": pstr(gf(t, "semantic_tags")),
            "tags": [x for x in pstr(gf(t, "technology_tags")) if x.startswith("tech.")],
            "req": [x for x in pstr(gf(t, "required_technology_tags")) if x.startswith("tech.")],
            "pred": pstr(gf(t, "predecessor_building_ids")),
            "con_goods": pstr(gf(t, "construction_good_ids")),
            "con_cats": pstr(gf(t, "construction_category_ids")),
            "con_min_q": pint(gf(t, "construction_min_quality_levels")),
            "con_exp_offsets": pint(gf(t, "construction_candidate_offsets")),
            "con_exp_goods": pstr(gf(t, "construction_candidate_good_ids")),
            "inp_goods": pstr(gf(t, "input_good_ids")),
            "inp_req_q16": pint(gf(t, "input_required_q16")),
            "inp_cats": pstr(gf(t, "input_category_ids")),
            "inp_min_q": pint(gf(t, "input_min_quality_levels")),
            "inp_exp_offsets": pint(gf(t, "input_candidate_offsets")),
            "inp_exp_goods": pstr(gf(t, "input_candidate_good_ids")),
            "out_goods": pstr(gf(t, "output_good_ids")),
            "resources": pstr(gf(t, "resource_ids")),
            "path": p,
        }
    return buildings


def expand_slot_candidates(preferred, cat_id, min_q, exp_begin, exp_end, exp_goods, goods, cat_members):
    if exp_end > exp_begin:
        return [exp_goods[i] for i in range(exp_begin, exp_end) if i < len(exp_goods)]
    if cat_id:
        cands = [gid for gid in cat_members.get(cat_id, []) if goods[gid]["q"] >= min_q]
        if preferred not in cands:
            cands.append(preferred)
        return cands
    return [preferred]


def good_unlocked_in(gid, anc, goods):
    g = goods.get(gid)
    if not g:
        return True
    if not g["tags"]:
        return True
    return any(t in anc for t in g["tags"])


def audit():
    _, eras, era_idx, nodes, starting = load_network()
    goods, cat_members = load_goods()
    resources = load_resources()
    buildings = load_buildings()

    anc_cache = {}

    def ancestors(tid):
        if tid in anc_cache:
            return anc_cache[tid]
        res = set(starting)
        res.add(tid)
        n = nodes.get(tid)
        if n:
            for p in n.get("hard_prerequisite_ids", []):
                if p in nodes:
                    res |= ancestors(p)
        anc_cache[tid] = res
        return res

    farming_unlock_techs = set()
    for b in buildings.values():
        if "activity.farming" in b["semantic_tags"]:
            farming_unlock_techs.update(b["tags"])

    r1_mod_good = []
    r1_mod_bldg = []
    r1_mod_agri = []
    r2_con = []
    r3_craft = []
    r4_req = []
    r5_pred = []

    # ---- R1: Modifier target reachability ----
    for tid, n in nodes.items():
        anc = ancestors(tid)
        era = n["era_id"]
        for m in n.get("modifier_terms", []):
            stat = str(m.get("stat", ""))
            mg = re.match(r"^country\.output\.good\.([a-z0-9_]+)_factor$", stat)
            if mg:
                gid = mg.group(1)
                if gid in goods and not good_unlocked_in(gid, anc, goods):
                    r1_mod_good.append((era, tid, n["display_name"], gid, goods[gid]["tags"]))
                continue
            mb = re.match(r"^country\.output\.building\.([a-z0-9_]+)_factor$", stat)
            if mb:
                bid = mb.group(1)
                b = buildings.get(bid)
                if b and b["tags"] and not any(bt in anc for bt in b["tags"]):
                    r1_mod_bldg.append((era, tid, n["display_name"], bid, b["tags"]))
                continue
            if stat == "country.output.agriculture_factor" and era_idx.get(era, 0) >= era_idx.get("agrarian", 1):
                if not (anc & farming_unlock_techs):
                    r1_mod_agri.append((era, tid, n["display_name"], stat))

    # ---- R2 / R3 / R4 / R5: Building checks ----
    for bid, b in sorted(buildings.items()):
        if not b["tags"]:
            continue
        for t in b["tags"]:
            if t not in nodes:
                continue
            era = nodes[t]["era_id"]
            anc = ancestors(t)

            # R2: Construction materials (with category / explicit substitution)
            has_con_exp = len(b["con_exp_offsets"]) > 1 or bool(b["con_exp_goods"])
            for i, cg in enumerate(b["con_goods"]):
                cat_id = b["con_cats"][i] if i < len(b["con_cats"]) else ""
                min_q = b["con_min_q"][i] if i < len(b["con_min_q"]) else 0
                eb = b["con_exp_offsets"][i] if has_con_exp and i + 1 < len(b["con_exp_offsets"]) else 0
                ee = b["con_exp_offsets"][i + 1] if has_con_exp and i + 1 < len(b["con_exp_offsets"]) else 0
                cands = expand_slot_candidates(cg, cat_id, min_q, eb, ee, b["con_exp_goods"], goods, cat_members)
                if not any(good_unlocked_in(c, anc, goods) for c in cands):
                    r2_con.append((era, bid, b["name"], t, cg, cat_id, cands))

            # R3: Hard inputs (required_q16 >= 65536), outputs, resources
            # 软投入（input_required_q16 < 65536，如早期采集的 32768 工具槽）不阻塞生产
            has_inp_exp = len(b["inp_exp_offsets"]) > 1 or bool(b["inp_exp_goods"])
            for i, ig in enumerate(b["inp_goods"]):
                req_q16 = b["inp_req_q16"][i] if i < len(b["inp_req_q16"]) else 65536
                if req_q16 < 65536:
                    continue
                cat_id = b["inp_cats"][i] if i < len(b["inp_cats"]) else ""
                min_q = b["inp_min_q"][i] if i < len(b["inp_min_q"]) else 0
                eb = b["inp_exp_offsets"][i] if has_inp_exp and i + 1 < len(b["inp_exp_offsets"]) else 0
                ee = b["inp_exp_offsets"][i + 1] if has_inp_exp and i + 1 < len(b["inp_exp_offsets"]) else 0
                cands = expand_slot_candidates(ig, cat_id, min_q, eb, ee, b["inp_exp_goods"], goods, cat_members)
                if not any(good_unlocked_in(c, anc, goods) for c in cands):
                    r3_craft.append((era, bid, b["name"], t, "input", ig, cat_id, cands))
            for og in b["out_goods"]:
                if not good_unlocked_in(og, anc, goods):
                    r3_craft.append((era, bid, b["name"], t, "output", og, "", [og]))
            for rid in b["resources"]:
                r = resources.get(rid)
                if r and r["tags"] and not any(rt in anc for rt in r["tags"]):
                    r3_craft.append((era, bid, b["name"], t, "resource", rid, "", r["tags"]))

            # R4: Hidden required_technology_tags
            for rt in b["req"]:
                if rt in nodes and rt not in anc:
                    r4_req.append((era, bid, b["name"], t, rt))

            # R5: Predecessor building chain continuity
            for pb in b["pred"]:
                p_bldg = buildings.get(pb)
                if p_bldg and p_bldg["tags"] and not any(pt in anc for pt in p_bldg["tags"]):
                    r5_pred.append((era, bid, b["name"], t, pb, p_bldg["tags"]))

    return {
        "eras": eras,
        "era_idx": era_idx,
        "nodes": nodes,
        "buildings": buildings,
        "goods": goods,
        "r1_mod_good": r1_mod_good,
        "r1_mod_bldg": r1_mod_bldg,
        "r1_mod_agri": r1_mod_agri,
        "r2_con": r2_con,
        "r3_craft": r3_craft,
        "r4_req": r4_req,
        "r5_pred": r5_pred,
    }


def write_report(res):
    eras = res["eras"]
    era_idx = res["era_idx"]
    sort_era = lambda row: (era_idx.get(row[0], 99), row[1])

    lines = [
        "# 科技树 DAG 与经济内容强约束审计报告（M1）",
        "",
        f"- 科技总数：{len(res['nodes'])} | 建筑总数：{len(res['buildings'])} | 商品总数：{len(res['goods'])}",
        f"- **R1a 效果修饰未解锁商品**：{len(res['r1_mod_good'])} 条（涉及 {len({x[1] for x in res['r1_mod_good']})} 个科技）",
        f"- **R1b 效果修饰未解锁建筑**：{len(res['r1_mod_bldg'])} 条（涉及 {len({x[1] for x in res['r1_mod_bldg']})} 个科技）",
        f"- **R1c 农耕代+农业部门加成无农田前置**：{len(res['r1_mod_agri'])} 条",
        f"- **R2 建材槽无已解锁保底候选**：{len(res['r2_con'])} 条（涉及 {len({x[1] for x in res['r2_con']})} 座建筑）",
        f"- **R3 投入/产出/资源未在硬祖先解锁**：{len(res['r3_craft'])} 条（涉及 {len({x[1] for x in res['r3_craft']})} 座建筑）",
        f"- **R4 隐形 required_technology_tags 未入 DAG**：{len(res['r4_req'])} 条（涉及 {len({x[1] for x in res['r4_req']})} 座建筑）",
        f"- **R5 前置建筑解锁科技未入 DAG**：{len(res['r5_pred'])} 条（涉及 {len({x[1] for x in res['r5_pred']})} 座建筑）",
        "",
    ]

    def dump_section(title, rows, fmt):
        lines.append(f"## {title}（{len(rows)}）")
        lines.append("")
        for r in sorted(rows, key=sort_era):
            lines.append(f"- {fmt(r)}")
        lines.append("")

    dump_section("R1a 效果修饰未解锁商品", res["r1_mod_good"],
                 lambda r: f"[{r[0]}] `{r[1]}`({r[2]}) 修饰 `{r[3]}`，需祖先含 {r[4]}")
    dump_section("R1b 效果修饰未解锁建筑", res["r1_mod_bldg"],
                 lambda r: f"[{r[0]}] `{r[1]}`({r[2]}) 修饰 `{r[3]}`，需祖先含 {r[4]}")
    dump_section("R1c 农耕代+农业部门加成无农田前置", res["r1_mod_agri"],
                 lambda r: f"[{r[0]}] `{r[1]}`({r[2]}) 修饰 `{r[3]}` 但硬祖先无农田建筑")
    dump_section("R2 建材槽无已解锁保底候选", res["r2_con"],
                 lambda r: f"[{r[0]}] `{r[1]}`({r[2]}) 解锁 `{r[3]}`：建材 `{r[4]}`(类:`{r[5]}`) 候选 {r[6]} 均不在祖先中")
    dump_section("R3 投入/产出/资源未在硬祖先解锁", res["r3_craft"],
                 lambda r: f"[{r[0]}] `{r[1]}`({r[2]}) 解锁 `{r[3]}`：{r[4]} `{r[5]}`(类:`{r[6]}`) 候选 {r[7]} 均不在祖先中")
    dump_section("R4 隐形 required_technology_tags 未入 DAG", res["r4_req"],
                 lambda r: f"[{r[0]}] `{r[1]}`({r[2]}) 解锁 `{r[3]}`：隐形要求 `{r[4]}`")
    dump_section("R5 前置建筑解锁科技未入 DAG", res["r5_pred"],
                 lambda r: f"[{r[0]}] `{r[1]}`({r[2]}) 解锁 `{r[3]}`：前置建筑 `{r[4]}`(需 {r[5]}) 不在祖先中")

    with open(REPORT_PATH, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


def main():
    check_only = "--check" in sys.argv
    res = audit()
    if not check_only:
        write_report(res)

    total = (
        len(res["r1_mod_good"]) + len(res["r1_mod_bldg"]) + len(res["r1_mod_agri"])
        + len(res["r2_con"]) + len(res["r3_craft"]) + len(res["r4_req"]) + len(res["r5_pred"])
    )
    print(
        f"[tech-dag-integrity] total={total} | "
        f"R1a(good)={len(res['r1_mod_good'])} R1b(bldg)={len(res['r1_mod_bldg'])} R1c(agri)={len(res['r1_mod_agri'])} | "
        f"R2(con)={len(res['r2_con'])} ({len({x[1] for x in res['r2_con']})} bldgs) | "
        f"R3(craft)={len(res['r3_craft'])} ({len({x[1] for x in res['r3_craft']})} bldgs) | "
        f"R4(req)={len(res['r4_req'])} ({len({x[1] for x in res['r4_req']})} bldgs) | "
        f"R5(pred)={len(res['r5_pred'])} ({len({x[1] for x in res['r5_pred']})} bldgs)"
    )
    if check_only and total > 0:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
