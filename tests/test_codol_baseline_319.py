#!/usr/bin/env python3
"""Executable regression guards for AGENTS.md §2 protected 3.19 server baselines
and recent root-caused regressions.

SPDX-License-Identifier: AGPL-3.0-or-later
"""

from __future__ import annotations

import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import lint_gsc  # noqa: E402


def read_text(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8", errors="replace")


class ProtectedBaseline319Tests(unittest.TestCase):
    def test_weapon_camo_composed_format(self):
        inv = read_text("src/codol/snapshot/codol_qa_inventory.c")
        self.assertIn('"** %d %u 0"', inv, "composed 3.19 weapon string must put camo in slot 2 and 0 in slot 3")
        self.assertNotIn('"** %d 0 %u"', inv, "regressed composed weapon format putting camo in parent-assembly slot 3")

    def test_knife_lunge_copy_out(self):
        bridge = read_text("src/codol/r319/codol_319_pmweapon_bridge.c")
        self.assertIn("0x10000", bridge)
        self.assertIn("eps->meleeChargeYaw = ps->meleeChargeYaw;", bridge)
        self.assertIn("eps->meleeChargeDist = ps->meleeChargeDist;", bridge)
        self.assertIn("eps->meleeChargeTime = 0;", bridge)

    def test_hud_fonts_8_to_15_lockstep(self):
        asm = read_text("src/asmsource/_g_hudelem.asm")
        for idx in range(8, 16):
            self.assertIn(f"font{idx}", asm, f"missing font{idx} in _g_hudelem.asm")
        self.assertIn("0x10", asm)
        eng = read_text("src/codol/snapshot/codol_engine_state.c")
        self.assertIn("engine->font > 15", eng)

    def test_tdm_one_point_per_kill_and_score_bar(self):
        war = read_text("scripts/overlay319/maps/mp/gametypes/war.gsc")
        self.assertRegex(war, r'registerScoreLimitDvar\s*\(\s*level\.gameType\s*,\s*75\b')
        bar = read_text("scripts/overlay319/maps/mp/gametypes/_r1xo_score_bar319.gsc")
        self.assertIn("ui_scorelimit", bar)
        self.assertIn("ui_DMKillScore", bar)
        main = read_text("scripts/r1xo/maps/mp/gametypes/_r1xo_main.gsc")
        self.assertIn("_r1xo_score_bar319", main)

    def test_original_end_of_match_screen(self):
        hm = read_text("scripts/overlay319/maps/mp/gametypes/_hud_message.gsc")
        self.assertIn("matchresult_team_background", hm)
        self.assertIn("matchresult_team_background2", hm)
        self.assertIn("font8", hm)
        gl = read_text("scripts/overlay319/maps/mp/gametypes/_gamelogic.gsc")
        self.assertNotRegex(gl, r'visionSetNaked\s*\(\s*"mpOutro"')

    def test_kill_marker_sound_with_fallback(self):
        df = read_text("scripts/overlay319/maps/mp/gametypes/_damagefeedback.gsc")
        self.assertIn("mp_hit_kill", df)
        self.assertIn("soundExists", df)
        self.assertIn("MP_hit_alert", df)

    def test_dwarf_pads_and_cross_mode_guard(self):
        pads = read_text("scripts/overlay319/maps/mp/gametypes/_r1xo_dwarf_pads319.gsc")
        self.assertIn("jumping_up", pads)
        self.assertIn("mp_dwarf_sh", pads)
        self.assertRegex(pads, r"isDefined\s*\(\s*level\.padOldDamage\s*\)")

    def test_hold_melee_slot_and_cross_mode_guard(self):
        melee = read_text("scripts/overlay319/maps/mp/gametypes/_r1xo_melee_slot319.gsc")
        self.assertRegex(melee, r"isDefined\s*\(\s*level\.killstreakWeapons\s*\)")
        main = read_text("scripts/r1xo/maps/mp/gametypes/_r1xo_main.gsc")
        self.assertIn("_r1xo_melee_slot319", main)


class RecentRegressionGuardsTests(unittest.TestCase):
    def test_win_localize_buffer_clamped_for_retail_cwd(self):
        loc = read_text("src/win_localize.c")
        m = re.search(r"#define\s+LANGUAGE_BUF_SIZE\s+(\d+)", loc)
        self.assertIsNotNone(m, "LANGUAGE_BUF_SIZE missing in src/win_localize.c")
        self.assertGreaterEqual(int(m.group(1)), 16384, "buffer must exceed retail 5604-byte localization.txt")
        self.assertIn("size >= LANGUAGE_BUF_SIZE", loc)

    def test_v461_ifs_fingerprint_ignores_mtime(self):
        ifs = read_text("src/codol/assets/v461/v461_ifs_cache.c")
        m = re.search(r"uint64_t\s+V461_IfsArchiveFingerprint\s*\([^)]*\)\s*\{.*?\n\}", ifs, re.S)
        self.assertIsNotNone(m, "V461_IfsArchiveFingerprint not found")
        body = re.sub(r"/\*.*?\*/", "", m.group(0), flags=re.S)
        body = re.sub(r"//[^\n]*", "", body)
        self.assertNotIn("ftLastWriteTime", body, "retail IIPS mutates .ifs mtime on boot; do not hash it")
        self.assertNotIn("st_mtime", body, "do not hash .ifs mtime in cache fingerprint")

    def test_indexed_asset_names_trim_trailing_spaces(self):
        sv = read_text("src/codol/assets/codol_sv_assets.c")
        self.assertIn("clean[len-1]==' '", sv.replace(" ", "").replace("clean[len-1]==''", "clean[len-1]==' '"))
        self.assertIn("CODOL_RefreshIndexedNames", sv)

    def test_listen_snapshot_archive_holds_final_killcam_window(self):
        """The final killcam replays a kill made before the round-end sequence (up to ~15 s old + the
        round end delay + 4 s camtime). The listen profile's 2 MB archive evicted those frames, so
        SV_GetCachedSnapshot silently fell forward to a much later frame and the replay never showed
        the kill. The listen ring must hold at least ~30 s of an 18-client match."""
        sh = read_text("src/server.h")
        m = re.search(r"#if R1XO_PROFILE_LISTEN(.*?)#else", sh, re.S)
        self.assertIsNotNone(m, "listen profile block not found in server.h")
        block = m.group(1)
        size = int(re.search(r"#define\s+ARCHIVEDSSBUF_SIZE\s+(0x[0-9A-Fa-f]+)", block).group(1), 16)
        ents = int(re.search(r"#define\s+SV_CACHED_SNAPSHOT_ENTITIES\s+(\d+)", block).group(1))
        self.assertGreaterEqual(size, 0x800000, "listen ARCHIVEDSSBUF_SIZE must be >= 8 MB")
        self.assertGreaterEqual(ents, 8192, "listen SV_CACHED_SNAPSHOT_ENTITIES must be >= 8192")

    def test_lint_gsc_catches_vm_breakers(self):
        bad_ternary = ["foo()\n", "{\n", "\tx = a ? 1 : 2;\n", "}\n"]
        self.assertTrue(any("ternary" in e for e in lint_gsc.lint_lines(bad_ternary, "t.gsc")))

        bad_js = ["function foo()\n", "{\n", "\tvar x = 1;\n", "\tif (x === 1) a.push(1);\n", "}\n"]
        errs = lint_gsc.lint_lines(bad_js, "t.gsc")
        self.assertTrue(any("function" in e for e in errs))
        self.assertTrue(any("var/let/const" in e for e in errs))
        self.assertTrue(any("strict equality" in e for e in errs))
        self.assertTrue(any(".push()" in e for e in errs))

        bad_font = ["foo()\n", "{\n", '\thud.font = "4";\n', "}\n"]
        self.assertTrue(any("hudelem.font" in e for e in lint_gsc.lint_lines(bad_font, "t.gsc", forbid_numeric_font=True)))
        self.assertEqual([], lint_gsc.lint_lines(bad_font, "t.gsc", forbid_numeric_font=False))

        good = ["foo()\n", "{\n", '\thud.font = "font8";\n', '\tcodolprintln("ok");\n', "}\n"]
        self.assertEqual([], lint_gsc.lint_lines(good, "t.gsc"))

    def test_319_snapshot_gates_clients_until_playername_delivered(self):
        sv_main = read_text("src/sv_main.c")
        sv_snap = read_text("src/sv_snapshot.c")
        self.assertIn("CODOL_PlayerNameDeliveredToClient", sv_main)
        self.assertIn("CODOL_PlayerNameDeliveredToClient", sv_snap)
        m = re.search(r"SV_WriteQAProbeMessage\s*\([^)]*\)\s*\{.*?\n\}", sv_snap, re.S)
        self.assertIsNotNone(m, "SV_WriteQAProbeMessage not found in sv_snapshot.c")
        self.assertIn(
            "CODOL_RefreshServerPlayerNames();",
            m.group(0),
            "SV_WriteQAProbeMessage must refresh player names on live snapshots (SV_SendClientMessages bypasses SV_SendClientSnapshot)",
        )

    def test_ffa_outcome_notify_non_overlapping_layout(self):
        hm = read_text("scripts/overlay319/maps/mp/gametypes/_hud_message.gsc")
        m = re.search(r"outcomeNotify\s*\([^)]*\)\s*\{.*?\n\}", hm, re.S)
        self.assertIsNotNone(m, "outcomeNotify not found in _hud_message.gsc")
        body = m.group(0)
        self.assertNotIn(
            'outcomeText setPoint( "TOP", "BOTTOM", 0, 0 );',
            body,
            "FFA outcomeText with 0 offset under font8 titleSize=4.0 overlaps outcomeTitle",
        )
        self.assertIn("outcomeLabel(", body, "FFA outcomeNotify must use explicit outcomeLabel Y coordinates")


if __name__ == "__main__":
    unittest.main(verbosity=2)
