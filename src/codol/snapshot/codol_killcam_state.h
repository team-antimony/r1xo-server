/* Per-client killcam look-at entity and per-entity birthtime state.
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * Stored in side tables so retained IW3/CoD4x gclient_t, playerState_t, and
 * gentity_t layouts stay ABI-identical for retained x86 assembly. */
#ifndef CODOL_KILLCAM_STATE_H
#define CODOL_KILLCAM_STATE_H

#ifdef __cplusplus
extern "C" {
#endif

void CODOL_ResetClientKillCamLookAt(int clientNum);
void CODOL_ResetAllClientKillCamLookAt(void);
int CODOL_SetClientKillCamLookAt(int clientNum, int entNum);
int CODOL_GetClientKillCamLookAt(int clientNum);

/* Returns the entity number the killcam camera should look at for viewerClientNum:
 *   - explicit client->killcamentitylookat if in [0, ENTITYNUM_WORLD),
 *   - else viewerClientNum when tracking a valid killCamEntity (normal killcam
 *     where the viewer is the victim and script did not set killcamentitylookat),
 *   - else -1. */
int CODOL_ResolveClientKillCamLookAt(int viewerClientNum, int killCamEntity);

void CODOL_ResetEntityBirthTime(unsigned entNum);
void CODOL_ResetAllEntityBirthTimes(void);
void CODOL_SetEntityBirthTime(unsigned entNum, int timeMs);
void CODOL_ClearEntityBirthTime(unsigned entNum);
int CODOL_GetEntityBirthTime(unsigned entNum, int *outTimeMs);

#ifdef __cplusplus
}
#endif
#endif
