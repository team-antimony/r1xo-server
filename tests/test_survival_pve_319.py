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

    def test_r1xo_listen_sets_client_exe_and_zero_default_bots(self):
        listen = read_text("src/codol/listen/r1xo_listen.c")
        self.assertNotIn("+set codol_clientExe", listen, "r1xo_listen.c must not pass +set codol_clientExe on startup cmdline (FS_Startup Com_StartupVariable would clobber runtime overrides)")
        self.assertNotIn("set scr_codol_bots 4", listen, "r1xo_listen.c must not default to 4 MP bots")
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

    def test_pve_categories_isolate_r1xo_main_from_mp(self):
        for cat in ("coop", "zm", "zarena", "zhunt"):
            rel = f"scripts/overlay319/{cat}/maps/mp/gametypes/_r1xo_main.gsc"
            self.assertTrue((ROOT / rel).is_file(), f"missing category-isolated {rel}")
            text = read_text(rel)
            self.assertIn("SPDX-License-Identifier: AGPL-3.0-or-later", text)
            for forbidden in ("_r1xo_trophy", "_r1xo_admin", "_gamelogic", "_damage", "_weapons"):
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

    def test_default_and_actor_weapon_recipes_precompose_319(self):
        pve = read_text("src/codol/script/codol_script_pve_builtins.c")
        self.assertIn(
            "CODOL_319PrecomposeGun",
            pve,
            "codol_getDefaultWeapon must precompose the 3.19 default-parts weapon slot",
        )
        host = read_text("src/codol/script/codol_script_host.c")
        self.assertIn(
            "CODOL_319PrecomposeGun",
            host,
            "codol_getActorWeaponRecipe must precompose default-parts 3.19 weapons",
        )

    def test_actor_world_weapons_supported_in_worldweapon_and_snapshot(self):
        ww = read_text("src/codol/player/codol_player_worldweapon.c")
        self.assertIn(
            "CODOL_SetActorWorldWeapon",
            ww,
            "codol_player_worldweapon.c must manage linked script_model world guns for ET_ACTOR",
        )
        snap = read_text("src/sv_snapshot.c")
        self.assertIn(
            "CODOL_319WeaponForWorldGun",
            snap,
            "sv_snapshot.c must resolve 3.19 composed world-gun slots for both players and actors",
        )
        surv = read_text("scripts/overlay319/coop/maps/mp/gametypes/_survival.gsc")
        self.assertIn(
            "codol_setActorWeapon",
            surv,
            "_survival.gsc must attach real 3.19 composed world weapons onto soldiers",
        )

    def test_generic_human_blend_nodes_registered_for_production(self):
        ma = read_text("src/codol/assets/codol_model_animation.c")
        self.assertIn(
            "stand_and_crouch",
            ma,
            "codol_model_animation.c must register generic_human blend nodes for developer==0 resolution",
        )
        self.assertIn("add_fire", ma)
        self.assertIn("exposed_aiming", ma)

    def test_coop_soldier_animscripts_have_smooth_stance_transitions_and_combat(self):
        move = read_text("scripts/overlay319/coop/animscripts/coop_soldier_move.gsc")
        self.assertIn("%stand_2_run_f_2", move)
        self.assertIn("%crouch_2run_f", move)
        self.assertIn("%run_n_gun_f", move)
        self.assertIn("%riotshield_crouchwalk_f", move)
        stop = read_text("scripts/overlay319/coop/animscripts/coop_soldier_stop.gsc")
        self.assertIn("%exposed_stand_2_crouch", stop)
        self.assertIn("%exposed_crouch_2_stand", stop)
        self.assertIn("%run_2_stand_f_6", stop)
        self.assertIn("%exposed_crouch_aim_5", stop)
        combat = read_text("scripts/overlay319/coop/animscripts/coop_soldier_combat.gsc")
        self.assertIn("%stand_2_melee_1", combat)
        self.assertIn("%riotshield_basha_attack", combat)
        pain = read_text("scripts/overlay319/coop/animscripts/coop_soldier_pain.gsc")
        self.assertIn("%exposed_crouch_pain_chest", pain)
        death = read_text("scripts/overlay319/coop/animscripts/coop_soldier_death.gsc")
        self.assertIn("%exposed_crouch_death_fetal", death)
        for rel in (
            "scripts/overlay319/coop/animscripts/coop_soldier_init.gsc",
            "scripts/overlay319/coop/animscripts/coop_soldier_move.gsc",
            "scripts/overlay319/coop/animscripts/coop_soldier_stop.gsc",
            "scripts/overlay319/coop/animscripts/coop_soldier_combat.gsc",
            "scripts/overlay319/coop/animscripts/coop_soldier_pain.gsc",
            "scripts/overlay319/coop/animscripts/coop_soldier_death.gsc",
        ):
            lines = (ROOT / rel).read_text(encoding="utf-8", errors="replace").splitlines(True)
            errs = lint_gsc.lint_lines(lines, rel, forbid_numeric_font=True)
            self.assertEqual([], errs, f"GSC lint errors in {rel}: {errs}")

    def test_survival_laststand_uses_engine_pm_laststand_composed_pistol_and_vfx(self):
        ls_c = read_text("src/codol/script/codol_script_laststand.c")
        self.assertIn(
            "CODOL_Scr_EnterLastStand",
            ls_c,
            "codol_script_laststand.c must expose codol_enterLastStand for true PM_LASTSTAND",
        )
        vm = read_text("src/scr_vm_main.c")
        self.assertIn("codol_enterLastStand", vm)
        ls = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_laststand.gsc")
        self.assertIn("codol_enterLastStand()", ls)
        self.assertIn("laststandrevive()", ls)
        self.assertIn("codol_getDefaultWeapon(", ls)
        self.assertIn("takeAllWeapons()", ls)
        self.assertIn("visionSetNakedForPlayer(", ls)
        self.assertIn("setBlurForPlayer(", ls)
        self.assertNotIn(
            'self iprintlnbold( "DOWNED!',
            ls,
            "must not double-print DOWNED banner over the downed HUD",
        )
        lines = (ROOT / "scripts/overlay319/survival/maps/mp/gametypes/_survival_laststand.gsc").read_text(
            encoding="utf-8", errors="replace"
        ).splitlines(True)
        errs = lint_gsc.lint_lines(lines, "_survival_laststand.gsc", forbid_numeric_font=True)
        self.assertEqual([], errs, f"GSC lint errors in _survival_laststand.gsc: {errs}")

    def test_enemy_magicbullet_remaps_ev_fire_weapon_for_319_audio(self):
        snap = read_text("src/sv_snapshot.c")
        self.assertIn(
            "ev == 41u || ev == 42u",
            snap,
            "sv_snapshot.c must remap es->weapon for EV_FIRE_WEAPON (41) / EV_FIRE_WEAPON_LASTSHOT (42) temp events",
        )
        mb = read_text("src/codol/script/codol_script_magicbullet.c")
        self.assertIn("vectoangles", mb, "magicBullet EV_FIRE_WEAPON temp entity must carry shot direction angles")

    def test_survival_self_revive_cash_sync_and_clean_defeat_intermission(self):
        ls = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_laststand.gsc")
        self.assertIn("canSelfRevive()", ls)
        self.assertIn("survival_revive_grace_until", ls)
        self.assertIn("MPUI_BEING_REVIVED", ls)
        kiosk = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_kiosk.gsc")
        self.assertIn(
            "self codol_publishSurvivalWallet( self.survival_cash,",
            kiosk,
            "_survival_kiosk.gsc debit() must immediately publish updated cash to HUD wallet",
        )
        match = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_match.gsc")
        self.assertIn(
            'p.sessionstate = "intermission";',
            match,
            "_survival_match.gsc endMatch() must switch players to intermission to hide spectator controls",
        )

    def test_survival_kiosk_toggles_legacy_cursor_dvar_2711(self):
        kiosk = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_kiosk.gsc")
        self.assertIn(
            'self setClientDvar( "2711", "1" );',
            kiosk,
            "_survival_kiosk.gsc open() must enable retail legacy-menu cursor/input dvar 2711",
        )
        self.assertGreaterEqual(
            kiosk.count('self setClientDvar( "2711", "0" );'),
            2,
            "_survival_kiosk.gsc must clear dvar 2711 on close() and changeclass handoff",
        )

    def test_survival_set_additional_perk_grants_perk_and_returns_true(self):
        pve = read_text("src/codol/script/codol_script_pve_builtins.c")
        start = pve.index("static void CODOL_Scr_SetAdditionalPerk")
        end = pve.index("static void CODOL_Scr_ClearCharacter", start)
        body = pve[start:end]
        self.assertIn(
            "PlayerCmd_SetPerk(ref);",
            body,
            "CODOL_Scr_SetAdditionalPerk must grant the perk via PlayerCmd_SetPerk",
        )
        self.assertIn(
            "Scr_AddInt(1);",
            body,
            "CODOL_Scr_SetAdditionalPerk must return 1 so _survival_kiosk buyPerks does not mark perks full",
        )

    def test_survival_wallet_preserves_perk_choices_and_publishes_on_kill_and_dump(self):
        pve = read_text("src/codol/script/codol_script_pve_builtins.c")
        self.assertIn(
            "if (choices >= 0)",
            pve,
            "CODOL_Scr_PublishSurvivalWallet must preserve existing choices when called with choices < 0",
        )
        econ = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_economy.gsc")
        start = econ.index("creditKill(")
        end = econ.index("showKillReward(", start)
        self.assertIn(
            "codol_publishSurvivalWallet",
            econ[start:end],
            "_survival_economy.gsc creditKill() must publish updated cash to the Survival HUD wallet",
        )
        surv = read_text("scripts/overlay319/coop/maps/mp/gametypes/_survival.gsc")
        self.assertIn(
            "availablePerks().size",
            surv,
            "_survival.gsc playerReady() must publish initial availablePerks().size (not 0)",
        )
        snap = read_text("src/sv_snapshot.c")
        self.assertGreaterEqual(
            snap.count("CODOL_SurvivalFillWalletStats("),
            2,
            "sv_snapshot.c must call CODOL_SurvivalFillWalletStats in both live and dump 3.19 snapshot paths",
        )

    def test_survival_retail_hud_intro_countdown_dog_cap_and_revive_popup(self):
        surv = read_text("scripts/overlay319/coop/maps/mp/gametypes/_survival.gsc")
        self.assertIn("self.dogs_dont_instant_kill = true;", surv)
        self.assertIn("self.meleeDamage = 35;", surv)
        self.assertIn("SURVIVAL_WAVE_COUNTER_HARD", surv)
        self.assertIn("SURVIVAL_NEXT_WAVE_PART1", surv)
        self.assertIn("SURVIVAL_WAVE_TITLE", surv)
        self.assertIn("playSpawnIntroCamera(", surv)
        coop = read_text("scripts/overlay319/coop/maps/mp/gametypes/_coopmode.gsc")
        self.assertIn("playSpawnIntroCamera( spawnpoint )", coop)
        econ = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_economy.gsc")
        self.assertIn("popup moveOverTime(", econ)
        self.assertIn("updateCornerCash()", econ)
        ls = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_laststand.gsc")
        self.assertIn("SPLASHES_DOWNED", ls)
        self.assertIn("MPUI_BLEEDING_OUT", ls)
        self.assertIn('openMenuNoMouse( "respawnpopupmenurevive" )', ls)
        self.assertIn('setClientDvar( "ui_tok_info"', ls)

    def test_revive_token_builtins_backed_by_inventory(self):
        pve = read_text("src/codol/script/codol_script_pve_builtins.c")
        zm_start = pve.index("static void CODOL_Scr_ZmReviveToken")
        zm_end = pve.index("static void CODOL_Scr_ZmBackpackMenuReady", zm_start)
        zm_body = pve[zm_start:zm_end]
        self.assertIn(
            "CODOL_BackendTokensGetCount(",
            zm_body,
            "CODOL_Scr_ZmReviveToken must query real token inventory via CODOL_BackendTokensGetCount",
        )
        self.assertIn(
            "CODOL_BackendTokensConsumeImmediate(",
            zm_body,
            "CODOL_Scr_ZmReviveToken must debit real token inventory via CODOL_BackendTokensConsumeImmediate",
        )

        rt_start = pve.index("static void CODOL_Scr_ReviveToken(")
        rt_end = pve.index("static void CODOL_Scr_ReviveTokenPurchase(", rt_start)
        rt_body = pve[rt_start:rt_end]
        self.assertIn(
            "CODOL_BackendTokensGetCount(",
            rt_body,
            "CODOL_Scr_ReviveToken must query real token inventory instead of returning stub 0",
        )
        self.assertIn(
            "CODOL_BackendTokensConsumeImmediate(",
            rt_body,
            "CODOL_Scr_ReviveToken must debit real token inventory via CODOL_BackendTokensConsumeImmediate",
        )

        ls = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_laststand.gsc")
        self.assertIn(
            "codol_getTokenCount( 50000 )",
            ls,
            "_survival_laststand.gsc must query player Respawn Token inventory (50000)",
        )
        self.assertIn(
            "survival_try_consume_respawn_token()",
            ls,
            "_survival_laststand.gsc must consume Respawn Token inventory when self-reviving",
        )

    def test_survival_intro_uses_cameralinkto_and_protects_player(self):
        surv = read_text("scripts/overlay319/coop/maps/mp/gametypes/_survival.gsc")
        intro_start = surv.index("playSpawnIntroCamera(")
        intro_end = surv.index("addRadar(", intro_start)
        intro_body = surv[intro_start:intro_end]
        self.assertNotIn(
            "playerLinkToAbsolute",
            intro_body,
            "playSpawnIntroCamera must NOT lift player body 1200 units up with playerLinkToAbsolute (causes spawn fall/hurt death)",
        )
        self.assertIn(
            "cameraLinkTo(",
            intro_body,
            "playSpawnIntroCamera must use cameraLinkTo so the player stays safely on the ground",
        )
        self.assertIn(
            "self.survival_intro_active = true;",
            intro_body,
            "playSpawnIntroCamera must mark survival_intro_active while the camera descends",
        )
        coop = read_text("scripts/overlay319/coop/maps/mp/gametypes/_coopmode.gsc")
        self.assertIn(
            "self.survival_intro_active",
            coop,
            "_coopmode.gsc Callback_PlayerDamage must ignore damage while survival_intro_active is set",
        )

    def test_survival_downed_sets_ignoreme_and_ai_stops_melee_looping(self):
        ls = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_laststand.gsc")
        self.assertIn("self.ignoreme = true;", ls, "enterDowned must set self.ignoreme = true so actors stop melee-looping downed players")
        self.assertGreaterEqual(
            ls.count("self.ignoreme = false;"),
            2,
            "revivePlayer and finishBleedout must restore self.ignoreme = false",
        )
        surv = read_text("scripts/overlay319/coop/maps/mp/gametypes/_survival.gsc")
        melee_start = surv.index("survivalTryMelee(")
        melee_end = surv.index("survivalPickTarget(", melee_start)
        melee_body = surv[melee_start:melee_end]
        self.assertIn(
            "if ( !( target combatStanding() ) )",
            melee_body,
            "survivalTryMelee must return false immediately when target is downed so actors do not spam melee anims",
        )
        pick_start = surv.index("survivalPickTarget(")
        pick_end = surv.index("survivalCombatThink(", pick_start)
        self.assertIn(
            "survivalClosestPlayer( self.origin, true )",
            surv[pick_start:pick_end],
            "survivalPickTarget must only target standing players",
        )

    def test_survival_corner_hud_uses_crisp_fonts(self):
        surv = read_text("scripts/overlay319/coop/maps/mp/gametypes/_survival.gsc")
        hud_start = surv.index("initSurvivalCornerHud(")
        hud_end = surv.index("updateCornerCash(", hud_start)
        hud_body = surv[hud_start:hud_end]
        self.assertNotIn(
            '"bigfixed"',
            hud_body,
            "initSurvivalCornerHud must not upscale low-res bigfixed font (produces jagged/fuzzy cash counter)",
        )
        self.assertIn('"hudsmall"', hud_body)
        self.assertIn('"hudbig"', hud_body)

    def test_survival_kiosk_restores_openpopupmenu_for_cursor_lock(self):
        kiosk = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_kiosk.gsc")
        open_start = kiosk.index("\nopen( station )")
        open_end = kiosk.index("\nclose()", open_start)
        open_body = kiosk[open_start:open_end]
        self.assertIn("self openMenu( menu ) == 1", open_body)
        self.assertIn(
            "self openpopupMenu( menu ) != 1",
            open_body,
            "_survival_kiosk.gsc open() must call openpopupMenu( menu ) after openMenu( menu ) to lock POV and show cursor",
        )

    def test_survival_revive_hold_visible_and_listens_for_menuresponse(self):
        ls = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_laststand.gsc")
        self.assertIn("elem.hidewheninmenu = false;", ls, "revive progress HUD must stay visible while respawnpopupmenurevive is open")
        self.assertIn('self setDontTarget( true );', ls, "enterDowned must call setDontTarget(true) so C++ codol_actor drops downed player")
        self.assertGreaterEqual(ls.count('self setDontTarget( false );'), 2, "revivePlayer and finishBleedout must restore setDontTarget(false)")
        self.assertIn('waittill( "menuresponse", menu, response )', ls, "_survival_laststand.gsc must handle use_token menuresponse from respawnpopupmenurevive")

    def test_survival_soldier_no_melee_while_firing_and_actor_muzzle_flash(self):
        combat = read_text("scripts/overlay319/coop/animscripts/coop_soldier_combat.gsc")
        self.assertIn("survival_melee_swing", combat, "coop_soldier_combat.gsc must only play melee anim when an actual melee swing was triggered, not while shooting")
        mb = read_text("src/codol/script/codol_script_magicbullet.c")
        self.assertIn("G_AddEvent(owner, EV_FIRE_WEAPON, 0)", mb, "magicBullet with ET_ACTOR owner must fire EV_FIRE_WEAPON on the actor for tag_flash muzzle flash")

    def test_survival_wave_banner_no_overlap_and_score_reward_animated(self):
        surv = read_text("scripts/overlay319/coop/maps/mp/gametypes/_survival.gsc")
        self.assertIn("showKillReward( cashEarned, bountyBase )", surv)
        self.assertIn("attacker.score += bountyBase;", surv)
        loop_start = surv.index("survivalLoop()")
        loop_body = surv[loop_start:]
        self.assertIn("wait( 3.0 );", loop_body, "survivalLoop must wait for wave-clear banner to finish before showing next-wave countdown")
        econ = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_economy.gsc")
        self.assertIn('"hudbig"', econ)
        self.assertIn("wait( 0.05 );", econ, "showKillReward must yield one snapshot frame before moveOverTime so upward float animates visibly")

    def test_survival_010_p0_modes_and_hero_waves_wired(self):
        surv = read_text("scripts/overlay319/coop/maps/mp/gametypes/_survival.gsc")
        self.assertIn('getDvarInt( "scr_survival_plus_mode" )', surv)
        self.assertIn('getDvarInt( "scr_survival_unlimited_waves" )', surv)
        self.assertIn('getDvarInt( "scr_survival_hero" )', surv)
        self.assertIn("_survival_equipment::init()", surv)
        self.assertIn("_survival_equipment::watchThrows()", surv)
        self.assertIn("_survival_endless::initMapRoster()", surv)
        self.assertIn("_survival_endless::groundRoster(", surv)
        self.assertIn("_survival_endless::airRoster(", surv)
        self.assertIn("_survival_endless::scaleHealth(", surv)
        self.assertIn("_survival_plus_enemies::init()", surv)
        self.assertIn("_survival_plus_events::init()", surv)
        self.assertIn("_survival_plus_support::init()", surv)
        self.assertIn("_survival_plus_events::waveStarted(", surv)
        self.assertIn("_survival_plus_events::recordKill(", surv)
        self.assertIn("heroWaveSpec(", surv)

    def test_survival_010_p1_air_armor_radar_scavenger_podium_and_revive(self):
        for rel in (
            "scripts/overlay319/survival/maps/mp/gametypes/_r1xo_survival_air.gsc",
            "scripts/overlay319/survival/maps/mp/gametypes/_r1xo_survival_hud_ext.gsc",
            "scripts/overlay319/survival/maps/mp/gametypes/_survival_laststand.gsc",
            "scripts/overlay319/survival/maps/mp/gametypes/_survival_match.gsc",
        ):
            self.assertTrue((ROOT / rel).is_file(), f"missing {rel}")
            text = read_text(rel)
            self.assertIn("SPDX-License-Identifier: AGPL-3.0-or-later", text)
            errs = lint_gsc.lint_lines(text.splitlines(True), rel, forbid_numeric_font=True)
            self.assertEqual([], errs, f"GSC lint errors in {rel}: {errs}")

        for rel in (
            "scripts/overlay319/coop/maps/mp/gametypes/_survival.gsc",
            "scripts/overlay319/coop/maps/mp/gametypes/_coopmode.gsc",
        ):
            text = read_text(rel)
            self.assertIn("SPDX-License-Identifier: AGPL-3.0-or-later", text)

        air = read_text("scripts/overlay319/survival/maps/mp/gametypes/_r1xo_survival_air.gsc")
        self.assertIn("spawnChopper(", air)
        self.assertIn("airEntryRoute(", air)
        self.assertIn("aircraftDestroyed(", air)

        hud_ext = read_text("scripts/overlay319/survival/maps/mp/gametypes/_r1xo_survival_hud_ext.gsc")
        self.assertIn("initArmorHud(", hud_ext)
        self.assertIn("absorbArmorDamage(", hud_ext)
        self.assertIn("radarSweepLoop(", hud_ext)
        self.assertIn("revealOnShot(", hud_ext)
        self.assertIn("maybeDropScavenger(", hud_ext)

        coop = read_text("scripts/overlay319/coop/maps/mp/gametypes/_coopmode.gsc")
        self.assertIn("absorbArmorDamage(", coop)
        self.assertIn("pickSurvivalRespawnLocation(", coop)

        ls = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_laststand.gsc")
        self.assertIn("pickBackpackPistol(", ls)
        self.assertIn("startReviveProtection(", ls)
        self.assertIn("specialty_painkiller", ls)
        self.assertIn("watchSpectatorTokenRedeploy(", ls)

        match = read_text("scripts/overlay319/survival/maps/mp/gametypes/_survival_match.gsc")
        self.assertIn("rankPlayersByScore(", match)
        self.assertIn("showPlayerOutcome(", match)
        self.assertIn("sendClientMatchData(", match)
        self.assertIn("recordKillChallenge(", match)
        self.assertIn("recordEndlessMilestone(", match)


if __name__ == "__main__":
    unittest.main(verbosity=2)
