#!/usr/bin/env python3
"""Regression guards for pre-0.10.0 UFO/noclip 3.19 parity and human-first round start.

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


class Pre010UfoAndRoundStartTests(unittest.TestCase):
    def test_ufo_and_noclip_ascend_descend_match_retail_319(self):
        src = read_text("src/codol/player/codol_pmove_c1_ground.c")
        m = re.search(r"void\s+CODOL_PM_FreeMoveC1\s*\([^)]*\)\s*\{.*\Z", src, re.S)
        self.assertIsNotNone(m, "CODOL_PM_FreeMoveC1 not found")
        body = m.group(0)
        # Retail 3.19 sub_415FE0 (PM_NoclipMove) & sub_416230 (PM_UFOMove):
        # buttons & 1u (+attack / LMB) = ascend (+127), buttons & 0x100000u (+speed_throw / RMB) = descend (-127).
        self.assertIn("0x100000u", body, "UFO/noclip descend must read retail 3.19 bit 0x100000u")
        self.assertRegex(body, r"buttons\s*&\s*1u\b", "UFO/noclip ascend must read retail 3.19 bit 1u")
        # Retail 3.19 friction 8.25 with stopspeed 100.0
        self.assertIn("8.25f", body, "UFO/noclip friction must match retail 3.19 8.25f")
        # Retail 3.19 noclip sprint boost (buttons & 2u -> 10.0f)
        self.assertIn("10.0f", body, "Noclip sprint boost must match retail 3.19 10.0f")
        # Retail 3.19 UFO horizontal-plane forward vector (-right[1], right[0], 0)
        self.assertIn("-m->local.right[1]", body, "UFO mode must flatten forward to horizontal plane")

    def test_cmd_ufo_and_noclip_mutually_exclusive(self):
        src = read_text("src/g_cmds.c")
        ufo = re.search(r"void\s+__cdecl\s+Cmd_UFO_f\s*\([^)]*\)\s*\{.*?\n\}", src, re.S)
        noclip = re.search(r"void\s+__cdecl\s+Cmd_Noclip_f\s*\([^)]*\)\s*\{.*?\n\}", src, re.S)
        self.assertIsNotNone(ufo)
        self.assertIsNotNone(noclip)
        self.assertIn("ent->client->noclip = qfalse;", ufo.group(0))
        self.assertIn("ent->client->ufo = qfalse;", noclip.group(0))

    def test_round_start_waits_for_first_human_to_spawn_and_pick_class(self):
        gl = read_text("scripts/overlay319/maps/mp/gametypes/_gamelogic.gsc")
        self.assertIn("shouldWaitForHuman()", gl)
        self.assertIn("hasSpawnedHuman()", gl)
        self.assertIn("waitForFirstHuman()", gl)
        self.assertIn("scr_r1xo_wait_for_human", gl)

        m = re.search(r"matchStartTimerPC\s*\(\s*\)\s*\{.*?\n\}", gl, re.S)
        self.assertIsNotNone(m, "matchStartTimerPC() not found")
        body = m.group(0)
        pos_wait = body.find("waitForFirstHuman()")
        pos_timer = body.find("matchStartTimer(")
        self.assertGreaterEqual(pos_wait, 0, "matchStartTimerPC must call waitForFirstHuman()")
        self.assertLess(pos_wait, pos_timer, "waitForFirstHuman() must run before matchStartTimer()")

        errs = lint_gsc.lint_lines(gl.splitlines(True), "_gamelogic.gsc", forbid_numeric_font=True)
        vm_errs = [e for e in errs if "LOC (limit" not in e and "nesting depth" not in e and "codolprintln()" not in e]
        self.assertEqual([], vm_errs, f"_gamelogic.gsc lint errors: {vm_errs}")

    def test_bots_wait_for_first_human_spawn_before_joining(self):
        bots = read_text("scripts/overlay319/maps/mp/gametypes/_codol_bots.gsc")
        self.assertIn("scr_r1xo_wait_for_human", bots)
        self.assertIn("humansSpawned", bots)
        errs = lint_gsc.lint_lines(bots.splitlines(True), "_codol_bots.gsc", forbid_numeric_font=True)
        vm_errs = [e for e in errs if "LOC (limit" not in e and "nesting depth" not in e]
        self.assertEqual([], vm_errs, f"_codol_bots.gsc lint errors: {vm_errs}")

    def test_listen_server_defaults_wait_for_human(self):
        listen = read_text("src/codol/listen/r1xo_listen.c")
        self.assertIn("set scr_r1xo_wait_for_human 1", listen)

    def test_dwarf_bounce_pads_launch_on_touch_without_requiring_sprint(self):
        pads = read_text("scripts/overlay319/maps/mp/gametypes/_r1xo_dwarf_pads319.gsc")
        self.assertRegex(
            pads,
            r'waittill\s*\(\s*"trigger"\s*,\s*\w+\s*\)',
            "Dwarf pads must use native trigger waittill instead of polling/button hijacks",
        )
        for forbidden in ("notifyOnPlayerCommand", "sprintButtonPressed", "jumpButtonPressed", "padAbove"):
            self.assertNotIn(
                forbidden,
                pads,
                f"Dwarf pads must not rely on {forbidden} (causes awkward mid-air/button triggers)",
            )
        self.assertIn("jumping_up", pads)
        self.assertIn("mp_dwarf_sh", pads)
        self.assertIn("sfx_nukeb_jumppad", pads, "Dwarf pads must play the jumppad launch sound")
        self.assertIn("soundExists", pads, "Dwarf pads must guard sound playback with soundExists()")
        self.assertIn("playSoundAtPos", pads, "Dwarf pads must play launch audio via playSoundAtPos()")
        errs = lint_gsc.lint_lines(pads.splitlines(True), "_r1xo_dwarf_pads319.gsc", forbid_numeric_font=True)
        vm_errs = [e for e in errs if "LOC (limit" not in e and "nesting depth" not in e]
        self.assertEqual([], vm_errs, f"_r1xo_dwarf_pads319.gsc lint errors: {vm_errs}")

    def test_dwarf_bounce_pads_preserve_player_horizontal_momentum(self):
        pads = read_text("scripts/overlay319/maps/mp/gametypes/_r1xo_dwarf_pads319.gsc")
        self.assertNotIn(
            "anglesToForward",
            pads,
            "Dwarf pads must preserve player movement momentum instead of overwriting XY velocity with view yaw",
        )
        self.assertNotIn(
            "getPlayerAngles",
            pads,
            "Dwarf pads must not derive horizontal launch velocity from view angles",
        )
        self.assertIn("self getVelocity()", pads)
        self.assertRegex(
            pads,
            r"self\s+setVelocity\s*\(\s*\(\s*velocity\[0\]\s*,\s*velocity\[1\]\s*,",
            "Dwarf pads must preserve velocity[0] and velocity[1] when launching upward",
        )
        self.assertRegex(
            pads,
            r"level\.padUpVelocity\s*=\s*700\s*;",
            "Dwarf pads must use 700 u/s vertical launch velocity",
        )

    def test_prematch_spawn_skips_duplicate_team_old_notify_message(self):
        pl = read_text("scripts/overlay319/maps/mp/gametypes/_playerlogic.gsc")
        m = re.search(
            r'if\s*\(\s*!gameFlag\(\s*"prematch_done"\s*\)\s*\|\|\s*!hadSpawned\s*&&\s*game\["state"\]\s*==\s*"playing"\s*\)\s*\{.*?thread\s+showSpawnNotifies\(\s*\)\s*;\s*\}',
            pl,
            re.S,
        )
        self.assertIsNotNone(m, "prematch/first-spawn notify block not found in _playerlogic.gsc")
        block = m.group(0)
        # Overtime banner must remain first
        self.assertIn('game["status"] == "overtime"', block)
        # Team-based prematch with an active round-start timer must skip the
        # legacy oldNotifyMessage team banner (createMatchStartTeamHeaders owns it).
        self.assertRegex(
            block,
            r'else\s+if\s*\(\s*level\.teamBased\s*&&\s*!gameFlag\(\s*"prematch_done"\s*\)\s*&&\s*\(\s*level\.prematchPeriod\s*>\s*0\s*\|\|\s*isDefined\(\s*level\.onPrematchCountdown\s*\)\s*\)\s*\)',
            "Prematch team spawn must skip duplicate oldNotifyMessage when matchStartTimer displays team headers",
        )
        # Mid-match / non-prematch spawns must still show the team banner
        self.assertIn('oldNotifyMessage( game["strings"][team + "_name"]', block)

        errs = lint_gsc.lint_lines(pl.splitlines(True), "_playerlogic.gsc", forbid_numeric_font=True)
        vm_errs = [e for e in errs if "LOC (limit" not in e and "nesting depth" not in e and "codolprintln()" not in e]
        self.assertEqual([], vm_errs, f"_playerlogic.gsc lint errors: {vm_errs}")


if __name__ == "__main__":
    unittest.main()
