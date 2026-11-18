/* CoD Online 3.19.26.22 snapshot message (codoMP_319).
 *
 * CL_ParseSnapshot sub_471E90: long serverTime, byte deltaNum, byte snapFlags, the player state (sub_671D80: the
 * field list, then the inventory and 17 section gates), actor animation commands (sub_471D80), actors (sub_471980),
 * entities (sub_471010, codol_319_entities.h), clients (sub_471560: 87-field client states, table 0xDA8078) and
 * glass (sub_4475F0, QA's format); the message ends with 5 (3.19's svc_EOF; QA 6).
 *
 * Client entries (3.19 client table, verified in cgame 0x54BC50 where it copies the states into clientinfo):
 *   36  +4    team, 11 bits (cgame keeps oldTeam = team; team = cs+4)
 *   2..7 +152..+172  ability masks (6 words), 8..16 +176..+208 and 60..86 +212..+316 the 36 ability values
 *   17 / 18 / 19 +336 / +340 / +344  character type / gender / skin; 21..32 +76..+120 twelve character item ids
 *   (appearance is not sent: the 3.19 item ids are not known to the server yet; the arms come from codol_319Arms).
 * Player names are configstrings 2452 + client (3.19 sub_516A20, CGAME_PLAYERRENAMES), not client fields.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_319_SNAPSHOT_H
#define CODOL_319_SNAPSHOT_H
#include "codol_319_entities.h"
#include "codol_qa_gamestate.h"
#include "codol_qa_playerstate.h"
#ifdef __cplusplus
extern "C" {
#endif

/* every unit sees the same layout: sv_snapshot.c includes this under a #pragma pack(1) from the engine
 * headers, and the writer read cmds at +12 while the caller had put it at +9 (codoMP_319 crash, 2026-11-16) */
#pragma pack(push, 8)
#define CODOL_319_CLIENT_FIELDS 87
#define CODOL_319_CF_TEAM 36

typedef struct {
    uint32_t reliable_ack, server_time;
    uint8_t snap_flags;
    const codol_qa_bincmd_t *cmds;          /* reliable commands in front of the snapshot */
    size_t ncmds;
    const codol_qa_playerstate_t *ps;       /* NULL: an all-zero player state */
    const codol_qa_client_t *clients;       /* ascending slots; ignored in a delta (the base's are carried) */
    size_t nclients;
    const float *center;                    /* map centre (configstring 16): entity origins are encoded around it */
    const codol_319_entity_t *entities;     /* ascending numbers */
    size_t nentities;
    /* delta: deltaNum = delta_num (messages back), the entity list written against old */
    uint8_t delta_num;
    const codol_319_entity_t *old;
    size_t old_n;
    unsigned counts[4];                     /* out (delta): kept, changed, added, removed */
} codol_319_snapshot_t;

/* The whole message (commands, snapshot, EOF 5) into a new, unsplit msg. 0 = failed (msg->overflowed set; the
 * reason in CODOL_319SnapshotFailure). */
int CODOL_Write319Snapshot(msg_t *msg, codol_319_snapshot_t *snap);
const char *CODOL_319SnapshotFailure(void);
/* the marketplace item id of the character client `slot` wears (sv_snapshot.c) */
unsigned CODOL_319CharacterItem(int slot);
/* the look a client entry carries: operator item id, 384-bit worn mask, gender (-1 unknown); sv_snapshot.c */
void CODOL_319CharacterLook(int slot, unsigned *op, uint32_t mask[12], int *gender);
#pragma pack(pop)

#ifdef __cplusplus
}
#endif
#endif
