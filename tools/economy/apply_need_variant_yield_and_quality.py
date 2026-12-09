#!/usr/bin/env python3
"""Apply unified efficiency (variant_service_q16), quality grade
(variant_satisfaction_grade_q16), and cross-need spillover (variant_bonus_*)
to all 12 household consumption plans under data/economy/consumption_plans/.

Deterministic and idempotent: running twice produces byte-identical output.
"""

from __future__ import annotations

import glob
import os
import re
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

Q16_ONE = 65536

def q16(val: float) -> int:
    return int(round(val * Q16_ONE))


# Key: (need_id, tuple(component_good_ids))
# Value: (qty_override_or_None, service_float, grade_float, bonus_need_id, bonus_ratio_float, bonus_grade_float)
RULES: Dict[Tuple[str, Tuple[str, ...]], Tuple[Optional[List[int]], float, float, str, float, float]] = {
    # --- Basic needs (floor = 0.80) ---
    ("staple_food", ("gathered_plants",)): (None, 1.00, 0.15, "", 0.0, 0.0),
    ("staple_food", ("grain",)): (None, 1.00, 0.40, "", 0.0, 0.0),
    ("staple_food", ("wheat_grain",)): (None, 1.00, 0.40, "", 0.0, 0.0),
    ("staple_food", ("rice_grain",)): (None, 1.00, 0.40, "", 0.0, 0.0),
    ("staple_food", ("corn_grain",)): (None, 1.00, 0.40, "", 0.0, 0.0),
    ("staple_food", ("potatoes",)): (None, 1.00, 0.40, "", 0.0, 0.0),
    ("staple_food", ("bread",)): (None, 1.00, 0.75, "", 0.0, 0.0),
    ("staple_food", ("prepared_staples",)): (None, 1.00, 0.75, "", 0.0, 0.0),

    ("protein", ("game_meat",)): (None, 1.00, 0.25, "", 0.0, 0.0),
    ("protein", ("fish",)): (None, 1.00, 0.30, "", 0.0, 0.0),
    ("protein", ("meat",)): (None, 1.00, 0.40, "", 0.0, 0.0),
    ("protein", ("dairy_products",)): (None, 1.00, 0.55, "", 0.0, 0.0),
    ("protein", ("canned_fish",)): (None, 1.00, 0.70, "", 0.0, 0.0),
    ("protein", ("frozen_food",)): (None, 1.00, 0.85, "", 0.0, 0.0),

    ("produce", ("vegetables",)): (None, 1.00, 0.30, "", 0.0, 0.0),
    ("produce", ("processed_food",)): (None, 1.35, 0.75, "", 0.0, 0.0),

    ("food_fat", ("edible_oil",)): (None, 1.00, 0.60, "", 0.0, 0.0),

    ("clothing", ("fur",)): (None, 1.00, 0.25, "", 0.0, 0.0),
    ("clothing", ("cloth",)): (None, 1.25, 0.55, "", 0.0, 0.0),
    ("clothing", ("footwear",)): (None, 1.25, 0.65, "", 0.0, 0.0),
    ("clothing", ("clothing",)): (None, 1.54, 0.85, "", 0.0, 0.0),
    ("clothing", ("fine_clothing",)): ([1000], 1.54, 0.95, "luxury", 0.60, 0.90),

    ("housing", ("reed_bundle", "bast_fiber")): (None, 1.00, 0.25, "", 0.0, 0.0),
    ("housing", ("turf_block", "lumber")): (None, 1.00, 0.25, "", 0.0, 0.0),
    ("housing", ("adobe_brick", "lumber")): (None, 1.00, 0.25, "", 0.0, 0.0),
    ("housing", ("raw_stone", "lime", "lumber")): (None, 1.15, 0.50, "", 0.0, 0.0),
    ("housing", ("bricks", "lime", "lumber")): (None, 1.15, 0.50, "", 0.0, 0.0),
    ("housing", ("cement", "glass", "steel")): (None, 1.35, 0.75, "", 0.0, 0.0),
    ("housing", ("concrete", "steel", "glass")): (None, 1.35, 0.75, "", 0.0, 0.0),
    ("housing", ("construction_components",)): (None, 1.54, 0.90, "", 0.0, 0.0),

    ("hygiene", ("soap",)): (None, 1.00, 0.40, "", 0.0, 0.0),
    ("hygiene", ("detergent",)): (None, 1.35, 0.80, "", 0.0, 0.0),

    ("healthcare", ("medicinal_herbs",)): (None, 1.00, 0.20, "", 0.0, 0.0),
    ("healthcare", ("pharmaceuticals",)): (None, 1.35, 0.65, "", 0.0, 0.0),
    ("healthcare", ("antibiotics",)): (None, 1.00, 0.95, "", 0.0, 0.0),

    ("home_energy", ("logs",)): (None, 1.00, 0.15, "", 0.0, 0.0),
    ("home_energy", ("charcoal",)): (None, 1.00, 0.40, "", 0.0, 0.0),
    ("home_energy", ("coal",)): (None, 1.0625, 0.45, "", 0.0, 0.0),
    ("home_energy", ("natural_gas",)): (None, 1.00, 0.70, "", 0.0, 0.0),
    ("home_energy", ("refined_fuel",)): (None, 1.00, 0.75, "", 0.0, 0.0),
    ("home_energy", ("electricity",)): (None, 1.078, 0.90, "", 0.0, 0.0),

    ("work_equipment", ("chipped_stone_tools",)): (None, 1.00, 0.15, "", 0.0, 0.0),
    ("work_equipment", ("copper_tools",)): (None, 1.08, 0.28, "", 0.0, 0.0),
    ("work_equipment", ("bronze_tools",)): (None, 1.15, 0.40, "", 0.0, 0.0),
    ("work_equipment", ("tools",)): (None, 1.30, 0.65, "", 0.0, 0.0),
    ("work_equipment", ("precision_tools",)): (None, 1.54, 0.90, "", 0.0, 0.0),

    # --- Comfort needs (floor = 0.55) ---
    ("seasoning", ("salt",)): (None, 1.00, 0.40, "", 0.0, 0.0),
    ("seasoning", ("spices",)): (None, 1.00, 0.70, "", 0.0, 0.0),

    ("household_goods", ("furniture",)): (None, 1.00, 0.45, "", 0.0, 0.0),
    ("household_goods", ("leather_goods",)): (None, 1.00, 0.45, "", 0.0, 0.0),

    ("domestic_wares", ("pottery",)): (None, 1.00, 0.30, "", 0.0, 0.0),
    ("domestic_wares", ("glassware",)): (None, 1.00, 0.60, "", 0.0, 0.0),
    ("domestic_wares", ("metal_housewares",)): (None, 1.00, 0.80, "", 0.0, 0.0),

    ("transport", ("horses",)): (None, 1.00, 0.35, "", 0.0, 0.0),
    ("transport", ("automobiles", "refined_fuel")): ([779, 1200], 1.00, 0.80, "status_goods", 0.35, 0.80),

    ("communication", ("radio_equipment",)): (None, 1.00, 0.40, "", 0.0, 0.0),
    ("communication", ("telecom_equipment",)): ([750], 1.00, 0.70, "", 0.0, 0.0),
    ("communication", ("radio_equipment", "batteries")): (None, 1.25, 0.60, "", 0.0, 0.0),
    ("communication", ("telecom_equipment", "batteries")): ([750, 1000], 1.25, 0.90, "", 0.0, 0.0),

    ("education_culture", ("manuscripts",)): (None, 1.00, 0.20, "", 0.0, 0.0),
    ("education_culture", ("manuscripts", "technology_points")): (None, 1.00, 0.20, "", 0.0, 0.0),
    ("education_culture", ("paper",)): (None, 1.00, 0.35, "", 0.0, 0.0),
    ("education_culture", ("paper", "technology_points")): (None, 1.00, 0.35, "", 0.0, 0.0),
    ("education_culture", ("printed_materials",)): (None, 1.35, 0.70, "", 0.0, 0.0),
    ("education_culture", ("printed_materials", "technology_points")): (None, 1.35, 0.70, "", 0.0, 0.0),
    ("education_culture", ("computers",)): (None, 1.54, 0.90, "recreation", 0.40, 0.80),
    ("education_culture", ("computers", "technology_points")): (None, 1.54, 0.90, "recreation", 0.40, 0.80),

    ("recreation", ("beverages",)): (None, 1.00, 0.45, "", 0.0, 0.0),
    ("recreation", ("computers",)): (None, 1.25, 0.70, "", 0.0, 0.0),

    ("durable_goods", ("household_appliances",)): ([1300], 1.25, 0.65, "", 0.0, 0.0),
    ("durable_goods", ("autonomous_systems",)): ([1400], 1.54, 0.90, "", 0.0, 0.0),

    # --- Luxury needs (floor = 0.40) ---
    # Luxury & status goods serve as late-game wealth sinks: differentiate via
    # quality grade (0.50 -> 0.90) rather than discounting physical unit spend.
    ("luxury", ("beverages", "silver")): (None, 1.00, 0.50, "", 0.0, 0.0),
    ("luxury", ("fine_furniture",)): (None, 1.00, 0.80, "", 0.0, 0.0),
    ("luxury", ("fine_clothing",)): (None, 1.00, 0.90, "", 0.0, 0.0),

    ("status_goods", ("fur",)): (None, 1.00, 0.55, "", 0.0, 0.0),
    ("status_goods", ("jewelry",)): (None, 1.00, 0.70, "", 0.0, 0.0),
}


