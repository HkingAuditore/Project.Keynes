"""Static audit for the Material Studio catalogue.

This deliberately checks ownership and wiring without loading Godot.  It catches
the two failures that make a panel entry misleading: a missing source/shader and
an asset that has no runtime registration.  Runtime-only passes may remain in the
catalogue for lookup, but must opt out of the Studio tree with studio_visible=false.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "Project" / "project-keynes"
CATALOG = PROJECT / "scripts" / "rendering" / "material_catalog.gd"
MATERIALS = PROJECT / "materials"
SCRIPTS = PROJECT / "scripts"


def catalog_entries() -> dict[str, dict[str, str]]:
    text = CATALOG.read_text(encoding="utf-8")
    entries: dict[str, dict[str, str]] = {}
    for block in re.findall(r"\{(.*?)\n\t\},", text, re.S):
        match = re.search(r'"id"\s*:\s*&"([^"]+)"', block)
        if not match:
            continue
        normalized: dict[str, str] = {}
        for key, quoted, raw in re.findall(
            r'"(material_path|shader_path|studio_visible)"\s*:\s*(?:"([^"]+)"|([^,\n]+))', block
        ):
            normalized[key] = quoted if quoted else raw.strip()
        entries[match.group(1)] = normalized
    return entries


def runtime_ids() -> set[str]:
    ids: set[str] = set()
    pattern = re.compile(r'(?:register_runtime_material|create_runtime_material)\(\s*&"([^"]+)"')
    for path in SCRIPTS.rglob("*.gd"):
        ids.update(pattern.findall(path.read_text(encoding="utf-8", errors="ignore")))
    return ids


def main() -> int:
    entries = catalog_entries()
    errors: list[str] = []
    for material_id, entry in entries.items():
        material_path = entry.get("material_path", "").replace("res://", "")
        shader_path = entry.get("shader_path", "").replace("res://", "")
        if not material_path or not (PROJECT / material_path).is_file():
            errors.append(f"{material_id}: missing material {material_path}")
        if not shader_path or not (PROJECT / shader_path).is_file():
            errors.append(f"{material_id}: missing shader {shader_path}")

    catalog_materials = {
        Path(entry.get("material_path", "").replace("res://", "")).name
        for entry in entries.values()
        if entry.get("material_path")
    }
    for material in MATERIALS.glob("*.tres"):
        if material.name not in catalog_materials:
            errors.append(f"uncatalogued material resource: {material.name}")

    registered = runtime_ids()
    for material_id, entry in entries.items():
        if entry.get("studio_visible", "true") == "false":
            continue
        if material_id not in registered:
            errors.append(f"{material_id}: Studio-visible material has no runtime registration")

    if errors:
        for error in errors:
            print(f"ERROR {error}")
        return 1
    print(f"material catalog OK: {len(entries)} entries, {len(registered)} registered runtime ids")
    return 0


if __name__ == "__main__":
    sys.exit(main())
