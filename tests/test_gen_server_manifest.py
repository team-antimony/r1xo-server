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

    def test_scripts_tree_hash_and_listen_server_parity(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            srv = tmp_path / "server"
            lst = tmp_path / "listen"
            for base, bin_name in ((srv, "r1xo_dedrun.exe"), (lst, "r1xo-listen.dll")):
                (base / "bin").mkdir(parents=True)
                (base / "bin" / bin_name).write_bytes(f"MZ-{bin_name}".encode())
                (base / "scripts" / "overlay319").mkdir(parents=True)
                (base / "scripts" / "r1xo").mkdir(parents=True)
                (base / "scripts" / "overlay319" / "war.gsc").write_bytes(b"// war 319\n")
                (base / "scripts" / "r1xo" / "_r1xo_main.gsc").write_bytes(b"// main\n")
                (base / "config").mkdir(parents=True)
                (base / "config" / "server.cfg").write_bytes(b"set sv_hostname test\n")
                (base / "data" / "base" / "main").mkdir(parents=True)
                (base / "data" / "base" / "main" / "r1xo_svr_scripts.iwd").write_bytes(b"PK\x03\x04iwd")
                (base / "data" / "base" / "main" / "botnames.txt").write_bytes(b"Bot1\n")
                (base / "data" / "base" / "main" / "server.cfg").write_bytes(b"set sv_hostname test\n")

            # README*.md under scripts/ must be ignored so server & listen stay identical
            (srv / "scripts" / "README.md").write_text("docs", encoding="utf-8")
            (lst / "scripts" / "r1xo" / "README-gsc.md").write_text("docs", encoding="utf-8")

            m_srv = gm.generate_manifest(
                srv / "bin" / "r1xo_dedrun.exe",
                srv / "manifest.json",
                component="r1xo-server",
                version="0.10.1",
                profile="dedicated",
                rel_binary_path="bin/r1xo_dedrun.exe",
                git_sha="abcdef123456",
            )
            m_lst = gm.generate_manifest(
                lst / "bin" / "r1xo-listen.dll",
                lst / "manifest.json",
                component="r1xo-listen",
                version="0.10.1",
                profile="listen",
                rel_binary_path="bin/r1xo-listen.dll",
                git_sha="abcdef123456",
            )

            self.assertIn("scripts", m_srv)
            self.assertIn("scripts", m_lst)
            self.assertEqual(m_srv["scripts"]["tree_sha256"], m_lst["scripts"]["tree_sha256"])
            self.assertEqual(m_srv["scripts"]["file_count"], 6)
            self.assertEqual(
                m_srv["scripts"]["svr_scripts_iwd_sha256"],
                m_lst["scripts"]["svr_scripts_iwd_sha256"],
            )

            ok, msg, _ = gm.verify_manifest(
                lst / "manifest.json",
                expected_component="r1xo-listen",
                expected_version="0.10.1",
                expected_binary_name="r1xo-listen.dll",
                require_scripts=True,
            )
            self.assertTrue(ok, msg)

            # Tampering with a script fails verification
            (lst / "scripts" / "overlay319" / "war.gsc").write_bytes(b"// tampered\n")
            ok, msg, _ = gm.verify_manifest(
                lst / "manifest.json",
                expected_component="r1xo-listen",
                expected_version="0.10.1",
                expected_binary_name="r1xo-listen.dll",
                require_scripts=True,
            )
            self.assertFalse(ok)
            self.assertIn("scripts", msg.lower())

            # Restore and tamper with r1xo_svr_scripts.iwd
            (lst / "scripts" / "overlay319" / "war.gsc").write_bytes(b"// war 319\n")
            (lst / "data" / "base" / "main" / "r1xo_svr_scripts.iwd").write_bytes(b"PK\x03\x04bad")
            ok, msg, _ = gm.verify_manifest(
                lst / "manifest.json",
                expected_component="r1xo-listen",
                expected_version="0.10.1",
                expected_binary_name="r1xo-listen.dll",
                require_scripts=True,
            )
            self.assertFalse(ok)
            self.assertIn("iwd", msg.lower())


if __name__ == "__main__":
    unittest.main()