def parse_packed_strings(line: str) -> List[str]:
    m = re.search(r"PackedStringArray\((.*)\)", line)
    if not m:
        raise ValueError(f"Cannot parse PackedStringArray: {line}")
    inner = m.group(1).strip()
    if not inner:
        return []
    return re.findall(r'"([^"]*)"', inner)


def parse_packed_ints(line: str) -> List[int]:
    m = re.search(r"PackedInt(?:32|64)Array\((.*)\)", line)
    if not m:
        raise ValueError(f"Cannot parse PackedIntArray: {line}")
    inner = m.group(1).strip()
    if not inner:
        return []
    return [int(x.strip()) for x in inner.split(",") if x.strip()]


def fmt_packed_strings(values: List[str]) -> str:
    return "PackedStringArray(" + ", ".join(f'"{v}"' for v in values) + ")"


def fmt_packed_i32(values: List[int]) -> str:
    return "PackedInt32Array(" + ", ".join(str(v) for v in values) + ")"


def fmt_packed_i64(values: List[int]) -> str:
    return "PackedInt64Array(" + ", ".join(str(v) for v in values) + ")"


def process_plan(path: Path) -> Dict[Tuple[str, Tuple[str, ...]], Tuple[Tuple[int, ...], int, int, str, int, int]]:
    lines = path.read_text(encoding="utf-8").splitlines()
    header_lines: List[str] = []
    props: Dict[str, str] = {}
    prop_order: List[str] = []
    for line in lines:
        if "=" in line and not line.startswith("["):
            key, val = line.split("=", 1)
            key = key.strip()
            props[key] = val.strip()
            if key not in prop_order:
                prop_order.append(key)
        else:
            header_lines.append(line)

    need_ids = parse_packed_strings(props["need_ids"])
    need_variant_offsets = parse_packed_ints(props["need_variant_offsets"])
    variant_ids = parse_packed_strings(props["variant_ids"])
    variant_preference = parse_packed_ints(props["variant_preference_q16"])
    variant_price_elasticity = parse_packed_ints(props["variant_price_elasticity_q16"])
    variant_wealth_delta = parse_packed_ints(props["variant_class_wealth_elasticity_delta_q16"])
    variant_threshold_factor = parse_packed_ints(props["variant_class_savings_threshold_factor_q16"])
    variant_env_curves = parse_packed_strings(props["variant_preference_env_curve_ids"])
    variant_component_offsets = parse_packed_ints(props["variant_component_offsets"])
    component_good_ids = parse_packed_strings(props["component_good_ids"])
    component_qty = parse_packed_ints(props["component_qty_per_need"])

    # Unpack into structured per-need -> per-variant list
    structured = []
    for n_idx, need_id in enumerate(need_ids):
        vb, ve = need_variant_offsets[n_idx], need_variant_offsets[n_idx + 1]
        variants = []
        for v_idx in range(vb, ve):
            cb, ce = variant_component_offsets[v_idx], variant_component_offsets[v_idx + 1]
            variants.append({
                "id": variant_ids[v_idx],
                "pref": variant_preference[v_idx],
                "elast": variant_price_elasticity[v_idx],
                "wealth_delta": variant_wealth_delta[v_idx],
                "threshold_factor": variant_threshold_factor[v_idx],
                "env_curve": variant_env_curves[v_idx],
                "goods": component_good_ids[cb:ce],
                "qtys": component_qty[cb:ce],
            })
        # Ensure fine_clothing exists as high-tier clothing variant (idempotent)
        if need_id == "clothing":
            has_fine = any(tuple(v["goods"]) == ("fine_clothing",) for v in variants)
            if not has_fine:
                ref_clothing = next((v for v in variants if tuple(v["goods"]) == ("clothing",)), variants[-1])
                ref_fur = next((v for v in variants if tuple(v["goods"]) == ("fur",)), ref_clothing)
                threshold = ref_fur["threshold_factor"] if ref_fur["threshold_factor"] > 0 else 35144
                variants.append({
                    "id": "clothing_fine_clothing",
                    "pref": 65536,
                    "elast": ref_clothing["elast"],
                    "wealth_delta": ref_clothing["wealth_delta"],
                    "threshold_factor": threshold,
                    "env_curve": "warm_cloth_preference",
                    "goods": ["fine_clothing"],
                    "qtys": [1000],
                })
        # Ensure copper_tools exists between chipped_stone_tools and bronze_tools (idempotent)
        if need_id == "work_equipment":
            has_copper = any(tuple(v["goods"]) == ("copper_tools",) for v in variants)
            if not has_copper:
                ref_bronze = next((v for v in variants if tuple(v["goods"]) == ("bronze_tools",)), variants[-1])
                insert_idx = next(
                    (i for i, v in enumerate(variants) if tuple(v["goods"]) == ("bronze_tools",)),
                    len(variants),
                )
                variants.insert(insert_idx, {
                    "id": "work_equipment_copper_tools",
                    "pref": ref_bronze["pref"],
                    "elast": ref_bronze["elast"],
                    "wealth_delta": ref_bronze["wealth_delta"],
                    "threshold_factor": ref_bronze["threshold_factor"],
                    "env_curve": ref_bronze["env_curve"],
                    "goods": ["copper_tools"],
                    "qtys": [1000],
                })
        structured.append((need_id, variants))

    # Rebuild flat arrays with new columns
    new_need_variant_offsets = [0]
    new_variant_ids: List[str] = []
    new_variant_pref: List[int] = []
    new_variant_elast: List[int] = []
    new_variant_wealth_delta: List[int] = []
    new_variant_threshold_factor: List[int] = []
    new_variant_service: List[int] = []
    new_variant_grade: List[int] = []
    new_variant_bonus_needs: List[str] = []
    new_variant_bonus_ratio: List[int] = []
    new_variant_bonus_grade: List[int] = []
    new_variant_env_curves: List[str] = []
    new_variant_component_offsets = [0]
    new_component_good_ids: List[str] = []
    new_component_qty: List[int] = []

    signatures: Dict[Tuple[str, Tuple[str, ...]], Tuple[Tuple[int, ...], int, int, str, int, int]] = {}

    for need_id, variants in structured:
        for v in variants:
            key = (need_id, tuple(v["goods"]))
            if key not in RULES:
                raise KeyError(f"Unmapped variant {key} in {path.name}")
            qty_override, service_f, grade_f, bonus_need, bonus_ratio_f, bonus_grade_f = RULES[key]
            qtys = list(qty_override) if qty_override is not None else list(v["qtys"])
            if len(qtys) != len(v["goods"]):
                raise ValueError(f"Qty length mismatch for {key} in {path.name}")
            service_q16 = q16(service_f)
            grade_q16 = q16(grade_f)
            bonus_ratio_q16 = q16(bonus_ratio_f)
            bonus_grade_q16 = q16(bonus_grade_f)

            new_variant_ids.append(v["id"])
            new_variant_pref.append(v["pref"])
            new_variant_elast.append(v["elast"])
            new_variant_wealth_delta.append(v["wealth_delta"])
            new_variant_threshold_factor.append(v["threshold_factor"])
            new_variant_service.append(service_q16)
            new_variant_grade.append(grade_q16)
            new_variant_bonus_needs.append(bonus_need)
            new_variant_bonus_ratio.append(bonus_ratio_q16)
            new_variant_bonus_grade.append(bonus_grade_q16)
            new_variant_env_curves.append(v["env_curve"])
            new_component_good_ids.extend(v["goods"])
            new_component_qty.extend(qtys)
            new_variant_component_offsets.append(len(new_component_good_ids))

            sig = (tuple(qtys), service_q16, grade_q16, bonus_need, bonus_ratio_q16, bonus_grade_q16)
            if key in signatures and signatures[key] != sig:
                raise ValueError(f"Duplicate variant mismatch for {key} in {path.name}")
            signatures[key] = sig
        new_need_variant_offsets.append(len(new_variant_ids))

    if len(new_component_good_ids) > 128:
        raise ValueError(f"{path.name}: component count {len(new_component_good_ids)} exceeds 128")

    props["need_variant_offsets"] = fmt_packed_i32(new_need_variant_offsets)
    props["variant_ids"] = fmt_packed_strings(new_variant_ids)
    props["variant_preference_q16"] = fmt_packed_i32(new_variant_pref)
    props["variant_price_elasticity_q16"] = fmt_packed_i32(new_variant_elast)
    props["variant_class_wealth_elasticity_delta_q16"] = fmt_packed_i32(new_variant_wealth_delta)
    props["variant_class_savings_threshold_factor_q16"] = fmt_packed_i32(new_variant_threshold_factor)
    props["variant_service_q16"] = fmt_packed_i32(new_variant_service)
    props["variant_satisfaction_grade_q16"] = fmt_packed_i32(new_variant_grade)
    props["variant_bonus_need_ids"] = fmt_packed_strings(new_variant_bonus_needs)
    props["variant_bonus_ratio_q16"] = fmt_packed_i32(new_variant_bonus_ratio)
    props["variant_bonus_grade_q16"] = fmt_packed_i32(new_variant_bonus_grade)
    props["variant_preference_env_curve_ids"] = fmt_packed_strings(new_variant_env_curves)
    props["variant_component_offsets"] = fmt_packed_i32(new_variant_component_offsets)
    props["component_good_ids"] = fmt_packed_strings(new_component_good_ids)
    props["component_qty_per_need"] = fmt_packed_i64(new_component_qty)

    ordered_keys = [
        "script", "id", "display_name", "need_ids", "priorities",
        "base_qty_per_person", "wealth_elasticity_q16", "wealth_min_q16",
        "wealth_max_q16", "price_quantity_elasticity_q16",
        "price_quantity_floor_q16", "quantity_env_curve_ids",
        "need_variant_offsets", "variant_ids", "variant_preference_q16",
        "variant_price_elasticity_q16",
        "variant_class_wealth_elasticity_delta_q16",
        "variant_class_savings_threshold_factor_q16",
        "variant_service_q16", "variant_satisfaction_grade_q16",
        "variant_bonus_need_ids", "variant_bonus_ratio_q16",
        "variant_bonus_grade_q16", "variant_preference_env_curve_ids",
        "variant_component_offsets", "component_good_ids",
        "component_qty_per_need",
    ]
    for k in prop_order:
        if k not in ordered_keys:
            ordered_keys.append(k)

    out_lines = list(header_lines)
    for k in ordered_keys:
        if k in props:
            out_lines.append(f"{k} = {props[k]}")
    path.write_text("\n".join(out_lines) + "\n", encoding="utf-8", newline="\n")
    return signatures


def main() -> int:
    repo_root = Path(__file__).resolve().parents[2]
    plan_dir = repo_root / "Project" / "project-keynes" / "data" / "economy" / "consumption_plans"
    files = sorted(plan_dir.glob("*.tres"))
    if len(files) != 12:
        print(f"Expected 12 consumption plans, found {len(files)}", file=sys.stderr)
        return 1

    global_sigs: Dict[Tuple[str, Tuple[str, ...]], Tuple[Tuple[int, ...], int, int, str, int, int]] = {}
    for f in files:
        sigs = process_plan(f)
        for k, v in sigs.items():
            if k in global_sigs and global_sigs[k] != v:
                print(f"Cross-plan mismatch for {k} in {f.name}", file=sys.stderr)
                return 1
            global_sigs[k] = v
        print(f"Updated {f.name}: {len(sigs)} distinct variants verified")

    print(f"All {len(files)} consumption plans updated and cross-verified ({len(global_sigs)} unique need-variant pairs).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
