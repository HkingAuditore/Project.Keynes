#!/usr/bin/env python3
"""Unit tests for check_docs_hygiene.py, including required refusal cases."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_docs_hygiene as hygiene


def _write(root: Path, rel: str, content: str) -> None:
    p = root / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(content, encoding="utf-8")


def _seed_valid_repo(root: Path) -> None:
    _write(root, "README.md", "# Repo\nSee [docs](docs/README.md).\n")
    _write(root, "AGENTS.md", "# Agents\nSee [docs](docs/README.md).\n")
    _write(root, "docs/README.md", "# Docs\n- [Design](design/README.md)\n")
    _write(root, "docs/build-from-source.md", "# Build\n")
    _write(root, "docs/design/README.md", "# Game Design\n")
    _write(root, "docs/architecture/README.md", "# Arch\n")
    _write(root, "docs/architecture/feature-status.md", "# Status\n" + ("- ok\n" * 10))
    _write(root, "docs/architecture/feature-guides.md", "# Guides\n" + ("- ok\n" * 10))
    _write(root, "docs/systems/README.md", "# Systems\n")
    _write(root, "docs/guides/README.md", "# Guides\n")
    _write(root, "docs/plans/README.md", "# Plans\n")
    _write(root, "docs/plans/active-work.md", "# Plan\n\n> 状态：active\n")
    _write(root, "docs/archive/README.md", "# Archive\n")


class DocsHygieneTests(unittest.TestCase):
    def test_valid_minimal_repo_passes(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _seed_valid_repo(root)
            self.assertEqual(hygiene.run_all_checks(root), [])

    def test_refuses_broken_link(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _seed_valid_repo(root)
            _write(root, "docs/README.md", "# Docs\n- [Missing](design/does-not-exist.md)\n")
            violations = hygiene.run_all_checks(root)
            self.assertTrue(any("broken link" in v for v in violations), violations)

    def test_refuses_markdown_in_deprecated_dir(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _seed_valid_repo(root)
            _write(root, "docs/cpp-dots-runtime/legacy.md", "# Old\n")
            violations = hygiene.run_all_checks(root)
            self.assertTrue(any("deprecated directory" in v for v in violations), violations)

    def test_refuses_stray_file_in_docs_root(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _seed_valid_repo(root)
            _write(root, "docs/random-note.md", "# Stray\n")
            violations = hygiene.run_all_checks(root)
            self.assertTrue(any("stray markdown file" in v for v in violations), violations)

    def test_refuses_oversized_feature_status_and_guides(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _seed_valid_repo(root)
            _write(root, "docs/architecture/feature-status.md", "x\n" * (hygiene.FEATURE_STATUS_MAX_LINES + 1))
            _write(root, "docs/architecture/feature-guides.md", "x\n" * (hygiene.FEATURE_GUIDES_MAX_LINES + 1))
            violations = hygiene.run_all_checks(root)
            self.assertTrue(any("feature-status.md" in v and "exceeds cap" in v for v in violations), violations)
            self.assertTrue(any("feature-guides.md" in v and "exceeds cap" in v for v in violations), violations)

    def test_refuses_plan_without_status_header(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _seed_valid_repo(root)
            _write(root, "docs/plans/headless-plan.md", "# Some Plan\n\nNo metadata header here.\n")
            violations = hygiene.run_all_checks(root)
            self.assertTrue(any("missing `状态：`" in v for v in violations), violations)


if __name__ == "__main__":
    unittest.main()
