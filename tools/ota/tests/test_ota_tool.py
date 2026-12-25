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

    def test_build_native_manifest_accepts_and_refuses_bad_inputs(self):
        with tempfile.TemporaryDirectory() as td:
            exp = Path(td)
            (exp / "ProjectKeynes.exe").write_bytes(b"exe")
            (exp / "dots_ext.dll").write_bytes(b"dll")
            (exp / "README.txt").write_text("skip me", encoding="utf-8")

            m = ota_tool.build_native_manifest_dict(
                exp, "0.5.0", 500, "windows-x64", "ProjectKeynes.exe", "https://cdn.example.com"
            )
            paths = [f["path"] for f in m["files"]]
            self.assertEqual(paths, ["ProjectKeynes.exe", "dots_ext.dll"])

            # Refuse unsafe entrypoint
            with self.assertRaises(ValueError):
                ota_tool.build_native_manifest_dict(
                    exp, "0.5.0", 500, "windows-x64", "../evil.exe", "https://cdn.example.com"
                )
            # Refuse missing entrypoint
            with self.assertRaises(ValueError):
                ota_tool.build_native_manifest_dict(
                    exp, "0.5.0", 500, "windows-x64", "Missing.exe", "https://cdn.example.com"
                )
            # Refuse non-positive version_code
            with self.assertRaises(ValueError):
                ota_tool.build_native_manifest_dict(
                    exp, "0.5.0", 0, "windows-x64", "ProjectKeynes.exe", "https://cdn.example.com"
                )


if __name__ == "__main__":
    unittest.main()
