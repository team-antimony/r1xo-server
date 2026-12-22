/* CoDOL DMZ script entity methods (server).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_SCRIPT_DMZ_H
#define CODOL_SCRIPT_DMZ_H
#include "scr_vm.h"
#ifdef __cplusplus
extern "C" {
#endif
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
#ifdef __cplusplus
}
#endif
#endif
