"""Static guard for Dawn tutorial declarative chapters.

Enforces two invariants without needing Godot:
1. No pre-baked binary `.pksv` tutorial presets exist under `data/world/dawn/`.
2. Every building, technology, unit, and chapter spec declared in
   `scripts/game/dawn_chapters.gd` matches the current authored catalogs.
"""

from __future__ import annotations

import json
from pathlib import Path
import re
import sys

REPO_ROOT = Path(__file__).resolve().parents[2]


def _extract_string_array(source: str, const_name: str) -> list[str]:
    match = re.search(
        rf"const\s+{re.escape(const_name)}\s*:=\s*\[(.*?)\]",
        source,
        re.DOTALL,
    )
    if not match:
        return []
    return re.findall(r'"([^"]+)"', match.group(1))


def _extract_spec_keys(source: str) -> list[str]:
    match = re.search(
        r"const\s+CHAPTER_SPECS\s*:=\s*\[(.*?)\n\]",
        source,
        re.DOTALL,
    )
    if not match:
        return []
    return re.findall(r'"key"\s*:\s*"([^"]+)"', match.group(1))


def _extract_steps_count(source: str) -> int:
    match = re.search(
        r"const\s+STEPS\s*:=\s*\[(.*?)\n\]",
        source,
        re.DOTALL,
    )
    if not match:
        return 0
    return len(re.findall(r"\[[^\]]+\]", match.group(1)))


def _load_technology_ids(tech_network_path: Path) -> set[str]:
    data = json.loads(tech_network_path.read_text(encoding="utf-8"))
    ids: set[str] = set()
    for node in data.get("technologies", data.get("nodes", [])):
        if isinstance(node, dict) and isinstance(node.get("id"), str):
            ids.add(node["id"])
    return ids


def _load_unit_ids(military_catalog_path: Path) -> set[str]:
    data = json.loads(military_catalog_path.read_text(encoding="utf-8"))
    ids: set[str] = set()
    for unit in data.get("units", []):
        if isinstance(unit, dict) and isinstance(unit.get("id"), str):
            ids.add(unit["id"])
    return ids


def validate_dawn_chapters(repo_root: Path = REPO_ROOT) -> list[str]:
    errors: list[str] = []
    project = repo_root / "Project/project-keynes"
    dawn_dir = project / "data/world/dawn"
    if dawn_dir.exists():
        for pksv in sorted(dawn_dir.rglob("*.pksv")):
            rel = pksv.relative_to(repo_root).as_posix()
            errors.append(f"Pre-baked tutorial save is forbidden: {rel}")

    chapters_path = project / "scripts/game/dawn_chapters.gd"
    if not chapters_path.is_file():
        return errors + [f"Missing dawn_chapters.gd: {chapters_path}"]
    source = chapters_path.read_text(encoding="utf-8")

    checkpoints = _extract_string_array(source, "CHECKPOINTS")
    spec_keys = _extract_spec_keys(source)
    steps_count = _extract_steps_count(source)
    if not checkpoints:
        errors.append("CHECKPOINTS is missing or empty in dawn_chapters.gd")
    if spec_keys != checkpoints:
        errors.append(
            f"CHAPTER_SPECS keys {spec_keys} do not match CHECKPOINTS {checkpoints}"
        )
    if steps_count != len(checkpoints):
        errors.append(
            f"STEPS count ({steps_count}) does not match CHECKPOINTS count ({len(checkpoints)})"
        )

    buildings_dir = project / "data/economy/buildings"
    req_buildings = _extract_string_array(source, "REQUIRED_BUILDINGS")
    if not req_buildings:
        errors.append("REQUIRED_BUILDINGS is missing or empty in dawn_chapters.gd")
    for building_id in req_buildings:
        if not (buildings_dir / f"{building_id}.tres").is_file():
            errors.append(
                f"Dawn chapter references missing building '{building_id}' "
                f"(expected data/economy/buildings/{building_id}.tres)"
            )

    tech_path = project / "data/technology/technology_network.json"
    req_techs = _extract_string_array(source, "REQUIRED_TECHNOLOGIES")
    if not req_techs:
        errors.append("REQUIRED_TECHNOLOGIES is missing or empty in dawn_chapters.gd")
    elif not tech_path.is_file():
        errors.append(f"Missing technology catalog: {tech_path}")
    else:
        tech_ids = _load_technology_ids(tech_path)
        for tech_id in req_techs:
            if tech_id not in tech_ids:
                errors.append(
                    f"Dawn chapter references unknown technology '{tech_id}'"
                )

    mil_path = project / "data/military/military_catalog.json"
    req_units = _extract_string_array(source, "REQUIRED_UNITS")
    if not req_units:
        errors.append("REQUIRED_UNITS is missing or empty in dawn_chapters.gd")
    elif not mil_path.is_file():
        errors.append(f"Missing military catalog: {mil_path}")
    else:
        unit_ids = _load_unit_ids(mil_path)
        for unit_id in req_units:
            if unit_id not in unit_ids:
                errors.append(
                    f"Dawn chapter references unknown military unit '{unit_id}'"
                )

    return errors


def main() -> int:
    errors = validate_dawn_chapters()
    if errors:
        for err in errors:
            print(f"[FAIL] {err}", file=sys.stderr)
        return 1
    print("[PASS] check_dawn_chapters: declarative tutorial specs match catalogs and no pre-baked .pksv presets exist.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
