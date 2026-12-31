#!/usr/bin/env python3
"""Fail-Before / Pass-After regression guards for Classic ZM solo instant-loss,
failed-round outro music, 3-token match cap, and Scaleform revive token UI.

SPDX-License-Identifier: AGPL-3.0-or-later
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import lint_gsc  # noqa: E402


def read_text(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8", errors="replace")


class ZmLaststandRulesTests(unittest.TestCase):
    def test_zm_default_token_limit_is_3(self):
        util = read_text("scripts/overlay319/zm/maps/mp/gametypes/_zm_util.gsc")
        self.assertIn('zm_set_var( "zombie_token_limit", 3 )', util)

    def test_zm_solo_down_ends_game_instantly_without_bleedout_or_tokens(self):
        ls = read_text("scripts/overlay319/zm/maps/mp/gametypes/_zm_laststand.gsc")
        self.assertIn("zm_solo_instant_loss", ls, "solo down must trigger instant game over")
        self.assertIn('end_game( "all_players_dead" )', ls)

    def test_zm_end_game_plays_retail_outro_music(self):
        zm = read_text("scripts/overlay319/zm/maps/mp/gametypes/_zombiemode.gsc")
        self.assertIn("mus_zombie_game_over", zm, "failed ZM round must play retail mus_zombie_game_over")
        self.assertIn("mus_zombie_victory", zm, "winning ZM round must play retail mus_zombie_victory")

    def test_zm_multiplayer_down_opens_revive_popup_and_wires_menuresponse(self):
        ls = read_text("scripts/overlay319/zm/maps/mp/gametypes/_zm_laststand.gsc")
        self.assertIn("zm_push_revive_token_ui", ls)
        self.assertIn('openMenuNoMouse( "respawnpopupmenurevive" )', ls)
        self.assertIn("zm_watch_revive_menu_response", ls)
        self.assertIn('"use_token"', ls)
        self.assertIn("zm_revive_tokens_remaining", ls)
        self.assertIn("hud.hidewheninmenu = false;", ls)

    def test_modified_zm_scripts_pass_lint(self):
        for rel in (
            "scripts/overlay319/zm/maps/mp/gametypes/_zm_laststand.gsc",
            "scripts/overlay319/zm/maps/mp/gametypes/_zm_util.gsc",
            "scripts/overlay319/zm/maps/mp/gametypes/_zombiemode.gsc",
        ):
            errs = lint_gsc.lint_file(ROOT / rel)
            self.assertEqual([], errs, f"lint_gsc errors in {rel}: {errs}")


if __name__ == "__main__":
    unittest.main()
