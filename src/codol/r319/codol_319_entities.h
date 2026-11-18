/* CoD Online 3.19.26.22 entity list (codoMP_319 only).
 *
 * 3.19's CL_ParsePacketEntities (sub_471010) and MSG_ReadDeltaEntity (sub_671170) read QA's format: entity number
 * (bit: previous + 1; else bit: 11-bit absolute, else previous + 9 bits), remove bit, changed bit, a "codes -83..-78
 * from zero" bit, lastChanged in 6 bits and mode-3 field gaps, each field by MSG_ReadDeltaField (sub_6701D0, QA's
 * codes). What differs is the tables: 24 eTypes x 63 fields at 0xDA9330 (QA 23 x 61), an entityState of 280 bytes
 * with one more union word and a 3-bit field at +168, events four slots at +184..+208 (QA +176..+200), weapons at
 * +216, legs/torso at +220/+224 in 12 bits, event entities from eType 23 (QA 22) and 185 events (QA 162).
 * Tables: codol_319_entity_tables.inc (tools/r319/gen_319_entity_tables.py).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_319_ENTITIES_H
#define CODOL_319_ENTITIES_H
#include "codol_msg.h"
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

/* every unit sees the same layout: sv_snapshot.c includes this under a #pragma pack(1) from the engine
 * headers, and the writer read cmds at +12 while the caller had put it at +9 (codoMP_319 crash, 2026-11-16) */
#pragma pack(push, 8)
#define CODOL_319_ETYPE_TABLES 24      /* 0..21 as QA, 22 new in 3.19, 23 = event entities */
#define CODOL_319_ET_EVENTS 23         /* eType of an event entity = 23 + 3.19 event */
#define CODOL_319_ENTITY_FIELDS 63
#define CODOL_319_EVENTS 185
#define CODOL_319_ET_GENERAL 0
#define CODOL_319_ET_PLAYER 1
#define CODOL_319_ENTITY_NONE 2047
#define CODOL_319_MAX_ENTITIES 1024
/* entityState offsets 3.19 reads */
#define CODOL_319_ES_EVENT0 184        /* four {event, param} slots, 8 bytes apart */
#define CODOL_319_ES_EVENT_PARM 176    /* eventParm (-93) */
#define CODOL_319_ES_WEAPON 216        /* current | primary << 16 (players), weapon */
#define CODOL_319_ES_LEGS 220
#define CODOL_319_ES_TORSO 224

/* One entity in 3.19's entityState: field[i] is row i of the eType's table (raw 32-bit words, float bits for float
 * codes); event_param[k] goes with the event in slot k (+184 + 8k). */
typedef struct {
    unsigned number;                   /* 0..2046 */
    unsigned etype;                    /* 3.19 eType (23 + event for event entities) */
    uint32_t field[CODOL_319_ENTITY_FIELDS];
    uint32_t event_param[4];
    uint32_t server_time;
} codol_319_entity_t;

/* Row i of eType t ({3.19 offset, code, hint, engine C1 wire offset or -1}); NULL past the table. */
const short *CODOL_319EntityField(unsigned etype, unsigned index);
/* The row index of a 3.19 offset in eType t's table, or -1. */
int CODOL_319EntityFieldAt(unsigned etype, unsigned offset);
unsigned CODOL_319EventParamBits(unsigned event);           /* 0 for none / unknown */
const char *CODOL_319EventName(unsigned event);
/* Engine BGEvent -> 3.19 event, -1 when 3.19 has none. */
int CODOL_319EventFromEngine(unsigned engine_event);

/* Full list (deltaNum 0): every entity written from zero, ended by 2047. An entity whose value the codecs cannot
 * carry (an origin outside the 16-bit range around the map centre) is left out of the frame (counted). */
int CODOL_Write319Entities(codol_msg_t *msg, const float center[3], const codol_319_entity_t *entities, size_t n);
/* Delta list against `old` (the list the client holds from the base snapshot): unmentioned entities are carried
 * over. counts = kept, changed, added, removed. 0 = cannot (the caller sends a full snapshot). */
int CODOL_Write319EntitiesDelta(codol_msg_t *msg, const float center[3], const codol_319_entity_t *entities,
                                size_t n, const codol_319_entity_t *old, size_t old_n, unsigned counts[4]);
const char *CODOL_319EntitiesFailure(void);
unsigned CODOL_319EntitiesSkipped(void);
#pragma pack(pop)

#ifdef __cplusplus
}
#endif
#endif
