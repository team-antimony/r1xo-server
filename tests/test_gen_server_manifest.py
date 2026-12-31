#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Unit tests for tools/gen_server_manifest.py (r1xo_dedrun & r1-listen manifests)."""

import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))

import gen_server_manifest as gm  # noqa: E402


class TestServerManifest(unittest.TestCase):
    def test_generate_and_verify_roundtrip(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exe = root / "bin" / "r1xo_dedrun.exe"
            exe.parent.mkdir(parents=True, exist_ok=True)
            exe.write_bytes(b"MZ-test-dedrun-binary-0.9.1")
            manifest_path = root / "manifest.json"

            m = gm.generate_manifest(
                exe,
                manifest_path,
                component="r1xo-server",
                version="0.9.1",
                profile="dedicated",
                rel_binary_path="bin/r1xo_dedrun.exe",
                git_sha="abcdef123456",
            )
            self.assertEqual(m["schema"], 1)
            self.assertEqual(m["component"], "r1xo-server")
            self.assertEqual(m["binary"]["name"], "r1xo_dedrun.exe")

            ok, msg, _ = gm.verify_manifest(
                manifest_path,
                expected_component="r1xo-server",
                expected_version="0.9.1",
                expected_binary_name="r1xo_dedrun.exe",
            )
            self.assertTrue(ok, msg)

            # Renamed binary fails verification
            renamed = root / "bin" / "codoMP_319.exe"
            renamed.write_bytes(exe.read_bytes())
            ok, msg, _ = gm.verify_manifest(
                manifest_path,
                binary_path=renamed,
                expected_component="r1xo-server",
                expected_version="0.9.1",
                expected_binary_name="r1xo_dedrun.exe",
            )
            self.assertFalse(ok)
            self.assertIn("filename mismatch", msg.lower())

            # Version mismatch fails verification
            ok, msg, _ = gm.verify_manifest(
                manifest_path,
                expected_component="r1xo-server",
                expected_version="0.9.2",
                expected_binary_name="r1xo_dedrun.exe",
            )
            self.assertFalse(ok)
            self.assertIn("version mismatch", msg.lower())

            # Tampered binary bytes fail SHA-256 verification
            exe.write_bytes(b"MZ-TAMPERED-dedrun-binary-0")
            ok, msg, _ = gm.verify_manifest(
                manifest_path,
                expected_component="r1xo-server",
                expected_version="0.9.1",
                expected_binary_name="r1xo_dedrun.exe",
            )
            self.assertFalse(ok)
            self.assertIn("sha-256 mismatch", msg.lower())

            # Tampered version_hash fails verification
            exe.write_bytes(b"MZ-test-dedrun-binary-0.9.1")
            data = json.loads(manifest_path.read_text(encoding="utf-8"))
            data["version_hash"] = "0" * 64
            manifest_path.write_text(json.dumps(data), encoding="utf-8")
            ok, msg, _ = gm.verify_manifest(
                manifest_path,
                expected_component="r1xo-server",
                expected_version="0.9.1",
                expected_binary_name="r1xo_dedrun.exe",
            )
            self.assertFalse(ok)
            self.assertIn("version_hash", msg.lower())


if __name__ == "__main__":
    unittest.main()
