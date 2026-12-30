"""Tests for check_dawn_chapters.py including all refused inputs."""

from __future__ import annotations

import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_dawn_chapters as guard


VALID_DAWN_GD = """extends RefCounted
const CHECKPOINTS := ["opening", "work"]
const STEPS := [
\t["home", "clock"],
\t["population", "build"],
]
const REQUIRED_BUILDINGS := ["warrior_lodge"]
const REQUIRED_TECHNOLOGIES := ["tech.early_knowledge_institution"]
const REQUIRED_UNITS := ["conscript"]
const CHAPTER_SPECS := [
\t{"key": "opening", "warmup_days": 0},
\t{"key": "work", "warmup_days": 0, "founding": true},
]
"""


def _make_repo(root: Path, dawn_gd: str = VALID_DAWN_GD) -> Path:
    project = root / "Project/project-keynes"
    (project / "scripts/game").mkdir(parents=True, exist_ok=True)
    (project / "scripts/game/dawn_chapters.gd").write_text(dawn_gd, encoding="utf-8")
    (project / "data/economy/buildings").mkdir(parents=True, exist_ok=True)
    (project / "data/economy/buildings/warrior_lodge.tres").write_text("[gd_resource]\n", encoding="utf-8")
    (project / "data/technology").mkdir(parents=True, exist_ok=True)
    (project / "data/technology/technology_network.json").write_text(
        json.dumps({"technologies": [{"id": "tech.early_knowledge_institution"}]}),
        encoding="utf-8",
    )
    (project / "data/military").mkdir(parents=True, exist_ok=True)
    (project / "data/military/military_catalog.json").write_text(
        json.dumps({"units": [{"id": "conscript"}]}),
        encoding="utf-8",
    )
    return root


class DawnChaptersGuardTests(unittest.TestCase):
    def test_live_repo_passes(self) -> None:
        self.assertEqual(guard.validate_dawn_chapters(), [])

    def test_valid_fixture_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(guard.validate_dawn_chapters(_make_repo(Path(tmp))), [])

    def test_refuses_prebaked_pksv(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = _make_repo(Path(tmp))
            stale = repo / "Project/project-keynes/data/world/dawn/work/autosave.pksv"
            stale.parent.mkdir(parents=True, exist_ok=True)
            stale.write_bytes(b"PKSV")
            errors = guard.validate_dawn_chapters(repo)
            self.assertTrue(any("Pre-baked tutorial save is forbidden" in e for e in errors), errors)

    def test_refuses_missing_building(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            bad = VALID_DAWN_GD.replace("warrior_lodge", "nonexistent_building")
            errors = guard.validate_dawn_chapters(_make_repo(Path(tmp), bad))
            self.assertTrue(any("missing building 'nonexistent_building'" in e for e in errors), errors)

    def test_refuses_unknown_technology(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            bad = VALID_DAWN_GD.replace("tech.early_knowledge_institution", "tech.unknown.foo")
            errors = guard.validate_dawn_chapters(_make_repo(Path(tmp), bad))
            self.assertTrue(any("unknown technology 'tech.unknown.foo'" in e for e in errors), errors)

    def test_refuses_unknown_unit(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            bad = VALID_DAWN_GD.replace("conscript", "space_marine")
            errors = guard.validate_dawn_chapters(_make_repo(Path(tmp), bad))
            self.assertTrue(any("unknown military unit 'space_marine'" in e for e in errors), errors)

    def test_refuses_mismatched_chapter_specs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            bad = VALID_DAWN_GD.replace('{"key": "work", "warmup_days": 0, "founding": true},', "")
            errors = guard.validate_dawn_chapters(_make_repo(Path(tmp), bad))
            self.assertTrue(any("CHAPTER_SPECS keys" in e for e in errors), errors)


if __name__ == "__main__":
    unittest.main()
