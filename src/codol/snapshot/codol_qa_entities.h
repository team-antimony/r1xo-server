/* QA 3.3.3.3 entity-list writer (ET_GENERAL only).
 *
 * Field evidence: the QA entityState table for ET_GENERAL (0xC525A8) — index 0
 * eType (-77), indices 2/3/4 lerp.pos.trBase[0..2] (-83/-82/-81). Section
 * framing: the independent decoder tests/qa_oracle/codol_snapshot.py entities().
 *
 * Only ET_GENERAL is written. Any other entity type has a different field
 * table whose index/encoding crosswalk is not established here, so it is
 * rejected rather than guessed.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_QA_ENTITIES_H
#define CODOL_QA_ENTITIES_H
#include "codol_msg.h"
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif

#define CODOL_QA_ENTITY_NONE 2047
/* QA CL_GetSnapshot (0x4F8FA0) keeps up to 1024 entities per snapshot. 256 cut mp_crash_tropical's
 * snapshots inside its ~250 script-model props, so the players' world weapons (later, higher-numbered
 * entities) were never sent and bots looked empty-handed. */
#define CODOL_QA_MAX_ENTITIES 1024

#define CODOL_QA_ET_GENERAL 0
#define CODOL_QA_ET_PLAYER 1
#define CODOL_QA_ET1_FIELDS 61
#define CODOL_QA_EVENTS 162
typedef struct {
    unsigned number;    /* entity number 0..2046 */
    unsigned etype;     /* QA eType: 0 ET_GENERAL, 1 ET_PLAYER, ... 22 + event for event entities */
    float origin[3];
    /* ET_PLAYER only (table 0xC52B68): yaw/pitch (-79), clientNum (6 bits),
     * groundEntityNum (-96, 2046 = world), lerp.eFlags (-98) */
    float pitch, yaw;
    unsigned client_num;
    int ground_entity;
    uint32_t eflags;
    /* ET_PLAYER, full form: when `full` is set every field of the QA type-1 table is written
     * from `field[i]` (raw 32-bit words, float bits for float codes; nonzero fields only),
     * the four event slots 11..14 (-94) as event number `field[i]` with parameter
     * `event_param[i-11]`, and the -97/-74/-72 times against `server_time`. The short
     * form above is used otherwise. */
    int full;
    uint32_t field[CODOL_QA_ET1_FIELDS];
    uint32_t event_param[4];
    uint32_t server_time;
} codol_qa_entity_t;
/* QA type-1 table entry {entityState offset, field code} and the per-event parameter
 * widths (g_typeParamBits), for builders and tests. */
const short *CODOL_QAEntityPlayerField(unsigned index);   /* {offset, code} or NULL */
/* Any QA eType's table (0..21; 22 and above use the event-entity table). */
#define CODOL_QA_ETYPE_TABLES 23
const short *CODOL_QAEntityTableField(unsigned qa_type, unsigned index);
unsigned CODOL_QAEventParamBits(unsigned qa_event);        /* 0 for unknown events */
/* Engine BGEvent -> QA event number, -1 when QA has none. */
int CODOL_QAEventFromEngine(unsigned engine_event);

/* Entities the last CODOL_WriteQAEntities left out (a value they could not carry) and why the
 * last one was left out or the list failed; empty when nothing went wrong. */
/* The entity list of a delta snapshot: `old` is the list the client holds from the base snapshot (what the full
 * writer was given, with nothing skipped). Returns 0 when this pair cannot be delta-coded; the caller then sends
 * a full snapshot. counts: entities carried over, changed, new, removed. */
int CODOL_WriteQAEntitiesDelta(codol_msg_t *msg, const float center[3],
                               const codol_qa_entity_t *entities, size_t n,
                               const codol_qa_entity_t *old, size_t old_n, unsigned counts[4]);
unsigned CODOL_QAEntitiesSkipped(void);
const char *CODOL_QAEntitiesFailure(void);
/* Writes `n` changed/added entities in ascending number order and the list terminator.
 * `center` is the map center from configstring 16, the same value the client uses to decode
 * the 16-bit origin form. An entity whose origin (non-finite or not representable against
 * that center) or a field value cannot be carried is left out of the list
 * (CODOL_QAEntitiesSkipped). Rejects a descending/duplicate number, a number out of range or
 * an unsupported eType, and leaves the message untouched. */
int CODOL_WriteQAEntities(codol_msg_t *msg, const float center[3],
                          const codol_qa_entity_t *entities, size_t n);

/* Debug: with codol_qa_delta_trace set, each snapshot and each entity the delta writer mentions is written as a
 * line to qa_delta_trace.log in the working directory. */
extern int codol_qa_delta_trace;
void CODOL_QADeltaTraceLine(const char *fmt, ...);

/* Why delta lists were refused since the last reset, as "reason xN, ..." (up to 8 distinct reasons). */
void CODOL_QADeltaFailures(char *out, size_t size, int reset);

#ifdef __cplusplus
}
#endif
#endif
