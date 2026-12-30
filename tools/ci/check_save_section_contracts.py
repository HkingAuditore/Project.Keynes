#!/usr/bin/env python3
"""Check the single descriptor for native daily save sections.

This is deliberately a contract check: it verifies ownership, version guards,
and the declared restore DAG. It does not pretend to prove C++ alias analysis.
"""
from __future__ import annotations
import argparse, json, re
from pathlib import Path
from cpp_source import read_cpp_source

ROOT = Path(__file__).resolve().parents[2]
REGISTRY = Path("tools/ci/cpp_save_section_contracts.json")
DOMAINS = frozenset("climate country economy military trigger effect modifier ideology "
                    "family technology host council annual".split())

def violations(root: Path) -> list[str]:
    data = json.loads((root / REGISTRY).read_text())
    rows = data.get("sections", [])
    errors: list[str] = []
    domains = [row.get("domain") for row in rows]
    if len(rows) != len(DOMAINS) or set(domains) != DOMAINS:
        errors.append(f"descriptor must contain {len(DOMAINS)} unique domains including council")
    tags = [row.get("tag") for row in rows]
    if any(not isinstance(row.get("version"), int) or row["version"] <= 0 for row in rows):
        errors.append("every section needs a positive integer version")
    if len(set(tags)) != len(set((row.get("tag"), row.get("owner")) for row in rows)):
        errors.append("same tag is used by incompatible owners")
    versions = {}
    for row in rows:
        tag = row.get("tag")
        if tag in versions and versions[tag] != row.get("version"):
            errors.append("same tag has inconsistent versions")
        versions[tag] = row.get("version")
    known = {row.get("owner") for row in rows}
    for row in rows:
        source = root / row["source"]
        if not source.exists():
            errors.append(f"missing save owner source {row['source']}")
        else:
            text = read_cpp_source(source)
            for token in row.get("tokens", []):
                if token not in text:
                    errors.append(f"{row['domain']} missing version/reject evidence: {token}")
        version_source = root / row.get("version_source", "")
        version_token = row.get("version_token")
        if not version_source.is_file():
            errors.append(f"{row['domain']} missing version source: {row.get('version_source', '')}")
        elif not isinstance(version_token, str) or not version_token:
            errors.append(f"{row['domain']} missing version token")
        else:
            version_text = (read_cpp_source(version_source)
                            if version_source.suffix in {".cpp", ".h", ".inc"}
                            else version_source.read_text(encoding="utf-8"))
            match = re.search(re.escape(version_token) + r"\s*(?:=|,)\s*(\d+)[uUlL]*\b",
                              version_text)
            if match is None:
                errors.append(f"{row['domain']} version token has no literal: {version_token}")
            elif int(match.group(1)) != row["version"]:
                errors.append(
                    f"{row['domain']} version mismatch: registry {row['version']} "
                    f"!= source {match.group(1)}")
        for dep in row.get("restore_after", []):
            if dep not in domains and dep not in known:
                errors.append(f"{row['domain']} dependency is not registered: {dep}")
    order = data.get("restore_order", [])
    positions = {name: i for i, name in enumerate(order)}
    for row in rows:
        if row["domain"] not in positions and row["domain"] not in {"family", "technology", "climate"}:
            errors.append(f"{row['domain']} missing restore order position")
        for dep in row.get("restore_after", []):
            if dep in positions and row["domain"] in positions and positions[dep] > positions[row["domain"]]:
                errors.append(f"restore order violation: {row['domain']} before {dep}")
    if len(order) != len(set(order)):
        errors.append("restore order contains duplicates")
    return errors

def main() -> int:
    parser = argparse.ArgumentParser(); parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args(); errors = violations(args.root)
    for error in errors: print(error)
    print(f"C++ save section contracts: {len(DOMAINS)} domains, {len(errors)} violations")
    return 1 if errors else 0

if __name__ == "__main__": raise SystemExit(main())
