#!/usr/bin/env python3
"""Fail-Before / Pass-After regression guards for CoDOL 3.19 Survival & PvE fixes.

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


class SurvivalAndPveRegressionTests(unittest.TestCase):
    def test_v461_ncs_resolves_iips_client_exe_and_schema_bumped(self):
        ncs = read_text("src/codol/assets/v461/v461_ncs.c")
        m = re.search(r"#define\s+V461_NCS_CACHE_SCHEMA\s+(\d+)u?", ncs)
        self.assertIsNotNone(m, "V461_NCS_CACHE_SCHEMA missing")
        self.assertGreaterEqual(int(m.group(1)), 2, "must bump NCS cache schema >= 2 to invalidate poisoned v1 caches")
        self.assertIn("codol_319IipsPath", ncs, "V461_FillPathsFromCvars must resolve client exe from codol_319IipsPath")
        self.assertIn("codoMP_client_shipRetail.exe", ncs)

    def test_v461_ncs_does_not_cache_missing_required_zones(self):
        ncs = read_text("src/codol/assets/v461/v461_ncs.c")
        # V461_NcsBuild must fail closed when map or survival session zone cannot be opened
        self.assertRegex(
            ncs,
            r"V461_OpenZone\s*\(\s*paths\s*,\s*session\s*,\s*1\s*,\s*&z\s*\)",
            "survival session zone open missing",
        )
        self.assertIn("V461_NcsBuild: required zone", ncs, "V461_NcsBuild must log and refuse caching on missing required zone")

    def test_r1_listen_sets_client_exe_and_zero_default_bots(self):
        listen = read_text("src/codol/listen/r1_listen.c")
        self.assertNotIn("+set codol_clientExe", listen, "r1_listen.c must not pass +set codol_clientExe on startup cmdline (FS_Startup Com_StartupVariable would clobber runtime overrides)")
        self.assertNotIn("set scr_codol_bots 4", listen, "r1_listen.c must not default to 4 MP bots")
        self.assertIn("set scr_codol_bots 0", listen)

    def test_qa_csmap_resyncs_on_v461_generation_change(self):
        csmap = read_text("src/codol/snapshot/codol_qa_csmap.c")
        self.assertIn("ensure_ncs_current", csmap, "codol_qa_csmap.c must re-sync when V461_NcsGeneration() advances")
        self.assertIn("CODOL_QACsmapResetForSpawn", csmap, "codol_qa_csmap.c must expose spawn reset for dynamic[]")
        sv_main = read_text("src/sv_main.c")
        self.assertIn("CODOL_QACsmapResetForSpawn", sv_main)

    def test_magicbullet_allows_actor_attacker_and_passes_weapon_ent(self):
        mb = read_text("src/codol/script/codol_script_magicbullet.c")
        self.assertNotIn('Scr_Error("Owner must be a player.");', mb, "magicBullet must allow AI actor attackers")
        self.assertIn("explicitOwner ? owner : NULL", mb, "Bullet_Fire must receive owner as weaponEnt to ignore shooter hitbox")

    def test_survival_hud_builtins_wired_to_snapshot(self):
        pve = read_text("src/codol/script/codol_script_pve_builtins.c")
        self.assertIn("CODOL_SurvivalFillWalletStats", pve)
        self.assertIn("CODOL_SurvivalFillGate12", pve)
        snap = read_text("src/sv_snapshot.c")
        self.assertIn("CODOL_SurvivalFillWalletStats", snap)
        self.assertIn("CODOL_SurvivalFillGate12", snap)

    def test_pve_categories_isolate_r1_main_from_mp(self):
        for cat in ("coop", "zm", "zarena", "zhunt"):
            rel = f"scripts/overlay319/{cat}/maps/mp/gametypes/_r1_main.gsc"
            self.assertTrue((ROOT / rel).is_file(), f"missing category-isolated {rel}")
            text = read_text(rel)
            self.assertIn("SPDX-License-Identifier: AGPL-3.0-or-later", text)
            for forbidden in ("_r1_trophy", "_r1_admin", "_gamelogic", "_damage", "_weapons"):
                self.assertNotIn(forbidden, text, f"{rel} must not pull in MP module {forbidden}")

    def test_survival_economy_no_numeric_hud_font(self):
        rel = "scripts/overlay319/survival/maps/mp/gametypes/_survival_economy.gsc"
        lines = (ROOT / rel).read_text(encoding="utf-8", errors="replace").splitlines(True)
        errs = lint_gsc.lint_lines(lines, rel, forbid_numeric_font=True)
        self.assertEqual([], errs, f"GSC lint errors in {rel}: {errs}")
        self.assertNotIn('killRewardHud( -29, "1"', "".join(lines))

    def test_survival_enemies_have_heads_and_no_scifi_mg4ss_prop(self):
        ch = read_text("scripts/overlay319/coop/character/character_so_survival.gsc")
        self.assertIn("armored_heads", ch, "armored/armored_blk must have mounted heads assigned")
        surv = read_text("scripts/overlay319/coop/maps/mp/gametypes/_survival.gsc")
        self.assertNotIn("wea_mg4ss_prop", surv, "wave soldiers must not carry giant blue sci-fi wea_mg4ss_prop")
        self.assertIn("magicBullet( self.survival_fire_weapon, muzzle, aim + jitter, self )", surv)

    def test_survival_laststand_and_match_exist_clean_room(self):
        ls_rel = "scripts/overlay319/survival/maps/mp/gametypes/_survival_laststand.gsc"
        match_rel = "scripts/overlay319/survival/maps/mp/gametypes/_survival_match.gsc"
        for rel in (ls_rel, match_rel):
            self.assertTrue((ROOT / rel).is_file(), f"missing {rel}")
            text = read_text(rel)
            self.assertIn("SPDX-License-Identifier: AGPL-3.0-or-later", text)
        ls = read_text(ls_rel)
        for fn in ("standing(", "nearby(", "reviveProgressElem(", "createReviveProgress(", "destroyReviveProgress("):
            self.assertIn(fn, ls)
        match = read_text(match_rel)
        self.assertIn("recordChallengeProgress(", match)
        self.assertIn("endMatch(", match)


if __name__ == "__main__":
    unittest.main(verbosity=2)
