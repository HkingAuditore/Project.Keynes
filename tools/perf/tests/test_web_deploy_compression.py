import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

from tools import deploy_cloud as deploy

REPO_ROOT = Path(__file__).resolve().parents[3]
RECEIVER_PS1 = REPO_ROOT / "tools" / "remote" / "pk_web_receiver.ps1"


class WebDeployCompressionTests(unittest.TestCase):
    def test_sidecar_mode_validation_and_refusals(self):
        self.assertEqual(deploy.normalize_sidecar_mode("none"), "none")
        self.assertEqual(deploy.normalize_sidecar_mode("br"), "br")
        self.assertEqual(deploy.normalize_sidecar_mode("ALL"), "all")
        self.assertEqual(deploy.normalize_sidecar_mode(False), "none")
        self.assertEqual(deploy.normalize_sidecar_mode(True), "all")
        for bad in ("", "auto", "gz", "brotli", "../br", None, 123):
            with self.assertRaises(ValueError):
                deploy.normalize_sidecar_mode(bad)

        self.assertEqual(deploy.resolve_sidecar_mode("auto", False, {"url_rewrite": True}), "br")
        self.assertEqual(deploy.resolve_sidecar_mode("auto", False, {"url_rewrite": False}), "none")
        self.assertEqual(deploy.resolve_sidecar_mode("auto", False, {"url_rewrite": "true"}), "none")
        self.assertEqual(deploy.resolve_sidecar_mode("auto", False, None), "none")
        self.assertEqual(deploy.resolve_sidecar_mode("none", True, {"url_rewrite": False}), "all")
        self.assertEqual(deploy.resolve_sidecar_mode("br", False, None), "br")
        for bad in ("", "gzip", "invalid", None):
            with self.assertRaises(ValueError):
                deploy.resolve_sidecar_mode(bad, False, None)

    def test_collect_and_zip_sidecar_policies(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "WebBuild"
            root.mkdir()
            (root / "ProjectKeynes.html").write_bytes(b"<html></html>")
            (root / "ProjectKeynes.pck").write_bytes(b"GDPC" + b"\x00" * 64)
            (root / "ProjectKeynes.pck.br").write_bytes(b"br-data")
            (root / "ProjectKeynes.pck.gz").write_bytes(b"gz-data")
            (root / "ProjectKeynes.wasm").write_bytes(b"\x00asm" * 32)
            (root / "ProjectKeynes.wasm.br").write_bytes(b"wasm-br")
            (root / "ProjectKeynes.wasm.gz").write_bytes(b"wasm-gz")
            (root / ".hidden").write_bytes(b"skip")

            names_none = [p.name for p in deploy.collect(root, "none")]
            self.assertNotIn("ProjectKeynes.pck.br", names_none)
            self.assertNotIn("ProjectKeynes.pck.gz", names_none)
            self.assertNotIn(".hidden", names_none)
            self.assertIn("ProjectKeynes.pck", names_none)

            names_br = [p.name for p in deploy.collect(root, "br")]
            self.assertIn("ProjectKeynes.pck.br", names_br)
            self.assertIn("ProjectKeynes.wasm.br", names_br)
            self.assertNotIn("ProjectKeynes.pck.gz", names_br)
            self.assertNotIn("ProjectKeynes.wasm.gz", names_br)

            names_all = [p.name for p in deploy.collect(root, "all")]
            self.assertIn("ProjectKeynes.pck.br", names_all)
            self.assertIn("ProjectKeynes.pck.gz", names_all)

            out_zip = Path(tmp) / "out.zip"
            count, _, _ = deploy.build_zip(root, out_zip, level=6, sidecars="br")
            self.assertEqual(count, len(names_br))
            with zipfile.ZipFile(out_zip, "r") as zf:
                self.assertEqual(zf.getinfo("ProjectKeynes.wasm.br").compress_type, zipfile.ZIP_STORED)
                self.assertEqual(zf.getinfo("ProjectKeynes.wasm").compress_type, zipfile.ZIP_DEFLATED)

            empty_dir = Path(tmp) / "empty"
            empty_dir.mkdir()
            (empty_dir / "ProjectKeynes.html").write_bytes(b"<html></html>")
            with self.assertRaises(SystemExit):
                deploy.build_zip(empty_dir, Path(tmp) / "bad.zip", level=6, sidecars="none")

    def test_iis_receiver_web_config_templates_and_refusal(self):
        for mode in ("base", "rewrite"):
            res = subprocess.run(
                ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
                 "-File", str(RECEIVER_PS1), "-PrintWebConfig", mode],
                check=True, capture_output=True, text=True,
            )
            xml_text = res.stdout.strip()
            root = ET.fromstring(xml_text)
            self.assertEqual(root.tag, "configuration")
            self.assertIn("Cross-Origin-Opener-Policy", xml_text)
            self.assertIn("Cross-Origin-Embedder-Policy", xml_text)
            self.assertIn('fileExtension=".wasm" mimeType="application/wasm"', xml_text)
            self.assertIn('path="world_visuals.pck"', xml_text)
            self.assertIn("public, max-age=31536000, immutable", xml_text)
            self.assertNotIn("<httpCompression", xml_text)
            if mode == "base":
                self.assertNotIn("<rewrite>", xml_text)
            else:
                self.assertIn("<rewrite>", xml_text)
                self.assertIn("PK Serve Precompressed Brotli", xml_text)
                self.assertIn("PK Sidecar MIME wasm", xml_text)
                self.assertIn("RESPONSE_Content_Encoding", xml_text)
                self.assertIn("RESPONSE_Vary", xml_text)

        bad = subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
             "-File", str(RECEIVER_PS1), "-PrintWebConfig", "bogus"],
            capture_output=True, text=True,
        )
        self.assertNotEqual(bad.returncode, 0)

    def test_build_web_defaults_on_and_prelink_captures_present(self):
        build = (REPO_ROOT / "scripts" / "Build-Web.cmd").read_text("utf8")
        self.assertIn('if /i not "%PK_WEB_SPLIT_WORLD%"=="0"', build)
        self.assertIn('if /i not "%PK_WEB_FRONT_MENU%"=="0"', build)
        self.assertIn('PK_WEB_SKIP_PRELINK', build)
        self.assertTrue((REPO_ROOT / "tools" / "web" / "prelink" / "pk_desktop.json").is_file())
        self.assertTrue((REPO_ROOT / "tools" / "web" / "prelink" / "pk_mobile.json").is_file())

    def test_shell_preload_injection_idempotent_and_safe(self):
        from tools import patch_web_shell as shell
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "ProjectKeynes.wasm").write_bytes(b"w")
            (root / "ProjectKeynes.side.wasm").write_bytes(b"s")
            (root / "libdots_ext.web.template_release.wasm32.wasm").write_bytes(b"e")
            (root / "ProjectKeynes.pck").write_bytes(b"p")
            (root / "evil.wasm").write_bytes(b"x")
            html = "<html><head><title>T</title></head><body></body></html>"
            patched, names = shell.inject_preloads(root, html)
            self.assertEqual(len(names), 4)
            self.assertIn('href="ProjectKeynes.side.wasm" crossorigin>', patched)
            self.assertIn('href="libdots_ext.web.template_release.wasm32.wasm" crossorigin>', patched)
            self.assertNotIn("evil.wasm", patched)
            # Idempotent second call
            again, names2 = shell.inject_preloads(root, patched)
            self.assertEqual(again, patched)
            self.assertEqual(names2, [])
            # Missing </head> refused cleanly (unchanged)
            no_head, names3 = shell.inject_preloads(root, "<html><body></body></html>")
            self.assertEqual(no_head, "<html><body></body></html>")
            self.assertEqual(names3, [])


if __name__ == "__main__":
    unittest.main()
