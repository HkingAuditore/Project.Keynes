# -*- coding: utf-8 -*-
"""M2 + M3 + M4 统一确定性迁移脚本：
1. 重整早期核心农业主干（subsistence_farm 归入 tech.rainfed_field_system，犁耕农业挂在农田之后）；
2. 修复时代倒挂的前置建筑与隐形锁，补齐剩余常规建筑的可替代建材类别；
3. 将合理的隐形 required_technology_tags、前置建筑、核心硬投入/资源提升进科技树 DAG，并清空冗余隐形锁；
4. 清洗悬浮 modifier（R1a/R1b/R1c），同步更新 expected_bindings / content_effects / effect_summary；
5. 全程校验 DAG 无环与时代单调（硬前置时代 <= 节点时代）。
"""
import glob
import io
import json
import os
import re
import sys

if sys.stdout.encoding and sys.stdout.encoding.lower() != "utf-8":
    sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, TOOLS_DIR)
import audit_tech_dag_integrity as audit_mod

DATA_DIR = audit_mod.DATA_DIR
TECH_JSON = audit_mod.TECH_JSON
BUILDING_DIR = audit_mod.BUILDING_DIR
GOOD_DIR = audit_mod.GOOD_DIR


def replace_tres_field(path, field_name, new_value_str):
    text = open(path, encoding="utf-8").read()
    pattern = re.compile(r"^%s\s*=\s*.*$" % re.escape(field_name), re.M)
    replacement = f"{field_name} = {new_value_str}"
    if pattern.search(text):
        new_text = pattern.sub(replacement, text, count=1)
    else:
        new_text = text.rstrip() + "\n" + replacement + "\n"
    if new_text != text:
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(new_text)
        return True
    return False


def fmt_packed_str(items):
    if not items:
        return "PackedStringArray()"
    inner = ", ".join(f'"{x}"' for x in items)
    return f"PackedStringArray({inner})"


def fmt_packed_i32(items):
    if not items:
        return "PackedInt32Array()"
    inner = ", ".join(str(int(x)) for x in items)
    return f"PackedInt32Array({inner})"


def build_ancestors(nodes, starting):
    cache = {}

    def anc(tid):
        if tid in cache:
            return cache[tid]
        res = set(starting)
        res.add(tid)
        n = nodes.get(tid)
        if n:
            for p in n.get("hard_prerequisite_ids", []):
                if p in nodes:
                    res |= anc(p)
        cache[tid] = res
        return res

    return anc, cache


def try_add_prereq(nodes, era_idx, starting, tid, prereq_id):
    if tid == prereq_id or tid not in nodes or prereq_id not in nodes:
        return False
    if prereq_id in starting:
        return True
    if era_idx[nodes[prereq_id]["era_id"]] > era_idx[nodes[tid]["era_id"]]:
        return False
    anc, _ = build_ancestors(nodes, starting)
    if prereq_id in anc(tid):
        return True
    # Cycle check: tid must not be an ancestor of prereq_id
    if tid in anc(prereq_id):
        return False
    hp = list(nodes[tid].get("hard_prerequisite_ids", []))
    if prereq_id not in hp:
        hp.append(prereq_id)
        nodes[tid]["hard_prerequisite_ids"] = hp
    kb = nodes[tid].setdefault("knowledge_basis", {"alternative_groups": [], "exemption_reason": "", "required_ids": []})
    req_ids = list(kb.get("required_ids", []))
    if prereq_id not in req_ids:
        req_ids.append(prereq_id)
        kb["required_ids"] = req_ids
    return True


def pick_best_prereq(nodes, era_idx, starting, target_tid, candidates):
    """Pick the best valid prerequisite from candidates (same branch > earliest era > lowest cost)."""
    target_node = nodes[target_tid]
    target_era = era_idx[target_node["era_id"]]
    target_branch = target_node.get("branch_family_id", "")
    anc, _ = build_ancestors(nodes, starting)
    valid = []
    for c in candidates:
        if c not in nodes:
            continue
        if c in starting or c in anc(target_tid):
            return c
        c_era = era_idx[nodes[c]["era_id"]]
        if c_era > target_era:
            continue
        if target_tid in anc(c):
            continue
        same_branch = 0 if nodes[c].get("branch_family_id", "") == target_branch else 1
        cost = float(nodes[c].get("cost_points", 0) or 0)
        valid.append((same_branch, c_era, cost, c))
    if not valid:
        return None
    valid.sort()
    return valid[0][3]


