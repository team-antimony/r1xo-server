#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Regression tests for bot vs. human player isolation across server C/C++ and GSC."""

from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parent.parent


def read_text(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8", errors="replace")


class TestR1xoBotPlayerIsolation(unittest.TestCase):
    def test_direct_connect_sets_remote_address_before_client_connect(self):
        src = read_text("src/sv_client.c")
        m = re.search(
            r"void SV_DirectConnect\(netadr_t \*from\)\s*\{(.*?)^\}",
            src,
            re.S | re.M,
        )
        self.assertIsNotNone(m, "SV_DirectConnect not found")
        body = m.group(1)
        pos_addr = body.find("newcl->netchan.remoteAddress = *from;")
        pos_connect = body.find("ClientConnect(clientNum, newcl->scriptId)")
        self.assertGreater(pos_addr, 0, "SV_DirectConnect must set remoteAddress before ClientConnect")
        self.assertGreater(pos_connect, 0, "ClientConnect call not found in SV_DirectConnect")
        self.assertLess(
            pos_addr,
            pos_connect,
            "newcl->netchan.remoteAddress must be populated before ClientConnect so NA_BOT==0 never misidentifies humans",
        )

    def test_client_is_bot_rejects_free_slots_and_is_shared_with_gsc_field(self):
        bot_c = read_text("src/codol/player/codol_bot.c")
        m = re.search(
            r"int CODOL_ClientIsBotClient\(unsigned client\)\s*\{(.*?)^\}",
            bot_c,
            re.S | re.M,
        )
        self.assertIsNotNone(m, "CODOL_ClientIsBotClient not found")
        body = m.group(1)
        self.assertIn("CS_CONNECTED", body, "CODOL_ClientIsBotClient must not treat CS_FREE zeroed slots as bots")
        self.assertIn("BOT-Client", body, "CODOL_ClientIsBotClient must recognize connecting bots during ClientConnect")

        fields = read_text("src/g_client_fields.cpp")
        m2 = re.search(
            r"void __cdecl ClientScr_GetBotStatus\(.*?\)\s*\{(.*?)^\}",
            fields,
            re.S | re.M,
        )
        self.assertIsNotNone(m2, "ClientScr_GetBotStatus not found")
        self.assertIn(
            "CODOL_ClientIsBotClient",
            m2.group(1),
            "player.isbot must delegate to CODOL_ClientIsBotClient",
        )

    def test_per_slot_bot_state_reset_wired_into_client_and_game_resets(self):
        bot_c = read_text("src/codol/player/codol_bot.c")
        self.assertIn("void CODOL_ResetBotClient(unsigned client)", bot_c)
        self.assertIn("void CODOL_ResetAllBotClients(void)", bot_c)
        self.assertIn("CODOL_BotResetAnalogMove", bot_c)

        reset_c = read_text("src/codol/snapshot/codol_game_reset.c")
        self.assertIn("CODOL_ResetBotClient(client)", reset_c)
        self.assertIn("CODOL_ResetAllBotClients()", reset_c)
        self.assertIn("CODOL_ResetScoreboardSkillWarning(client)", reset_c)

    def test_bot_analog_move_guards_against_human_slots(self):
        pmove = read_text("src/codol/player/codol_pmove_c1.c")
        m = re.search(
            r"int CODOL_BotAnalogMove\(.*?\)\s*\{(.*?)^\}",
            pmove,
            re.S | re.M,
        )
        self.assertIsNotNone(m, "CODOL_BotAnalogMove not found")
        self.assertIn(
            "CODOL_ClientIsBotClient",
            m.group(1),
            "CODOL_BotAnalogMove must never apply to a human client",
        )
        self.assertIn("void CODOL_BotResetAnalogMove(int client)", pmove)

    def test_sv_bots_script_methods_reject_human_players(self):
        sv_bots = read_text("src/sv_bots.cpp")
        for fn in ("scr_botmoveto", "scr_botlookat", "scr_botlookatplayer", "Bot_SetBotWeapon"):
            m = re.search(rf"{fn}\(.*?\)\s*\{{(.*?)^\}}", sv_bots, re.S | re.M)
            self.assertIsNotNone(m, f"{fn} not found in sv_bots.cpp")
            self.assertIn(
                "CODOL_ClientIsBotClient",
                m.group(1),
                f"{fn} must guard against mutating g_botai for a human client",
            )

    def test_add_bot_and_drop_client_hygiene_and_human_heartbeats(self):
        sv_client = read_text("src/sv_client.c")

        # SV_AddBotClient must reset the same per-slot subsystems as SV_DirectConnect
        m_add = re.search(
            r"gentity_t \*SV_AddBotClient\(char \*requested_name\)\s*\{(.*?)^\}",
            sv_client,
            re.S | re.M,
        )
        self.assertIsNotNone(m_add, "SV_AddBotClient not found")
        for fn in (
            "CODOL_MatchReportClientDropped",
            "CODOL_DiveResetClient",
            "CODOL_PmoveTraceResetClient",
            "CODOL_PacingResetClient",
            "CODOL_ResetClientOriginPolicy",
        ):
            self.assertIn(fn, m_add.group(1), f"SV_AddBotClient missing {fn}")

        # SV_DirectConnect first-human heartbeat must not be masked by bots
        m_dc = re.search(
            r"void SV_DirectConnect\(netadr_t \*from\)\s*\{(.*?)^\}",
            sv_client,
            re.S | re.M,
        )
        self.assertIsNotNone(m_dc)
        dc_tail = m_dc.group(1)[-600:]
        self.assertIn("NA_BOT", dc_tail, "SV_DirectConnect heartbeat check must count humans separately from bots")

        # SV_DropClientInternal must clear legacy_pbguid on bot free and heartbeat when last human leaves
        m_drop = re.search(
            r"void SV_DropClientInternal\(.*?\)\s*\{(.*?)^\}",
            sv_client,
            re.S | re.M,
        )
        self.assertIsNotNone(m_drop)
        self.assertIn("legacy_pbguid[0]", m_drop.group(1))
        drop_tail = m_drop.group(1)[-600:]
        self.assertIn("NA_BOT", drop_tail, "SV_DropClientInternal last-client heartbeat must check for remaining humans")

    def test_svc_status_exposes_human_count(self):
        sv_main = read_text("src/sv_main.c")
        m = re.search(
            r"void SVC_Status\(\s*netadr_t \*from\s*\)\s*\{(.*?)^\}",
            sv_main,
            re.S | re.M,
        )
        self.assertIsNotNone(m, "SVC_Status not found")
        self.assertIn("g_humanplayers", m.group(1), "SVC_Status must emit g_humanplayers")
        self.assertIn("NA_BOT", m.group(1), "SVC_Status must distinguish humans from NA_BOT")

    def test_listen_status_counts_only_human_clients(self):
        listen_c = read_text("src/codol/listen/r1xo_listen.c")
        m = re.search(
            r"static void refresh_status_from_engine\(void\)\s*\{(.*?)^\}",
            listen_c,
            re.S | re.M,
        )
        self.assertIsNotNone(m, "refresh_status_from_engine not found")
        self.assertIn(
            "NA_BOT",
            m.group(1),
            "r1xo_listen client_count must exclude NA_BOT clients",
        )

    def test_scoreboard_skips_skill_profile_lookup_for_bots(self):
        sb = read_text("src/codol/stats/codol_scoreboard_sender.c")
        m = re.search(
            r"void CODOL_SendScoreboard\(gentity_t \*entity\)\s*\{(.*?)^\}",
            sb,
            re.S | re.M,
        )
        self.assertIsNotNone(m)
        self.assertIn(
            "NA_BOT",
            m.group(1),
            "CODOL_SendScoreboard must skip profile skill lookup for bots",
        )

    def test_gsc_scripts_check_isbot_for_human_only_events(self):
        gamelogic = read_text("scripts/overlay319/maps/mp/gametypes/_gamelogic.gsc")
        m_gl = re.search(r"hasSpawnedHuman\(\)\s*\{(.*?)^\}", gamelogic, re.S | re.M)
        self.assertIsNotNone(m_gl)
        self.assertIn("isBot()", m_gl.group(1), "hasSpawnedHuman must check player isBot()")

        playerlogic = read_text("scripts/overlay319/maps/mp/gametypes/_playerlogic.gsc")
        m_pl = re.search(r"Callback_PlayerConnect\(\)\s*\{(.*?)^\}", playerlogic, re.S | re.M)
        self.assertIsNotNone(m_pl)
        self.assertIn("isBot()", m_pl.group(1), "Callback_PlayerConnect must gate human-only stats/matchdata on isBot()")

        m_xp = re.search(r"setRestXPGoal\(\)\s*\{(.*?)^\}", playerlogic, re.S | re.M)
        self.assertIsNotNone(m_xp)
        self.assertIn("isBot()", m_xp.group(1), "setRestXPGoal must check self isBot()")

        codol_bots = read_text("scripts/overlay319/maps/mp/gametypes/_codol_bots.gsc")
        m_mb = re.search(r"maintainBots\(\)\s*\{(.*?)^\}", codol_bots, re.S | re.M)
        self.assertIsNotNone(m_mb)
        self.assertIn("isBot()", m_mb.group(1), "maintainBots must check player isBot()")

        infect = read_text("scripts/overlay319/maps/mp/gametypes/_r1xo_infect319.gsc")
        m_inf = re.search(r"inf_key\(\)\s*\{(.*?)^\}", infect, re.S | re.M)
        self.assertIsNotNone(m_inf)
        self.assertIn("isBot()", m_inf.group(1), "inf_key must check self isBot()")

        damage = read_text("scripts/overlay319/maps/mp/gametypes/_damage.gsc")
        m_dmg = re.search(r"codolDeathShouldTrace\([^)]*\)\s*\{(.*?)^\}", damage, re.S | re.M)
        self.assertIsNotNone(m_dmg)
        self.assertIn("isBot()", m_dmg.group(1), "codolDeathShouldTrace must check who isBot()")


if __name__ == "__main__":
    unittest.main()
