/* Native CoDOL wire commands, independent of the IW3 assembly ABI.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_USERCMD_H
#define CODOL_USERCMD_H
#include "codol_msg.h"
#pragma pack(push, 8)

#define CODOL_MAX_USERCMDS 255
#define CODOL_WEAPON_IDS 1024

typedef struct {
    uint32_t serverTime, buttons;
    uint16_t angles[3], weapon, offHandIndex, altModeWeapon, meleeChargeYaw;
    uint8_t direction, meleeChargeDist, selectedLocation[2], selectedLocationAngle;
    uint8_t remoteAngles[2];
} codol_usercmd_t;

/* Atomic output: no partially decoded command is published on failure. */
int CODOL_ReadUsercmd(codol_msg_t *m, uint32_t key,
                      const codol_usercmd_t *from, codol_usercmd_t *to);
uint32_t CODOL_UsercmdKey(uint32_t ack, uint32_t checksum,
                         const uint8_t *command, size_t command_length);
/* Bot analog movement (2026-11-26). A command carries movement only as direction bits, which pmove turns into
 * forward/right of +-127: a bot could walk straight or at 45 degrees and nothing between, so following a path at
 * any other angle alternated straight / diagonal command by command and the body slid left and right under a
 * smooth walk animation (hit registration against it suffered). A bot stores the exact forward/right (-127..127)
 * for the command it built (keyed by the command's serverTime); pmove uses them instead of the bits for that
 * command only. Players never set them. */
void CODOL_BotSetAnalogMove(int client, uint32_t serverTime, float forward, float right);
/* 1 and the stored values when client's command at serverTime has analog movement */
int CODOL_BotAnalogMove(int client, uint32_t serverTime, float *forward, float *right);
void CODOL_BotResetAnalogMove(int client);

/* Gameplay input filter; preserves the original wire command. */
void CODOL_FilterUsercmd(const codol_usercmd_t *wire, codol_usercmd_t *game);

/* Separate asset-ID translation. Unknown IDs return -1, never truncate.
 * Loaders register the resolved native weapon after loading its definition. */
void CODOL_ResetWeaponMap(void);
void CODOL_SetDirectWeaponIdentity(int enable);
int CODOL_MapWeapon(unsigned wire, unsigned engine);
/* Replace both directions together. Entry zero is none; other native entries
 * must identify unique nonzero wire weapons. Failure preserves the old map. */
int CODOL_ReplaceWeaponMap(const int *wire_by_engine,unsigned count);
/* Bumped by every change to the map above, so a cached producer can tell. */
unsigned CODOL_WeaponMapGeneration(void);
int CODOL_WeaponToEngine(unsigned wire);
int CODOL_WeaponToWire(unsigned engine);
#pragma pack(pop)
#endif
