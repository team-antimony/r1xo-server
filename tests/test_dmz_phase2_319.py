#!/usr/bin/env python3
"""Fail-Before / Pass-After contract tests for CoDOL 3.19 DMZ Phase 2 parity.

Verifies clean-room wiring measured from C-2026-12-31[14-47-55]dmz.demo:
  - <player> codol_dmzrefreshloadouts() -> reliable server command "9 refresh_loadouts "
  - Exact 3.19 pickup & heal audio aliases + DMZ_HEALTH_LOOT_FULL toast
  - Death fireworks FX (maps/mp_battlecity/fx_death_fireworks)
  - DMZ podium audio/dvar sequence (top3_fight, BC_1mc_show_us_winner, show_random_rewards_screen, top3_fire_start)
  - Interactive doors (trigger_slide_doors, metal_door_scripted), treasure chests (sfx_crate_openlatch),
    and BR bot safe-zone rotation loop.

SPDX-License-Identifier: AGPL-3.0-or-later
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
DMZ_C = ROOT / "src" / "codol" / "script" / "codol_script_dmz.c"
DMZ_H = ROOT / "src" / "codol" / "script" / "codol_script_dmz.h"
VM_C = ROOT / "src" / "scr_vm_main.c"
DMZ_GSC = ROOT / "scripts" / "overlay319" / "maps" / "mp" / "gametypes" / "_r1xo_dmz319.gsc"
INV_GSC = ROOT / "scripts" / "overlay319" / "maps" / "mp" / "gametypes" / "_r1xo_dmz319_inv.gsc"
WLD_GSC = ROOT / "scripts" / "overlay319" / "maps" / "mp" / "gametypes" / "_r1xo_dmz319_world.gsc"


class DmzPhase2ContractTests(unittest.TestCase):
    def test_refresh_loadouts_builtin_registered(self):
        self.assertIn("CODOL_Scr_DmzRefreshLoadouts", DMZ_H.read_text(encoding="utf-8"))
        c_text = DMZ_C.read_text(encoding="utf-8")
        self.assertIn("CODOL_Scr_DmzRefreshLoadouts", c_text)
        self.assertIn('"9 refresh_loadouts "', c_text)
        self.assertIn('"codol_dmzrefreshloadouts"', VM_C.read_text(encoding="utf-8"))

    def test_inventory_sync_and_pickup_audio(self):
        inv = INV_GSC.read_text(encoding="utf-8")
        self.assertIn("codol_dmzrefreshloadouts", inv)
        for alias in ("armor_pickup", "health_pickup", "perk_pickup",
                      "attachment_pickup", "ammo_pickup", "heal_inject"):
            self.assertIn('"' + alias + '"', inv)
        self.assertIn("DMZ_HEALTH_LOOT_FULL", inv)

    def test_world_fireworks_podium_doors_and_chests(self):
        wld = WLD_GSC.read_text(encoding="utf-8")
        self.assertIn("maps/mp_battlecity/fx_death_fireworks", wld)
        for tok in ("top3_fight", "BC_1mc_show_us_winner", "show_random_rewards_screen",
                    "top3_fire_start", "trigger_slide_doors", "metal_door_scripted",
                    "sfx_crate_openlatch", "DMZ_TREASURE_CHEST_HINT"):
            self.assertIn(tok, wld)

    def test_dmz_core_wires_fireworks_doors_chests_and_bot_rotation(self):
        dmz = DMZ_GSC.read_text(encoding="utf-8")
        self.assertIn("dmzFxFireworks", dmz)
        self.assertIn("dmzw_initDoors", dmz)
        self.assertIn("dmzw_spawnTreasureChests", dmz)
        self.assertIn("dmz_botSafeZoneLoop", dmz)


if __name__ == "__main__":
    unittest.main()
