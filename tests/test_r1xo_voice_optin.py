"""Regression guard for opt-in r1xo 3.19 OOB voice relay (sv_r1xo_voice)."""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class R1xoVoiceOptInTests(unittest.TestCase):
    def test_sv_r1xo_voice_registered_default_off_and_gates_snapshot(self):
        sv_main = (ROOT / "src" / "sv_main.c").read_text(encoding="utf-8", errors="replace")
        sv_snap = (ROOT / "src" / "sv_snapshot.c").read_text(encoding="utf-8", errors="replace")
        server_h = (ROOT / "src" / "server.h").read_text(encoding="utf-8", errors="replace")

        self.assertIn("extern cvar_t* sv_r1xo_voice;", server_h)
        self.assertRegex(
            sv_main,
            r'sv_r1xo_voice\s*=\s*Cvar_RegisterBool\(\s*"sv_r1xo_voice"\s*,\s*qfalse',
        )
        self.assertIn("!CODOL_ActiveBuildProfile()->uses_gvoice", sv_snap)
        self.assertIn("sv_r1xo_voice->boolean && sv_voice && sv_voice->boolean", sv_snap)
        self.assertIn("SV_SendClientVoiceData(c);", sv_snap)


if __name__ == "__main__":
    unittest.main()
