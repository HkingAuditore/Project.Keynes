#!/usr/bin/env python3
"""Tests for tools/ci/check_no_git_lfs.py and tools/audio/soundbank_release.py.

Follows AGENTS.md rule 6: every gate/validator is tested with inputs it must refuse.
"""
from __future__ import annotations

import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "ci"))
sys.path.insert(0, str(ROOT / "tools" / "audio"))

import check_no_git_lfs  # noqa: E402
import soundbank_release  # noqa: E402


class TestNoGitLfsGate(unittest.TestCase):
    def test_refuses_lfs_attributes(self) -> None:
        bad_cases = [
            "*.bank filter=lfs diff=lfs merge=lfs -text\n",
            "Audio/ProjectKeynes/Build/**/*.bank filter=lfs\n",
            "*.bin diff=lfs\n",
            "*.wav merge=lfs\n",
            "*.bank FILTER=LFS\n",
        ]
        for text in bad_cases:
            with self.subTest(text=text):
                errors = check_no_git_lfs.validate_gitattributes_text(".gitattributes", text)
                self.assertTrue(errors, f"Expected refusal for: {text!r}")

    def test_allows_comments_and_normal_gitattributes(self) -> None:
        clean = (
            "# Auto detect text files\n"
            "# Do NOT add filter=lfs here\n"
            "* text=auto\n"
            "*.cmd text eol=crlf\n"
            "*.sh text eol=lf\n"
        )
        self.assertEqual(check_no_git_lfs.validate_gitattributes_text(".gitattributes", clean), [])

    def test_refuses_tracked_fmod_bank_paths(self) -> None:
        bad_paths = [
            "Audio/ProjectKeynes/Build/Desktop/Master.bank",
            "Audio/ProjectKeynes/Build/HTML5/Music_stone.bank",
            "Audio/ProjectKeynes/Build/Mobile/UI.bank",
            "Project/project-keynes/assets/audio/banks/Desktop/Master.bank",
            "Project/project-keynes/assets/audio/banks/Mobile/Music.bank",
        ]
        for path in bad_paths:
            with self.subTest(path=path):
                errors = check_no_git_lfs.validate_tracked_paths([path])
                self.assertTrue(errors, f"Expected refusal for tracked bank: {path}")

    def test_allows_non_bank_audio_files(self) -> None:
        ok_paths = [
            "Audio/ProjectKeynes/ProjectKeynes.fspro",
            "Project/project-keynes/assets/audio/native/ui/click_1.ogg",
            "docs/build-from-source.md",
        ]
        self.assertEqual(check_no_git_lfs.validate_tracked_paths(ok_paths), [])

    def test_refuses_lfs_pointer_bytes(self) -> None:
        pointer = (
            b"version https://git-lfs.github.com/spec/v1\n"
            b"oid sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\n"
            b"size 12345\n"
        )
        self.assertTrue(check_no_git_lfs.is_lfs_pointer_bytes(pointer))
        self.assertFalse(check_no_git_lfs.is_lfs_pointer_bytes(b"RIFF\x00\x00\x00\x00FEV "))


class TestSoundbankReleaseValidators(unittest.TestCase):
    def test_refuses_non_riff_or_lfs_pointer_bank_header(self) -> None:
        pointer = b"version https://git-lfs.github.com/spec/v1\noid sha256:abc\nsize 10\n"
        with self.assertRaises(ValueError):
            soundbank_release.validate_bank_header("Desktop/Master.bank", pointer)
        with self.assertRaises(ValueError):
            soundbank_release.validate_bank_header("Desktop/Master.bank", b"NOT_A_BANK")
        # Valid RIFF header passes.
        soundbank_release.validate_bank_header("Desktop/Master.bank", b"RIFF1234")

    def test_refuses_unsafe_or_unexpected_archive_paths(self) -> None:
        bad_members = [
            "../evil.bank",
            "/etc/passwd",
            "Audio/ProjectKeynes/Build/Desktop/../../evil.bank",
            "Audio\\ProjectKeynes\\Build\\Desktop\\Master.bank",
            "Audio/ProjectKeynes/Build/Desktop/unexpected.bank",
            "README.md",
        ]
        for member in bad_members:
            with self.subTest(member=member):
                with self.assertRaises(ValueError):
                    soundbank_release.validate_archive_member_path(member)

    def test_refuses_incomplete_or_bad_sha_archive(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            archive = tmp_path / "bad.zip"
            with zipfile.ZipFile(archive, "w") as zf:
                zf.writestr("Audio/ProjectKeynes/Build/Desktop/Master.bank", b"RIFF1234")
            # Incomplete archive must be refused.
            with self.assertRaises(ValueError):
                soundbank_release.extract_archive_safe(archive, tmp_path / "out")
            # Bad SHA256 must be refused.
            with self.assertRaises(ValueError):
                soundbank_release.extract_archive_safe(archive, tmp_path / "out", expected_sha256="0" * 64)


if __name__ == "__main__":
    unittest.main()
