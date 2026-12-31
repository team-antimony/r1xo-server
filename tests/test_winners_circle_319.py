#!/usr/bin/env python3
"""Fail-Before / Pass-After contract tests for CoDOL 3.19 Winner's Circle.

Verifies the clean-room podium wire contract measured from retail 3.19 demos
and retail client decomp (sub_5201B0 / sub_527500 / sub_527290 / sub_522040):
  - ET_SCRIPTMOVER podium clone overlay: C1 0x064 (clientNum+1), 0x070 (4), 0x0e8 (0x01000000)
  - Direct V461_CAT_ANI + V461_CAT_ATR script-model anim builtin (codol_playv461anim)
  - Authored .mapents anchors (top_players_camera, top_players_loc), setCardDisplaySlot,
    ui_match_complete, visionSetNaked restoration, and emote_select support in _winners_circle.gsc.

SPDX-License-Identifier: AGPL-3.0-or-later
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
WC_GSC = ROOT / "scripts" / "overlay319" / "maps" / "mp" / "gametypes" / "_winners_circle.gsc"
GL_GSC = ROOT / "scripts" / "overlay319" / "maps" / "mp" / "gametypes" / "_gamelogic.gsc"
EXT_H = ROOT / "src" / "codol" / "snapshot" / "codol_entitystate_ext.h"
ENG_C = ROOT / "src" / "codol" / "snapshot" / "codol_engine_state.c"
VM_C = ROOT / "src" / "scr_vm_main.c"


class WinnersCircle319ContractTests(unittest.TestCase):
    def test_podium_clone_wire_extension_declared_and_overlaid(self):
        ext_text = EXT_H.read_text(encoding="utf-8", errors="replace")
        self.assertIn("CODOL_EntityStatePodiumCloneCaptured", ext_text)
        self.assertIn("CODOL_EntityStatePodiumClone", ext_text)

        eng_text = ENG_C.read_text(encoding="utf-8", errors="replace")
        self.assertIn("CODOL_EntityStatePodiumClone", eng_text)
        self.assertIn("0x064", eng_text)
        self.assertIn("0x070", eng_text)
        self.assertIn("0x0e8", eng_text)

    def test_podium_script_methods_registered(self):
        vm_text = VM_C.read_text(encoding="utf-8", errors="replace")
        self.assertIn('"codol_setpodiumclone"', vm_text)
        self.assertIn('"codol_playv461anim"', vm_text)

    def test_winners_circle_gsc_uses_authored_podium_cards_vision_and_anims(self):
        text = WC_GSC.read_text(encoding="utf-8", errors="replace")
        self.assertIn("top_players_camera", text)
        self.assertIn("top_players_loc", text)
        self.assertIn("setCardDisplaySlot", text)
        self.assertIn("ui_match_complete", text)
        self.assertIn("visionSetNaked", text)
        self.assertIn("codol_setPodiumClone", text)
        self.assertIn("codol_playV461Anim", text)
        self.assertIn("post_game_", text)
        self.assertIn("emote_select", text)
        self.assertNotIn("rotateYaw", text)

    def test_gamelogic_hides_playercards_at_match_end(self):
        text = GL_GSC.read_text(encoding="utf-8", errors="replace")
        self.assertIn("ui_hide_playercards", text)


if __name__ == "__main__":
    unittest.main()
