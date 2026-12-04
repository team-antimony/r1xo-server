/* Per-client killcam look-at entity and per-entity birthtime state.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifdef CODOL_SERVER
#include "codol_killcam_state.h"
#include <stdint.h>
#include <string.h>

#define CODOL_KC_MAX_CLIENTS 64
#define CODOL_KC_MAX_GENTITIES 2048
#define CODOL_KC_ENTITYNUM_WORLD 2046

static int32_t client_killcam_lookat[CODOL_KC_MAX_CLIENTS];
static uint8_t client_killcam_lookat_init;

static int32_t entity_birthtime[CODOL_KC_MAX_GENTITIES];
static uint8_t entity_birthtime_set[CODOL_KC_MAX_GENTITIES];

static void ensure_lookat_init(void)
{
    int i;
    if (client_killcam_lookat_init) return;
    for (i = 0; i < CODOL_KC_MAX_CLIENTS; ++i) client_killcam_lookat[i] = -1;
    client_killcam_lookat_init = 1;
}

void CODOL_ResetClientKillCamLookAt(int clientNum)
{
    ensure_lookat_init();
    if (clientNum >= 0 && clientNum < CODOL_KC_MAX_CLIENTS)
        client_killcam_lookat[clientNum] = -1;
}

void CODOL_ResetAllClientKillCamLookAt(void)
{
    int i;
    for (i = 0; i < CODOL_KC_MAX_CLIENTS; ++i) client_killcam_lookat[i] = -1;
    client_killcam_lookat_init = 1;
}

int CODOL_SetClientKillCamLookAt(int clientNum, int entNum)
{
    ensure_lookat_init();
    if (clientNum < 0 || clientNum >= CODOL_KC_MAX_CLIENTS) return 0;
    if (entNum < -1 || entNum >= CODOL_KC_MAX_GENTITIES) return 0;
    client_killcam_lookat[clientNum] = entNum;
    return 1;
}

int CODOL_GetClientKillCamLookAt(int clientNum)
{
    ensure_lookat_init();
    if (clientNum < 0 || clientNum >= CODOL_KC_MAX_CLIENTS) return -1;
    return client_killcam_lookat[clientNum];
}

int CODOL_ResolveClientKillCamLookAt(int viewerClientNum, int killCamEntity)
{
    int explicit_ent = CODOL_GetClientKillCamLookAt(viewerClientNum);
    if (explicit_ent >= 0 && explicit_ent < CODOL_KC_ENTITYNUM_WORLD)
        return explicit_ent;
    if (killCamEntity >= 0 && killCamEntity < CODOL_KC_ENTITYNUM_WORLD &&
        viewerClientNum >= 0 && viewerClientNum < CODOL_KC_MAX_CLIENTS)
        return viewerClientNum;
    return -1;
}

void CODOL_ResetEntityBirthTime(unsigned entNum)
{
    if (entNum < CODOL_KC_MAX_GENTITIES) {
        entity_birthtime[entNum] = 0;
        entity_birthtime_set[entNum] = 0;
    }
}

void CODOL_ResetAllEntityBirthTimes(void)
{
    memset(entity_birthtime, 0, sizeof(entity_birthtime));
    memset(entity_birthtime_set, 0, sizeof(entity_birthtime_set));
}

void CODOL_SetEntityBirthTime(unsigned entNum, int timeMs)
{
    if (entNum < CODOL_KC_MAX_GENTITIES) {
        entity_birthtime[entNum] = timeMs;
        entity_birthtime_set[entNum] = 1;
    }
}

void CODOL_ClearEntityBirthTime(unsigned entNum)
{
    CODOL_ResetEntityBirthTime(entNum);
}

int CODOL_GetEntityBirthTime(unsigned entNum, int *outTimeMs)
{
    if (entNum >= CODOL_KC_MAX_GENTITIES || !entity_birthtime_set[entNum])
        return 0;
    if (outTimeMs) *outTimeMs = entity_birthtime[entNum];
    return 1;
}
#endif
