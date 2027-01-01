#!/usr/bin/env python3
"""Fail-Before / Pass-After static parity guards for 3.19 spawn logic,
retail map spawn fallbacks, 3.19 event-table mapping, and player_sprintUnlimited
server-to-client replication.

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


class StaticSpawnEventParityTests(unittest.TestCase):
    def test_spawnlogic_defaults_missing_angles_and_populates_alternates(self):
        src = read_text("scripts/overlay319/maps/mp/gametypes/_spawnlogic.gsc")
        self.assertIn(
            "if ( !isDefined( self.angles ) )",
            src,
            "_spawnlogic.gsc spawnPointInit() must default missing self.angles (mp_crash_tropical, mp_hunted_spring)",
        )
        self.assertIn(
            "self.alternates",
            src,
            "_spawnlogic.gsc spawnPointInit() must populate self.alternates for _playerlogic::getSpawnOrigin()",
        )

    def test_spawnlogic_distancesquared_sentinel_does_not_saturate(self):
        src = read_text("scripts/overlay319/maps/mp/gametypes/_spawnlogic.gsc")
        self.assertNotIn(
            "minEnemyDist = 999999;",
            src,
            "minEnemyDist = 999999 saturates distanceSquared at 1000 units (~25 m)",
        )
        self.assertNotIn(
            "minFriendDist = 999999;",
            src,
            "minFriendDist = 999999 saturates distanceSquared at 1000 units (~25 m)",
        )
        self.assertIn("999999999", src)

    def test_spawnlogic_honors_favoredspawnpoints(self):
        src = read_text("scripts/overlay319/maps/mp/gametypes/_spawnlogic.gsc")
        idx = src.find("getSpawnpoint_NearTeam(")
        self.assertGreater(idx, 0)
        body = src[idx : src.find("finalizeSpawnpointChoice(", idx)]
        self.assertIn(
            "isDefined( favoredspawnpoints )",
            body,
            "getSpawnpoint_NearTeam() must honor favoredspawnpoints passed by dom.gsc / koth.gsc",
        )

    def test_spawnlogic_and_playerlogic_have_safe_spawn_fallbacks(self):
        sl = read_text("scripts/overlay319/maps/mp/gametypes/_spawnlogic.gsc")
        pl = read_text("scripts/overlay319/maps/mp/gametypes/_playerlogic.gsc")
        self.assertIn("getSpawnpoint_Fallback(", sl)
        self.assertIn("getSpawnpoint_Fallback(", pl)

        war = read_text("scripts/overlay319/maps/mp/gametypes/war.gsc")
        dm = read_text("scripts/overlay319/maps/mp/gametypes/dm.gsc")
        self.assertIn(
            "if ( !isDefined( spawnPoint ) )",
            war,
            "war.gsc must fall back when mp_tdm_spawn_<team>_start is absent (mp_lookout_sh/mp_streamline/mp_tunisia)",
        )
        self.assertIn(
            "mp_tdm_spawn",
            dm,
            "dm.gsc must fall back to mp_tdm_spawn when mp_dm_spawn is absent (mp_lookout_sh/mp_melee_resort/mp_streamline)",
        )

    def test_player_sprint_unlimited_registered_replicated_and_applied(self):
        mv_h = read_text("src/codol/player/codol_movement_dvars.h")
        mv_c = read_text("src/codol/player/codol_movement_dvars.c")
        sp_c = read_text("src/codol/player/codol_sprint_state.c")

        self.assertIn("CODOL_MovementSprintUnlimited", mv_h)
        self.assertIn('"player_sprintUnlimited"', mv_c)
        self.assertIn("player_sprintUnlimited %d", mv_c)
        self.assertIn("CODOL_MovementSprintUnlimited", sp_c)

    def test_319_event_map_matches_retail_event_names(self):
        names_txt = read_text("src/codol/r319/codol_319_event_names.inc")
        map_txt = read_text("src/codol/r319/codol_319_event_map.inc")
        ev_names = re.findall(r'"(EV_[^"]+)"', names_txt)
        self.assertGreaterEqual(len(ev_names), 185)

        count = 0
        for m in re.finditer(
            r"case\s+([^:]+):\s*return\s+(\d+);\s*/\*\s*([^\s]+)\s*(?:->\s*([^\s*]+))?\s*\*/",
            map_txt,
        ):
            _, ret_s, src_name, dst_name = m.groups()
            ret = int(ret_s)
            expected = dst_name or src_name
            self.assertLess(ret, len(ev_names))
            self.assertEqual(ev_names[ret], expected)
            count += 1
        self.assertGreaterEqual(count, 140)

    def test_modified_gsc_files_pass_lint(self):
        targets = [
            "scripts/overlay319/maps/mp/gametypes/_spawnlogic.gsc",
            "scripts/overlay319/maps/mp/gametypes/war.gsc",
            "scripts/overlay319/maps/mp/gametypes/dm.gsc",
        ]
        for rel in targets:
            errs = lint_gsc.lint_file(ROOT / rel)
            self.assertEqual([], errs, f"lint_gsc errors in {rel}: {errs}")


if __name__ == "__main__":
    unittest.main()
