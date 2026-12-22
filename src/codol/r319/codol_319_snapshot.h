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

/* Canonical per-client wire values for delta comparison across snapshots. */
typedef struct {
    uint32_t val[CODOL_319_CLIENT_FIELDS];
} codol_319_client_wire_t;

/* One actor composition record (3.19's actor channel, sub_471980: 88 bytes, 24 fields at 0xDA63E8). field[i] is row i
 * of that table: 8 base model (10 bits), 13/14/16/18 part models, 23/15/17/19 their tags (6 bits), 12 part flags,
 * 20 the entity this composes. 3.19 moved the tail fields (+0x40..) of QA's record; the rest sit at QA's offsets. */
#define CODOL_319_ACTOR_FIELDS 24
typedef struct {
    unsigned number;                        /* composition slot 0..31, ascending */
    uint32_t field[CODOL_319_ACTOR_FIELDS];
} codol_319_actor_t;
/* the default record a new actor is coded against (row values); a field left at it is not sent */
const uint32_t *CODOL_319ActorDefault(void);

/* One actor animation command in 3.19's terms: the type as the server's journal numbers it (1 clear, 2 clear-all, 3 anim,
 * 4 knob, 5 knob-all, 6 set-time), the entity, the animation numbers (12 bits, 0 = none; id2 is the root of a knob-all)
 * and the weights. */
typedef struct {
    uint32_t time;
    uint16_t entity, id, id2;
    uint8_t type, arg2;
    float goal_weight, playback_rate, blend, fraction;
} codol_319_animcmd_t;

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
    const codol_319_actor_t *actors;        /* ascending slots; every snapshot is written from an empty baseline */
    size_t nactors;
    const codol_319_animcmd_t *anims;       /* actor animation commands (sub_471D80), NULL / 0: none */
    size_t nanims;
    /* delta: deltaNum = delta_num (messages back), the entity list written against old */
    uint8_t delta_num;
    const codol_319_entity_t *old;
    size_t old_n;
    unsigned counts[4];                     /* out (delta): kept, changed, added, removed */
    /* optional client delta (32-slot arrays indexed by client slot 0..31):
     * when delta_num > 0 and old_clients != NULL, only added/removed/changed client fields are sent;
     * when cur_clients_out != NULL, the built client wire states are written there for the delta ring. */
    const codol_319_client_wire_t *old_clients;
    uint32_t old_client_mask;
    codol_319_client_wire_t *cur_clients_out;
    uint32_t *cur_client_mask_out;
    /* optional glass delta (const/mutable codol_glass_wire_piece_t[CODOL_GLASS_MAX_PIECES]) */
    const void *old_glass;
    size_t old_glass_count;
    void *cur_glass_out;
    size_t *cur_glass_count_out;
    /* optional 7-slot Zarena skill block (pre-obj gate 1, ps+14560..14615) */
    int16_t zarena_skills[7];
    /* optional 16-slot DMZ telemetry & bag block (trailing gate 12, ps+14388..14451:
     * 0=shots, 1=alive, 2=total, 3=loot, 4=prematch, 5=day, 6=circle_sec, 7=stage,
     * 11..13=attachments 5/6/7, 14=healing 4; 0x1FFF clears a slot in sub_52BA80). */
    uint16_t dmz_gate12[16];
    uint16_t dmz_gate12_mask;
} codol_319_snapshot_t;

/* The whole message (commands, snapshot, EOF 5) into a new, unsplit msg. 0 = failed (msg->overflowed set; the
 * reason in CODOL_319SnapshotFailure). */
int CODOL_Write319Snapshot(msg_t *msg, codol_319_snapshot_t *snap);
const char *CODOL_319SnapshotFailure(void);
/* the marketplace item id of the character client `slot` wears (sv_snapshot.c) */
unsigned CODOL_319CharacterItem(int slot);
/* the look a client entry carries: operator item id, 384-bit worn mask, gender (-1 unknown); sv_snapshot.c */
void CODOL_319CharacterLook(int slot, unsigned *op, uint32_t mask[12], int *gender);
/* The killcam playercard of a client entry, as the client sent it ("r1card", sv_snapshot.c): rank (field 43, 8 bits),
 * prestige (49, 8), then rows of mp/callsignIcon (51, 10), callsignTitle (52, 10), callsignBackground (53, 11),
 * callsignNameplate (54, 10) and callsignFrame (55, 10). Set rejects a value wider than its field. */
#define CODOL_319_CARD_VALUES 7
int CODOL_319SetClientCard(int slot, const unsigned v[CODOL_319_CARD_VALUES]);
int CODOL_319ClientCard(int slot, unsigned v[CODOL_319_CARD_VALUES]);   /* 0: none sent */
void CODOL_319ResetClientCard(int slot);
#pragma pack(pop)

#ifdef __cplusplus
}
#endif
#endif
