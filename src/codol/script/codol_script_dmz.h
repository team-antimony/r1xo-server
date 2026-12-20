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
#ifdef __cplusplus
}
#endif
#endif
