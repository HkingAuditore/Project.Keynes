import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import ota_tool  # noqa: E402


class OtaToolGateTests(unittest.TestCase):
    def test_safe_patch_filename_accepts_valid(self):
        self.assertTrue(ota_tool.is_safe_patch_filename("patch-0.5.1.pck"))
        self.assertTrue(ota_tool.is_safe_patch_filename("win64_patch_12.pck"))

    def test_safe_patch_filename_refuses_unsafe_inputs(self):
        for bad in [
            "",
            ".hidden.pck",
            "../escape.pck",
            "sub/patch.pck",
            "sub\\patch.pck",
            "patch.exe",
            "patch.pck.exe",
            "a" * 130 + ".pck",
            "patch with space.pck",
        ]:
            with self.subTest(bad=bad):
                self.assertFalse(ota_tool.is_safe_patch_filename(bad))

    def test_abi_gate_refuses_empty_or_mismatch(self):
        with self.assertRaises(ValueError):
            ota_tool.validate_abi_gate("", "abc")
        with self.assertRaises(ValueError):
            ota_tool.validate_abi_gate("abc", "")
        with self.assertRaises(ValueError):
            ota_tool.validate_abi_gate("aaa", "bbb")
        # Same ABI passes
        ota_tool.validate_abi_gate("samehash", "samehash")

    def test_compute_diff_files_detects_new_and_modified(self):
        base = {"res://a.gd": "h1", "res://b.gd": "h2"}
        curr = {"res://a.gd": "h1", "res://b.gd": "h2_changed", "res://c.gd": "h3"}
        self.assertEqual(ota_tool.compute_diff_files(base, curr), ["res://b.gd", "res://c.gd"])

    def test_expand_imported_artifacts_collects_imported_target(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            (root / "assets").mkdir()
            (root / ".godot" / "imported").mkdir(parents=True)
            imp_target = root / ".godot" / "imported" / "icon.ctex"
            imp_target.write_bytes(b"ctex")
            imp_file = root / "assets" / "icon.png.import"
            imp_file.write_text('path="res://.godot/imported/icon.ctex"\n', encoding="utf-8")

            entries = ota_tool.expand_imported_artifacts(root, ["res://assets/icon.png.import"])
            pck_paths = [e["pck_path"] for e in entries]
            self.assertIn("res://assets/icon.png.import", pck_paths)
            self.assertIn("res://.godot/imported/icon.ctex", pck_paths)


if __name__ == "__main__":
    unittest.main()
