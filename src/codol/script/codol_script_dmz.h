/* CoDOL DMZ script entity methods (server).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_SCRIPT_DMZ_H
#define CODOL_SCRIPT_DMZ_H
#include "scr_vm.h"
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
struct playerState_s;
/* <entity> codol_dmzsetbroadcast(): keep a geometry-free compass anchor in
 * every client snapshot. */
void CODOL_Scr_DmzSetBroadcast(scr_entref_t ref);
/* <anchor> codol_dmzsetcompassdisc( <color/type 0..15>, <radius> ): publish
 * the entity as a 3.19 compass disc (events 171/172) whose target entity is
 * the anchor itself (wire field +132). */
void CODOL_Scr_DmzSetCompassDisc(scr_entref_t ref);
/* <anchor> codol_dmzclearcompassdisc(): remove the disc (event 173). */
void CODOL_Scr_DmzClearCompassDisc(scr_entref_t ref);
/* codol_dmzsetsunlight([r, g, b[, r1, g1, b1, durationSec]]): publish CS 8
 * sun color override / lerp (3.19 sub_60E020). 0 args resets to map default. */
void CODOL_Scr_DmzSetSunLight(void);
/* <player> codol_dmzsetgastint( <active>[, <durationMs>] ): send reliable
 * command 'T' (3.19 sub_6127B0) for DMZ circle gas screen tint. */
void CODOL_Scr_DmzSetGasTint(scr_entref_t ref);
/* <player> codol_dmzrefreshloadouts(): send reliable command "9 refresh_loadouts "
 * to synchronize the retail 3.19 DMZ Scaleform HUD and drag-bag panel. */
void CODOL_Scr_DmzRefreshLoadouts(scr_entref_t ref);
/* codol_dmzprecomposeweapon( <weaponName> ): pre-register a 3.19 composed
 * weapon slot before players join so pickup switchToWeapon renders immediately
 * instead of falling back to an invisible plain weapon id. */
void CODOL_Scr_DmzPrecomposeWeapon(void);
/* codol_dmzsetmatchstat( <slot 0..7>, <value> ): update global DMZ gate-12
 * telemetry (0=shots, 1=alive, 2=total, 3=loot, 4=prematch, 5=day,
 * 6=circle_sec, 7=stage) driving the map Jumbotron and In Play X/Y HUD. */
void CODOL_Scr_DmzSetMatchStat(void);
/* <player> codol_dmzsetbagslot( <slot 11..14>, <value> ): update per-client
 * DMZ gate-12 bag slots (11..13=attachments 5/6/7, 14=healing 4; 0 clears). */
void CODOL_Scr_DmzSetBagSlot(scr_entref_t ref);
/* <player> codol_dmzsetweaponattach( <slot 0|1>, <weaponName>, <tokens> ):
 * resolve space-separated DMZ attachment tokens (silencer, flashhider, eotech,
 * rmr, acog, thermal, xmags, fastmags) against 3.19's mounted weapon parts,
 * precompose the resulting weapon, and bind it to the player's slot. Returns
 * the number of mounted parts (0 when clearing or incompatible). */
void CODOL_Scr_DmzSetWeaponAttach(scr_entref_t ref);
/* Per-client DMZ armor store (wired to codol_setarmor/codol_getarmor and
 * published in 3.19 playerState stats[4] at ps+436). */
void CODOL_DmzSetArmor(int client, int amount);
int CODOL_DmzGetArmor(int client);
void CODOL_DmzResetClient(int client);
void CODOL_DmzResetAll(void);
/* Populate 3.19 DMZ playerState stats[4] (armor), stats[9..12] (reserve ammo
 * pools), and stats[15..16] (mp/dmzLoot.csv weapon slot rows) during dmz/tdmz. */
void CODOL_DmzFillPlayerStats(int client, const struct playerState_s *ps,
                              int32_t stats[17], unsigned *stats_mask);
/* Populate 3.19 DMZ trailing gate 12 (ps+14388..14451) during dmz/tdmz. */
void CODOL_DmzFillGate12(int client, uint16_t out[16], uint16_t *mask);
#ifdef __cplusplus
}
#endif
#endif
