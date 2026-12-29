/* QA 3.3.3.3 inventory for the snapshot tail: equipped weapons, clips and reserves in the
 * QA client's numbering. Weapon ids are net-const slots - 5443; the ammo/clip keys replay the
 * client's registration order (the net-const list) through a second weapon registry.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_QA_INVENTORY_H
#define CODOL_QA_INVENTORY_H
#include "codol_player_arrays.h"
#include "player.h"
#ifdef __cplusplus
extern "C" {
#endif

/* Fill stats, the 15 equipped-weapon slots, clip and reserve records from the live
 * playerState. Returns 1, or 0 when a held weapon has no QA counterpart (nothing written). */
int CODOL_QABuildPlayerArrays(const playerState_t *ps, codol_player_array_updates_t *out);
/* Engine weapon index -> QA id (0 for none, -1 unknown). */
int CODOL_QAWeaponFromEngine(unsigned engine);
/* Engine weapon -> the QA id the client holds: the composed gun with its attachment parts
 * (a composed variant, published when first needed), else the per-base composed id, else the
 * plain id. 0 none, -1 unknown. */
int CODOL_QAWeaponHeldId(unsigned engine);
/* The same for one client's gun: a gun the client dual-wields through a QA akimbo part is composed with that
 * part (codol_qa_loadout.h). Client -1, or a gun without it, answers CODOL_QAWeaponHeldId. */
int CODOL_QAWeaponHeldIdFor(int client, unsigned engine);
/* QA camo index (composed name field 3) of camo item `item` ("cam_valentinetommygunevent" -> 72) from
 * codol_qaWeaponCamosPath; 0 when it is not a camo the client knows. */
unsigned CODOL_QACamoIndex(const char *item);
/* The camo the giving class put on plain QA weapon `weapon` (one per weapon name; 0 clears). */
void CODOL_QASetWeaponCamo(const char *weapon, unsigned camo);
/* Give every loaded gun the QA client's fire/rechamber/raise/drop durations
 * (codol_qaWeaponTimesPath), so the server's weapon states last as long as the client's
 * animations and prediction. Cheap when nothing new was registered; call every frame. */
void CODOL_QAApplyWeaponTimes(void);
/* Mid-match announcements: advance pending client acknowledgements. */
void CODOL_QATickAnnouncements(void);
void CODOL_QAClientSentGamestate(int client);

/* 3.19.26.22 weapon numbers (codol_319_csmap.h) <-> engine weapons, by name. */
int CODOL_319WeaponToEngineOwned(const playerState_t *ps, unsigned id319);
int CODOL_319WeaponFromEngine(unsigned engine);
/* Precompose a 3.19 weapon with its declared default parts so its composed slot is
 * announced before first use (players' Last Stand pistols, Survival/PvE actor guns). */
int CODOL_319PrecomposeGun(const char *gun, const char *akimbo_part);
/* the 3.19 number a player's engine weapon goes out as (a composed 3.19 weapon when the server composes it) */
int CODOL_319WeaponForClient(int client, unsigned engine);
/* the 3.19 number a linked world-gun mover goes out as: player client's composed gun when
 * owner >= 0, else the default-parts composed 3.19 gun for an actor/world mover. */
int CODOL_319WeaponForWorldGun(int owner, unsigned engine);
/* Per-client alias between server's reserved composed alt-fire slot (parent + 1) and the slot
 * the 3.19 client actually allocated for that alt-fire (e.g. after gamestate precomposed weapons). */
void CODOL_319RecordClientAltWire(int client, unsigned server_alt, unsigned client_alt);
unsigned CODOL_319ClientAltToServer(int client, unsigned client_alt);
unsigned CODOL_319ServerAltToClient(int client, unsigned server_alt);
int CODOL_319IsClientAltWireReserved(unsigned slot);
#ifdef __cplusplus
}
#endif
#endif