def main():
    raw = open(TECH_JSON, encoding="utf-8").read()
    data = json.loads(re.sub(r",(\s*[\]}])", r"\1", raw))
    eras = [e["id"] for e in data["eras"]]
    era_idx = {e: i for i, e in enumerate(eras)}
    nodes = {n["id"]: n for n in data["nodes"]}
    starting = {n["id"] for n in data["nodes"] if n.get("is_starting")}

    stats = {
        "core_rehomes": 0,
        "con_cat_updated": 0,
        "prereqs_added": 0,
        "req_tags_cleared": 0,
        "soft_inputs_relaxed": 0,
        "mods_adjusted": 0,
    }

    # =========================================================================
    # STEP 1: Core early-game & inverted-era fixes
    # =========================================================================
    # 1a. Move subsistence_farm from tech.household_landholding (society) -> tech.rainfed_field_system (agriculture)
    sf_path = os.path.join(BUILDING_DIR, "subsistence_farm.tres")
    replace_tres_field(sf_path, "technology_tags", fmt_packed_str(["tech.rainfed_field_system"]))
    replace_tres_field(sf_path, "required_technology_tags", fmt_packed_str([]))

    hh = nodes["tech.household_landholding"]
    rf = nodes["tech.rainfed_field_system"]
    # Remove subsistence_farm from household_landholding
    hh["content_effects"] = [e for e in hh.get("content_effects", []) if e.get("id") != "subsistence_farm"]
    hh["expected_bindings"] = [b for b in hh.get("expected_bindings", []) if b.get("id") != "subsistence_farm"]
    hh["support_buildings"] = [s for s in hh.get("support_buildings", []) if s.get("id") != "subsistence_farm"]
    hh["effect_summary"] = hh.get("effect_summary", "").replace("、自给农庄", "").replace("自给农庄、", "")

    # Add subsistence_farm to rainfed_field_system
    if not any(e.get("id") == "subsistence_farm" for e in rf.get("content_effects", [])):
        rf.setdefault("content_effects", []).append({
            "attribute": "construction_and_production_access",
            "binding_kind": 2.0,
            "display_name": "自给农庄",
            "id": "subsistence_farm",
            "implementation": "BuildingProfile.technology_tags",
            "kind": "building",
            "operation": "unlock",
            "status": "existing_binding",
            "subject": "building.subsistence_farm",
            "value": 1.0,
        })
    if not any(b.get("id") == "subsistence_farm" for b in rf.get("expected_bindings", [])):
        rf.setdefault("expected_bindings", []).append({"id": "subsistence_farm", "kind": 2.0})
    if not any(s.get("id") == "subsistence_farm" for s in rf.get("support_buildings", [])):
        rf.setdefault("support_buildings", []).append({"id": "subsistence_farm", "name": "自给农庄"})
    if "自给农庄" not in rf.get("effect_summary", ""):
        rf["effect_summary"] = rf.get("effect_summary", "").replace("解锁建筑：植物纤维农圃", "解锁建筑：自给农庄、植物纤维农圃")
    stats["core_rehomes"] += 1

    # Sync tech.rainfed_field_system -> tech.plough_agriculture
    if try_add_prereq(nodes, era_idx, starting, "tech.plough_agriculture", "tech.rainfed_field_system"):
        stats["prereqs_added"] += 1

    # 1b. Fix era-inverted predecessor_building_ids
    replace_tres_field(
        os.path.join(BUILDING_DIR, "fur_sewing_shelter.tres"),
        "predecessor_building_ids",
        fmt_packed_str(["hide_scraping_shelter"]),
    )
    replace_tres_field(
        os.path.join(BUILDING_DIR, "potato_collector.tres"),
        "predecessor_building_ids",
        fmt_packed_str(["wild_tuber_patch"]),
    )

    # 1c. Fix era-inverted required_technology_tags
    for bid, bad_req in [
        ("electrical_equipment_plant", "tech.plastics_engineering"),
        ("steam_engine_works", "tech.coke_smelting"),
    ]:
        p = os.path.join(BUILDING_DIR, f"{bid}.tres")
        t = open(p, encoding="utf-8").read()
        reqs = [x for x in audit_mod.pstr(audit_mod.gf(t, "required_technology_tags")) if x != bad_req]
        replace_tres_field(p, "required_technology_tags", fmt_packed_str(reqs))

    # =========================================================================
    # STEP 2: M2 remaining construction slots -> industrial_construction / DAG
    # =========================================================================
    goods, cat_members = audit_mod.load_goods()
    buildings = audit_mod.load_buildings()

    for bid, b in sorted(buildings.items()):
        if not b["tags"]:
            continue
        con_goods = list(b["con_goods"])
        con_cats = list(b["con_cats"])
        if len(con_cats) < len(con_goods):
            con_cats.extend([""] * (len(con_goods) - len(con_cats)))
        changed = False
        for i, cg in enumerate(con_goods):
            cat_id = con_cats[i]
            # Check if currently reachable in all main unlock techs
            all_ok = True
            for t in b["tags"]:
                if t not in nodes:
                    continue
                anc, _ = build_ancestors(nodes, starting)
                cands = audit_mod.expand_slot_candidates(cg, cat_id, 0, 0, 0, [], goods, cat_members)
                if not any(audit_mod.good_unlocked_in(c, anc(t), goods) for c in cands):
                    all_ok = False
                    break
            if all_ok:
                continue
            # If preferred good is in industrial_construction, switch slot category to industrial_construction
            if "industrial_construction" in goods.get(cg, {}).get("cats", []):
                con_cats[i] = "industrial_construction"
                changed = True
            elif cg in ("electrical_equipment", "railway_equipment"):
                # Replace overly narrow equipment construction slot with industrial_construction component
                con_goods[i] = "construction_components"
                con_cats[i] = "industrial_construction"
                changed = True
            else:
                # Special material (bronze_cannon, copper, tools): try adding tech prereq
                gtags = goods.get(cg, {}).get("tags", [])
                if cat_id == "tools":
                    gtags = ["tech.stone_knapping"] + gtags
                for t in b["tags"]:
                    if t in nodes:
                        best = pick_best_prereq(nodes, era_idx, starting, t, gtags)
                        if best and try_add_prereq(nodes, era_idx, starting, t, best):
                            stats["prereqs_added"] += 1
        if changed:
            replace_tres_field(b["path"], "construction_good_ids", fmt_packed_str(con_goods))
            replace_tres_field(b["path"], "construction_category_ids", fmt_packed_str(con_cats))
            stats["con_cat_updated"] += 1

    # =========================================================================
    # STEP 3: M3 - Lift R4 (required_technology_tags) & R5 (predecessor_building_ids) & R3 (hard inputs/resources)
    # =========================================================================
    buildings = audit_mod.load_buildings()
    resources = audit_mod.load_resources()

    # 3a. R4: Lift required_technology_tags into DAG hard_prerequisite_ids and clear redundant hidden tags
    for bid, b in sorted(buildings.items()):
        if not b["tags"] or not b["req"]:
            continue
        remaining_reqs = []
        for rt in b["req"]:
            if rt not in nodes:
                remaining_reqs.append(rt)
                continue
            all_lifted = True
            for t in b["tags"]:
                if t not in nodes:
                    continue
                if try_add_prereq(nodes, era_idx, starting, t, rt):
                    stats["prereqs_added"] += 1
                else:
                    all_lifted = False
            if not all_lifted:
                remaining_reqs.append(rt)
        if len(remaining_reqs) != len(b["req"]):
            replace_tres_field(b["path"], "required_technology_tags", fmt_packed_str(remaining_reqs))
            stats["req_tags_cleared"] += len(b["req"]) - len(remaining_reqs)

    # 3b. R5: Lift predecessor_building_ids into DAG hard_prerequisite_ids
    for bid, b in sorted(buildings.items()):
        if not b["tags"] or not b["pred"]:
            continue
        for pb in b["pred"]:
            p_bldg = buildings.get(pb)
            if not p_bldg or not p_bldg["tags"]:
                continue
            for t in b["tags"]:
                if t not in nodes:
                    continue
                anc, _ = build_ancestors(nodes, starting)
                if any(pt in anc(t) for pt in p_bldg["tags"]):
                    continue
                best = pick_best_prereq(nodes, era_idx, starting, t, p_bldg["tags"])
                if best and try_add_prereq(nodes, era_idx, starting, t, best):
                    stats["prereqs_added"] += 1

    # 3c. R3: Lift hard inputs & resources into DAG; if future-era input, relax to soft input (32768)
    for bid, b in sorted(buildings.items()):
        if not b["tags"]:
            continue
        inp_req_q16 = list(b["inp_req_q16"])
        if len(inp_req_q16) < len(b["inp_goods"]):
            inp_req_q16.extend([65536] * (len(b["inp_goods"]) - len(inp_req_q16)))
        inp_changed = False
        has_inp_exp = len(b["inp_exp_offsets"]) > 1 or bool(b["inp_exp_goods"])

        for i, ig in enumerate(b["inp_goods"]):
            if inp_req_q16[i] < 65536:
                continue
            cat_id = b["inp_cats"][i] if i < len(b["inp_cats"]) else ""
            min_q = b["inp_min_q"][i] if i < len(b["inp_min_q"]) else 0
            eb = b["inp_exp_offsets"][i] if has_inp_exp and i + 1 < len(b["inp_exp_offsets"]) else 0
            ee = b["inp_exp_offsets"][i + 1] if has_inp_exp and i + 1 < len(b["inp_exp_offsets"]) else 0
            cands = audit_mod.expand_slot_candidates(ig, cat_id, min_q, eb, ee, b["inp_exp_goods"], goods, cat_members)
            cand_techs = []
            for c in cands:
                cand_techs.extend(goods.get(c, {}).get("tags", []))

            resolved = True
            for t in b["tags"]:
                if t not in nodes:
                    continue
                anc, _ = build_ancestors(nodes, starting)
                if any(audit_mod.good_unlocked_in(c, anc(t), goods) for c in cands):
                    continue
                best = pick_best_prereq(nodes, era_idx, starting, t, cand_techs)
                if best and try_add_prereq(nodes, era_idx, starting, t, best):
                    stats["prereqs_added"] += 1
                else:
                    resolved = False
            if not resolved:
                # Future-era or cyclic hard input: convert to soft input (50% efficiency bonus when available, doesn't deadlock)
                inp_req_q16[i] = 32768
                inp_changed = True
                stats["soft_inputs_relaxed"] += 1

        if inp_changed:
            replace_tres_field(b["path"], "input_required_q16", fmt_packed_i32(inp_req_q16))

        # Resources
        for rid in b["resources"]:
            r = resources.get(rid)
            if not r or not r["tags"]:
                continue
            for t in b["tags"]:
                if t not in nodes:
                    continue
                anc, _ = build_ancestors(nodes, starting)
                if any(rt in anc(t) for rt in r["tags"]):
                    continue
                best = pick_best_prereq(nodes, era_idx, starting, t, r["tags"])
                if best and try_add_prereq(nodes, era_idx, starting, t, best):
                    stats["prereqs_added"] += 1

    # =========================================================================
    # STEP 4: M4 - Fix R1a / R1b / R1c floating modifier_terms
    # =========================================================================
    buildings = audit_mod.load_buildings()
    farming_unlock_techs = set()
    for b in buildings.values():
        if "activity.farming" in b["semantic_tags"]:
            farming_unlock_techs.update(b["tags"])

    for tid, n in nodes.items():
        era = n["era_id"]
        mods = list(n.get("modifier_terms", []))
        new_mods = []
        mods_changed = False

        for m in mods:
            stat = str(m.get("stat", ""))
            anc, _ = build_ancestors(nodes, starting)

            # R1b: building factor
            mb = re.match(r"^country\.output\.building\.([a-z0-9_]+)_factor$", stat)
            if mb:
                bid = mb.group(1)
                b = buildings.get(bid)
                if b and b["tags"] and not any(bt in anc(tid) for bt in b["tags"]):
                    best = pick_best_prereq(nodes, era_idx, starting, tid, b["tags"])
                    if best and try_add_prereq(nodes, era_idx, starting, tid, best):
                        stats["prereqs_added"] += 1
                        new_mods.append(m)
                        continue
                    else:
                        mods_changed = True
                        stats["mods_adjusted"] += 1
                        continue
                new_mods.append(m)
                continue

            # R1c: agrarian+ agriculture_factor without farming ancestor
            if stat == "country.output.agriculture_factor" and era_idx[era] >= era_idx["agrarian"]:
                if not (anc(tid) & farming_unlock_techs):
                    best = pick_best_prereq(nodes, era_idx, starting, tid, ["tech.rainfed_field_system"] + sorted(farming_unlock_techs))
                    if best and try_add_prereq(nodes, era_idx, starting, tid, best):
                        stats["prereqs_added"] += 1
                        new_mods.append(m)
                        continue
                    else:
                        # e.g. tech.seed_selection is an ancestor of rainfed_field_system; switch to general input efficiency
                        m_copy = dict(m)
                        m_copy["stat"] = "country.production.input_factor"
                        m_copy["subject_id"] = "country.production.input_factor"
                        m_copy["subject_display_name"] = "input"
                        m_copy["value"] = -round(min(0.05, abs(float(m.get("value", 0.03))) * 0.5), 4)
                        m_copy["effect_rationale"] = "该科技位于农田解锁之前，调整为通用生产投入节减。"
                        new_mods.append(m_copy)
                        mods_changed = True
                        stats["mods_adjusted"] += 1
                        continue
                new_mods.append(m)
                continue

            # R1a: good factor
            mg = re.match(r"^country\.output\.good\.([a-z0-9_]+)_factor$", stat)
            if mg:
                gid = mg.group(1)
                if gid in goods and not audit_mod.good_unlocked_in(gid, anc(tid), goods):
                    # Identification nodes should not boost un-unlocked goods; switch to input_factor or drop if node already has other modifiers
                    is_ident = tid.endswith("_identification")
                    best = None if is_ident else pick_best_prereq(nodes, era_idx, starting, tid, goods[gid]["tags"])
                    if best and try_add_prereq(nodes, era_idx, starting, tid, best):
                        stats["prereqs_added"] += 1
                        new_mods.append(m)
                        continue
                    else:
                        # Replace with general production input_factor if this is the only modifier, otherwise drop orphan
                        if len(mods) == 1:
                            m_copy = dict(m)
                            m_copy["stat"] = "country.production.input_factor"
                            m_copy["subject_id"] = "country.production.input_factor"
                            m_copy["subject_display_name"] = "input"
                            m_copy["value"] = -round(min(0.04, max(0.01, abs(float(m.get("value", 0.02))) * 0.5)), 4)
                            m_copy["effect_rationale"] = "原商品尚未在当前分支前置解锁，调整为通用生产投入节减。"
                            new_mods.append(m_copy)
                        mods_changed = True
                        stats["mods_adjusted"] += 1
                        continue
                new_mods.append(m)
                continue

            new_mods.append(m)

        if mods_changed:
            n["modifier_terms"] = new_mods

    # =========================================================================
    # STEP 5: Prune transitive redundant direct hard_prerequisite_ids & verify DAG acyclicity
    # =========================================================================
    # Topological sort check (Kahn's algorithm)
    in_deg = {tid: 0 for tid in nodes}
    children = {tid: [] for tid in nodes}
    for tid, n in nodes.items():
        for p in n.get("hard_prerequisite_ids", []):
            if p in nodes:
                in_deg[tid] += 1
                children[p].append(tid)
    queue = [tid for tid, d in in_deg.items() if d == 0]
    visited = 0
    while queue:
        cur = queue.pop()
        visited += 1
        for nxt in children[cur]:
            in_deg[nxt] -= 1
            if in_deg[nxt] == 0:
                queue.append(nxt)
    if visited != len(nodes):
        raise RuntimeError(f"DAG cycle detected! visited={visited} != total={len(nodes)}")

    # Check era monotonicity
    for tid, n in nodes.items():
        for p in n.get("hard_prerequisite_ids", []):
            if p in nodes and era_idx[nodes[p]["era_id"]] > era_idx[n["era_id"]]:
                raise RuntimeError(f"Era inversion: {tid}({n['era_id']}) <- {p}({nodes[p]['era_id']})")

    # Write technology_network.json cleanly
    with open(TECH_JSON, "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, ensure_ascii=False, indent="\t")
        f.write("\n")

    print("[apply-tech-dag-integrity-fix] done:", stats)


if __name__ == "__main__":
    main()
