/* QA 3.3.3.3 entity-list writer. See codol_qa_entities.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_qa_entities.h"
#include "codol_delta.h"
#include <math.h>
#include <string.h>
#include <stdio.h>
#include <stdarg.h>

/* Why the last entity was left out or the last list failed, for the server's snapshot log. */
static char entity_failure[192];
static unsigned entities_skipped;
const char *CODOL_QAEntitiesFailure(void) { return entity_failure; }
unsigned CODOL_QAEntitiesSkipped(void) { return entities_skipped; }
static void field_failure(const codol_qa_entity_t *e, unsigned offset, int code, uint32_t v, const char *what)
{
    snprintf(entity_failure, sizeof(entity_failure), "entity %u type %u field +%u code %d value 0x%08x: %s",
             e->number, e->etype, offset, code, v, what);
}

/* Decoder bias: c_int(center + 9.313225746154785e-10). */
static int center_int(float value)
{
    return (int)(value + 9.313225746154785e-10f);
}

static int origin_payload(float value, float center, uint16_t *payload)
{
    long c = center_int(center);
    long v = (long)value;                   /* C truncation, as the decoder */
    long biased = v - c + 0x8000;
    long bias = (0x8000 - c) & 0xFFFF;
    if (biased < 0 || biased > 0xFFFF) return 0;
    *payload = (uint16_t)((biased ^ bias) & 0xFFFF);
    return 1;
}

/* Take the writer back to an earlier position. CODOL_WriteBits ORs bits into the byte it is filling, so the bits
 * written after that position in the same byte have to be cleared, or they corrupt whatever is written next (the
 * delta list rewinds after every unchanged entity: the stale number bits turned entity 107 into 127). */
static void rewind_to(codol_msg_t *w, const codol_msg_t *before)
{
    *w = *before;
    if ((w->bit & 7) && w->bit / 8 < w->size) w->data[w->bit / 8] &= (uint8_t)((1u << (w->bit & 7)) - 1u);
}

/* Entity field indices use mode 3, so each continuation chunk is 3 bits. */
static void gap(codol_msg_t *m, unsigned distance)
{
    unsigned run, top = 7;      /* (1 << 3) - 1 */
    if (!distance) { m->failed = 1; return; }
    if (distance == 1) { CODOL_WriteBits(m, 1, 1); return; }
    CODOL_WriteBits(m, 0, 1);
    run = distance - 1;
    while (run >= top) { CODOL_WriteBits(m, top, 3); run -= top; }
    CODOL_WriteBits(m, run, 3);
}

static uint32_t angle16(float degrees)
{
    long v = lround((double)degrees * (65536.0 / 360.0));
    return (uint32_t)(v & 0xFFFF);
}

static const short qa_et1[CODOL_QA_ET1_FIELDS][3] = {
#include "codol_qa_et1_fields.inc"
};
static const unsigned char qa_event_bits[CODOL_QA_EVENTS] = {
#include "codol_qa_event_bits.inc"
};

static const short qa_tables[CODOL_QA_ETYPE_TABLES][CODOL_QA_ET1_FIELDS][2] = {
#include "codol_qa_entity_tables.inc"
};

const short *CODOL_QAEntityTableField(unsigned qa_type, unsigned index)
{
    if (qa_type >= CODOL_QA_ETYPE_TABLES) qa_type = CODOL_QA_ETYPE_TABLES - 1;
    return index < CODOL_QA_ET1_FIELDS ? qa_tables[qa_type][index] : NULL;
}

const short *CODOL_QAEntityPlayerField(unsigned index)
{
    return index < CODOL_QA_ET1_FIELDS ? qa_et1[index] : NULL;
}

unsigned CODOL_QAEventParamBits(unsigned qa_event)
{
    return qa_event < CODOL_QA_EVENTS ? qa_event_bits[qa_event] : 0;
}

int CODOL_QAEventFromEngine(unsigned engine_event)
{
    switch (engine_event) {
#include "codol_qa_event_map.inc"
    default: return -1;
    }
}

/* Codecs the shared value writer does not produce for QA: the head-icon pair (-55), the pair10
 * form (-56) and -101. Such fields stay at the zero baseline. The aircraft/vehicle origin codes
 * are written through equivalent shared codecs (vehicle_code below).
 * -1/-4 are QA's default arm, signed 1/4-bit integers (MSG_ReadField_XorBits 0x5A2510). */
static int qa_code_supported(int code)
{
    return code >= 0 || !(code == -55 || code == -56 || code == -101);
}

/* QA 0x5A27F0: -61/-60/-59 (helicopter/vehicle origin) read a long xor'd with the base, the
 * shared -88; -64/-63/-62 (plane origin) read the code-0 float form. Their per-axis memory xor
 * keys only obfuscate the client's storage, not the wire. */
static int vehicle_code(int code)
{
    if (code >= -61 && code <= -59) return -88;
    if (code >= -64 && code <= -62) return 0;
    return code;
}

/* Full entity of any QA type: every nonzero field of g_entityFieldListsByEType[min(eType, 22)]
 * (MSG_ReadDeltaField 0x5A27F0 semantics; the shared CoDOL value codec matches them except
 * where noted). */
static int write_entity_full(codol_msg_t *w, const codol_qa_entity_t *e, const float center[3])
{
    const unsigned type = e->etype;
    const unsigned table = type < CODOL_QA_ETYPE_TABLES ? type : CODOL_QA_ETYPE_TABLES - 1;
    codol_delta_context_t ctx;
    uint32_t field[CODOL_QA_ET1_FIELDS];
    unsigned i, last = 0, previous = 0;
    int first = 1;
    memset(&ctx, 0, sizeof(ctx));
    ctx.server_time = e->server_time;
    for (i = 0; i < CODOL_QA_ET1_FIELDS; ++i)
        field[i] = qa_code_supported(qa_tables[table][i][1]) ? e->field[i] : 0;
    for (i = 1; i < CODOL_QA_ET1_FIELDS; ++i) if (field[i]) last = i;
    CODOL_WriteBits(w, last, 6);                    /* lastChanged (61 fields -> 6 bits) */
    for (i = 0; i <= last; ++i) {
        int code = vehicle_code(qa_tables[table][i][1]);
        unsigned offset = (unsigned)qa_tables[table][i][0];
        uint32_t v = field[i];
        if (i == 0) v = type;
        else if (!v) continue;
        gap(w, first ? i + 1 : i - previous);
        first = 0; previous = i;
        switch (code) {
        case -77: CODOL_WriteByte(w, (uint8_t)v); break;   /* eType */
        case -83: case -82: case -81: {                     /* trBase x/y/z: wide 16-bit form */
            float f; uint16_t payload;
            unsigned axis = code == -83 ? 0 : code == -82 ? 1 : 2;
            memcpy(&f, &v, 4);
            if (!isfinite(f) || !origin_payload(f, center[axis], &payload)) {
                field_failure(e, offset, code, v, "origin outside the 16-bit range around the map centre");
                return 0;
            }
            CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload, 16);
            break;
        }
        case -94: {                                         /* event slot: type byte + param */
            unsigned bits = CODOL_QAEventParamBits(v), slot = (offset - 176u) / 8u;
            uint32_t p;
            if (v >= CODOL_QA_EVENTS || offset < 176 || offset > 200 || (offset - 176u) % 8u) {
                field_failure(e, offset, code, v, "event number or slot");
                return 0;
            }
            p = e->event_param[slot];
            CODOL_WriteBits(w, 1, 1); CODOL_WriteByte(w, (uint8_t)v);
            if (bits) {
                if (bits < 32) p &= (UINT32_C(1) << bits) - 1;
                CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, p, bits);
            }
            break;
        }
        case -75:                                           /* eventSequence: xor byte form */
            CODOL_WriteBits(w, 0, 1); CODOL_WriteByte(w, (uint8_t)v);
            break;
        case -93:
            /* An event entity's parameter is as wide as its event's g_typeParamBits. */
            if (type >= CODOL_QA_ETYPE_TABLES - 1) {
                unsigned bits = CODOL_QAEventParamBits(type - (CODOL_QA_ETYPE_TABLES - 1));
                if (!bits) { field_failure(e, offset, code, v, "event entity parameter without a width"); return 0; }
                if (bits < 32) v &= (UINT32_C(1) << bits) - 1;
                CODOL_WriteBits(w, v, bits);
            } else if (!CODOL_WriteDeltaValue(w, -93, 0, v & 2047u, &ctx)) {
                field_failure(e, offset, code, v, "parameter codec"); return 0;
            }
            break;
        default:
            if (code > 0 && code < 32) v &= (UINT32_C(1) << code) - 1;
            if (code > 0 && !v) { CODOL_WriteBits(w, 0, 1); break; }
            if (!CODOL_WriteDeltaValue(w, code, 0, v, &ctx)) {
                field_failure(e, offset, code, v, "value codec"); return 0;
            }
            break;
        }
    }
    return !w->failed;
}

/* ET_PLAYER fields, ascending, gap-coded mode 3 from field 0, against the zero baseline of a
 * type change. The client reads entity fields from g_entityFieldListsByEType[min(eType, 22)]
 * (MSG_ReadDeltaEntity 0x5A3779; directory 0xC56CB8): ET_PLAYER (1) is table 0xC52B68.
 * (0xC52888 is entry 22, the event-entity table: writing a player in that layout misaligned the
 * stream as soon as bots joined - client errors "155" unknown event and "156" glass state.)
 * Table 1: 0 eType @4 (-77), 1 trBase.y @28 (-82), 2 trBase.x @24 (-83), 3 apos yaw @64 (-79),
 * 5 trBase.z @32 (-81), 7 apos pitch @60 (-79), 10 lerp.eFlags @8 (-98), 15 groundEntityNum
 * @136 (-96), 34 clientNum @156 (6). No hint-2 fields. Export: r1-mod data/server/qa_entity_et1_fields.json */
static void write_player(codol_msg_t *w, const codol_qa_entity_t *e, const uint16_t payload[3])
{
    unsigned previous;
    CODOL_WriteBits(w, 39, 6);                      /* lastChanged = 39 (float @84) */
    gap(w, 1);                                      /* field 0 */
    CODOL_WriteByte(w, CODOL_QA_ET_PLAYER);         /* eType (-77) */
    gap(w, 1);                                      /* 0 -> 1 origin y (-82) */
    CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload[1], 16);
    gap(w, 1);                                      /* 1 -> 2 origin x (-83) */
    CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload[0], 16);
    gap(w, 1);                                      /* 2 -> 3 yaw (-79): i16 */
    CODOL_WriteBits(w, 0, 1); CODOL_WriteBits(w, 0, 1); CODOL_WriteShort(w, angle16(e->yaw));
    gap(w, 2);                                      /* 3 -> 5 origin z (-81) */
    CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload[2], 16);
    gap(w, 2);                                      /* 5 -> 7 pitch (-79) */
    CODOL_WriteBits(w, 0, 1); CODOL_WriteBits(w, 0, 1); CODOL_WriteShort(w, angle16(e->pitch));
    previous = 7;
    gap(w, 10 - previous); previous = 10;           /* lerp.eFlags (-98): bit + 30 bits */
    CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, e->eflags & 0x3FFFFFFFu, 30);
    gap(w, 15 - previous); previous = 15;           /* groundEntityNum (-96) */
    if (e->ground_entity == 2046) CODOL_WriteBits(w, 1, 1);
    else if (e->ground_entity == 0) { CODOL_WriteBits(w, 0, 1); CODOL_WriteBits(w, 1, 1); }
    else {
        unsigned g = (unsigned)(e->ground_entity < 0 ? 2047 : e->ground_entity) & 2047u;
        CODOL_WriteBits(w, 0, 1); CODOL_WriteBits(w, 0, 1);
        CODOL_WriteBits(w, g & 7u, 3); CODOL_WriteByte(w, g >> 3);
    }
    gap(w, 34 - previous); previous = 34;           /* clientNum, width 6 */
    if (e->client_num) { CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, e->client_num & 63u, 6); }
    else CODOL_WriteBits(w, 0, 1);
    /* 39: float @84, 1.0 on every player entity in the 2.6.9.7 capture (left 0, players did not
     * render). Code 0 float: nonzero bit, "small integer" bit 0, then ((int)v + 4096) as 5 bits +
     * a byte, xor'd with the zero baseline: 1 + 4096 = 4097 -> low 5 bits 1, byte 128. */
    gap(w, 39 - previous);
    CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, 0, 1);
    CODOL_WriteBits(w, 4097u & 31u, 5); CODOL_WriteByte(w, (uint8_t)(4097u >> 5));
}

/* ---- delta entity list (a snapshot with deltaNum != 0) ----
 * QA CL_ParsePacketEntities walks the base snapshot's entities and this list together: an entity the list does not
 * mention is carried over, one with the remove bit is dropped, and a mentioned one is read by MSG_ReadDeltaEntity
 * (0x5A3670) against its old state: only the listed fields change, each decoded against the old value
 * (MSG_ReadDeltaField 0x5A27F0), the rest are copied. An entity that is new, or whose eType differs from the old
 * one's, is read from zero, which is what the full writer above produces.
 *
 * For a changed entity the header's third bit is set: it makes the fields with codes -83..-78 (position, angles,
 * trajectory words) decode from zero, so they are written exactly as the full writer writes them. The other codes
 * use the forms that do not depend on the old value, or the plain xor forms:
 *   n bits (1..32)   bit 0 = zero; else bit 1 and (new ^ old) in n bits (0x5A2510 over 0x5A2470)
 *   0 (float)        0,0 = +0; 0,1 = -0; else 1,1 and the long (new ^ old)
 *   -75              0 and the byte (new ^ old); -88 the long (new ^ old); -89 1 and that long; -99 0 = zero, else 1,1, long
 *   -98              1 and 30 bits; -100 0,0 and the 16-bit angle (0x5A17D0); -94 type byte and parameter (0x5A2240)
 *   -97/-74/-72/-70 times, -96, -93 and the plain absolute codes go through the shared codec as before
 * Any other code, a changed short-form entity, or an eType change returns 0 and the caller sends a full snapshot. */
/* Debug trace of what the delta writer puts on the wire (codol_qaDeltaEntities 2): one line per mentioned entity,
 * to compare with a trace of the client's decoder (r1-mod tools/dev/trace_delta.py). */
int codol_qa_delta_trace;
static FILE *qa_trace_file;
void CODOL_QADeltaTraceLine(const char *fmt, ...)
{
    va_list ap;
    if (!codol_qa_delta_trace) return;
    if (!qa_trace_file) qa_trace_file = fopen("qa_delta_trace.log", "w");
    if (!qa_trace_file) return;
    va_start(ap, fmt); vfprintf(qa_trace_file, fmt, ap); va_end(ap);
    fflush(qa_trace_file);
}

static int delta_supported_passthrough(int code)
{
    switch (code) {
    case -97: case -74: case -72: case -70: case -96: case -87: case -86: case -84:
    case -80: case -78: case -73: case -71: case -69: case -65: case -79:
        return 1;
    default:
        return 0;
    }
}

/* Why delta lists could not be written (the caller then sends the scene whole), counted per distinct reason so
 * sv_frametimes can show what is still missing. */
#define QA_DELTA_REASONS 8
static struct { char text[48]; unsigned long long count; } delta_reasons[QA_DELTA_REASONS];
static int delta_fail(const char *fmt, ...)
{
    char text[48];
    unsigned i;
    va_list ap;
    va_start(ap, fmt); vsnprintf(text, sizeof(text), fmt, ap); va_end(ap);
    for (i = 0; i < QA_DELTA_REASONS - 1; ++i) {
        if (!delta_reasons[i].count) { memcpy(delta_reasons[i].text, text, sizeof(text)); break; }
        if (!strcmp(delta_reasons[i].text, text)) break;
    }
    if (i == QA_DELTA_REASONS - 1) memcpy(delta_reasons[i].text, "other", 6);
    ++delta_reasons[i].count;
    return 0;
}
void CODOL_QADeltaFailures(char *out, size_t size, int reset)
{
    unsigned i;
    size_t used = 0;
    if (out && size) out[0] = 0;
    for (i = 0; out && i < QA_DELTA_REASONS && delta_reasons[i].count && used + 1 < size; ++i) {
        int n = snprintf(out + used, size - used, "%s%s x%llu", i ? ", " : "", delta_reasons[i].text, delta_reasons[i].count);
        if (n < 0) break;
        used += (size_t)n < size - used ? (size_t)n : size - used - 1;
    }
    if (reset) memset(delta_reasons, 0, sizeof(delta_reasons));
}

/* A short-form entity (write_player or the three-origin ET_GENERAL form) that moved: its position, angles, flags and
 * ground entity again, in the forms that do not depend on the client's old values (header flag set: origin from
 * zero). clientNum and the float at +84 are xor forms and never change for a slot, so they are left to be copied. */
static int write_short_changed(codol_msg_t *w, const codol_qa_entity_t *e, const float center[3])
{
    uint16_t payload[3];
    unsigned axis;
    for (axis = 0; axis < 3; ++axis)
        if (!isfinite(e->origin[axis]) || !origin_payload(e->origin[axis], center[axis], &payload[axis]))
            return delta_fail("short type %u origin out of range", e->etype);
    CODOL_WriteBits(w, 0, 1);                        /* not removed */
    CODOL_WriteBits(w, 1, 1);                        /* changed */
    CODOL_WriteBits(w, 1, 1);                        /* codes -83..-78 read from zero */
    if (e->etype == CODOL_QA_ET_PLAYER) {
        if (!isfinite(e->pitch) || !isfinite(e->yaw)) return delta_fail("player angles not finite");
        CODOL_WriteBits(w, 15, 6);                   /* lastChanged = groundEntityNum */
        gap(w, 2);                                   /* field 1 origin y (eType copied) */
        CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload[1], 16);
        gap(w, 1);                                   /* 2 origin x */
        CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload[0], 16);
        gap(w, 1);                                   /* 3 yaw */
        CODOL_WriteBits(w, 0, 2); CODOL_WriteShort(w, angle16(e->yaw));
        gap(w, 2);                                   /* 5 origin z */
        CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload[2], 16);
        gap(w, 2);                                   /* 7 pitch */
        CODOL_WriteBits(w, 0, 2); CODOL_WriteShort(w, angle16(e->pitch));
        gap(w, 3);                                   /* 10 lerp.eFlags */
        CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, e->eflags & 0x3FFFFFFFu, 30);
        gap(w, 5);                                   /* 15 groundEntityNum */
        if (e->ground_entity == 2046) CODOL_WriteBits(w, 1, 1);
        else if (e->ground_entity == 0) { CODOL_WriteBits(w, 0, 1); CODOL_WriteBits(w, 1, 1); }
        else {
            unsigned g = (unsigned)(e->ground_entity < 0 ? 2047 : e->ground_entity) & 2047u;
            CODOL_WriteBits(w, 0, 2);
            CODOL_WriteBits(w, g & 7u, 3); CODOL_WriteByte(w, g >> 3);
        }
    } else {
        CODOL_WriteBits(w, 4, 6);                    /* lastChanged = origin z */
        gap(w, 3);                                   /* field 2 origin x (eType copied) */
        CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload[0], 16);
        gap(w, 1);
        CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload[1], 16);
        gap(w, 1);
        CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload[2], 16);
    }
    return !w->failed;
}

static int write_entity_changed(codol_msg_t *w, const codol_qa_entity_t *e, const codol_qa_entity_t *o,
                                const float center[3], int *changed_out)
{
    const unsigned type = e->etype;
    const unsigned table = type < CODOL_QA_ETYPE_TABLES ? type : CODOL_QA_ETYPE_TABLES - 1;
    codol_delta_context_t ctx;
    uint32_t nf[CODOL_QA_ET1_FIELDS], of[CODOL_QA_ET1_FIELDS];
    unsigned char changed[CODOL_QA_ET1_FIELDS];
    unsigned i, last = 0, previous = 0;
    int first = 1, any = 0;
    *changed_out = 0;
    memset(&ctx, 0, sizeof(ctx));
    ctx.server_time = e->server_time;
    for (i = 0; i < CODOL_QA_ET1_FIELDS; ++i) {
        int code = qa_tables[table][i][1];
        int supported = qa_code_supported(code);
        nf[i] = supported ? e->field[i] : 0;
        of[i] = supported ? o->field[i] : 0;
        changed[i] = i > 0 && nf[i] != of[i];
        if (i > 0 && code == -94 && nf[i]) {
            unsigned offset = (unsigned)qa_tables[table][i][0];
            if (offset >= 176 && offset <= 200 && !((offset - 176u) % 8u) &&
                e->event_param[(offset - 176u) / 8u] != o->event_param[(offset - 176u) / 8u])
                changed[i] = 1;
        }
        if (changed[i]) { last = i; any = 1; }
    }
    if (!any) return 1;                              /* identical on the wire: not mentioned */
    /* The plane table (14) has fields the client reads whether or not they are listed (hint 2): not written here. */
    if (table == 14) return delta_fail("plane entity changed");
    *changed_out = 1;
    CODOL_WriteBits(w, 0, 1);                        /* not removed */
    CODOL_WriteBits(w, 1, 1);                        /* changed */
    CODOL_WriteBits(w, 1, 1);                        /* codes -83..-78 read from zero */
    CODOL_WriteBits(w, last, 6);
    for (i = 1; i <= last; ++i) {
        int code = vehicle_code(qa_tables[table][i][1]);
        unsigned offset = (unsigned)qa_tables[table][i][0];
        uint32_t v = nf[i], old = of[i];
        if (!changed[i]) continue;
        gap(w, first ? i + 1 : i - previous);
        first = 0; previous = i;
        CODOL_QADeltaTraceLine("   %u f%u c%d @%u %08x -> %08x\n", e->number, i, code, offset, old, v);
        if ((code >= 1 && code <= 32) || (code <= -1 && code >= -32)) {
            /* Signed widths (-1, -4, -8 ...) are the same bits on the wire; the client sign-extends the result. */
            const unsigned n = (unsigned)(code > 0 ? code : -code);
            uint32_t mask = n == 32 ? 0xFFFFFFFFu : (UINT32_C(1) << n) - 1, x;
            unsigned low = n & 7u, shift;
            if (code < 0 && n < 32) {
                int32_t s = (int32_t)v;
                if (s < -(INT32_C(1) << (n - 1)) || s >= (INT32_C(1) << (n - 1)))
                    return delta_fail("type %u code %d value out of range", type, code);
            }
            v &= mask;
            if (!v) { CODOL_WriteBits(w, 0, 1); continue; }
            x = v ^ (old & mask);
            CODOL_WriteBits(w, 1, 1);
            if (low) CODOL_WriteBits(w, x & ((1u << low) - 1u), low);
            for (shift = low; shift < n; shift += 8) CODOL_WriteByte(w, (uint8_t)((x >> shift) & 0xFFu));
            continue;
        }
        switch (code) {
        case 0:
            if (v == 0) { CODOL_WriteBits(w, 0, 1); CODOL_WriteBits(w, 0, 1); }
            else if (v == 0x80000000u) { CODOL_WriteBits(w, 0, 1); CODOL_WriteBits(w, 1, 1); }
            else { CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, 1, 1); CODOL_WriteLong(w, v ^ old); }
            break;
        case -83: case -82: case -81: {
            float f; uint16_t payload;
            unsigned axis = code == -83 ? 0 : code == -82 ? 1 : 2;
            memcpy(&f, &v, 4);
            if (!isfinite(f) || !origin_payload(f, center[axis], &payload)) return delta_fail("type %u origin out of range", type);
            CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload, 16);
            break;
        }
        case -94: {
            unsigned bits = CODOL_QAEventParamBits(v), slot = (offset - 176u) / 8u;
            uint32_t p;
            if (v >= CODOL_QA_EVENTS || offset < 176 || offset > 200 || (offset - 176u) % 8u) return delta_fail("type %u event slot", type);
            p = e->event_param[slot];
            CODOL_WriteBits(w, 1, 1); CODOL_WriteByte(w, (uint8_t)v);
            if (bits) {
                if (bits < 32) p &= (UINT32_C(1) << bits) - 1;
                CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, p, bits);
            }
            break;
        }
        case -75:
            CODOL_WriteBits(w, 0, 1); CODOL_WriteByte(w, (uint8_t)((v ^ old) & 0xFFu));
            break;
        case -76:                                           /* 0, then a signed byte xor'd with the old one */
            if ((int32_t)v < -128 || (int32_t)v > 127) return delta_fail("type %u code -76 value out of range", type);
            CODOL_WriteBits(w, 0, 1); CODOL_WriteByte(w, (uint8_t)((v ^ old) & 0xFFu));
            break;
        case -93:
            if (type >= CODOL_QA_ETYPE_TABLES - 1) {
                unsigned bits = CODOL_QAEventParamBits(type - (CODOL_QA_ETYPE_TABLES - 1));
                if (!bits) return delta_fail("event type %u parameter width", type);
                if (bits < 32) v &= (UINT32_C(1) << bits) - 1;
                CODOL_WriteBits(w, v, bits);
            } else if (!CODOL_WriteDeltaValue(w, -93, 0, v & 2047u, &ctx)) return delta_fail("type %u code -93", type);
            break;
        case -98:
            CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, v & 0x3FFFFFFFu, 30);
            break;
        case -100: {
            float f;
            memcpy(&f, &v, 4);
            if (!isfinite(f)) return delta_fail("type %u angle not finite", type);
            CODOL_WriteBits(w, 0, 1); CODOL_WriteBits(w, 0, 1); CODOL_WriteShort(w, angle16(f));
            break;
        }
        case -88:
            CODOL_WriteLong(w, v ^ old);
            break;
        case -89:
            CODOL_WriteBits(w, 1, 1); CODOL_WriteLong(w, v ^ old);
            break;
        case -99:
            if (!v) CODOL_WriteBits(w, 0, 1);
            else { CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, 1, 1); CODOL_WriteLong(w, v ^ old); }
            break;
        default:
            if (!delta_supported_passthrough(code) || !CODOL_WriteDeltaValue(w, code, 0, v, &ctx))
                return delta_fail("type %u code %d", type, code);
            break;
        }
    }
    return !w->failed;
}

static int entity_short_equal(const codol_qa_entity_t *a, const codol_qa_entity_t *b)
{
    return a->origin[0] == b->origin[0] && a->origin[1] == b->origin[1] && a->origin[2] == b->origin[2] &&
           a->pitch == b->pitch && a->yaw == b->yaw && a->client_num == b->client_num &&
           a->ground_entity == b->ground_entity && a->eflags == b->eflags;
}

static void entity_index(codol_msg_t *w, int number, int *previous)
{
    if (number == *previous + 1) {
        CODOL_WriteBits(w, 1, 1);
    } else {
        CODOL_WriteBits(w, 0, 1);
        CODOL_WriteBits(w, 1, 1);
        CODOL_WriteBits(w, (uint32_t)number, 11);
    }
    *previous = number;
}

int CODOL_WriteQAEntitiesDelta(codol_msg_t *msg, const float center[3],
                               const codol_qa_entity_t *entities, size_t n,
                               const codol_qa_entity_t *old, size_t old_n, unsigned counts[4])
{
    codol_msg_t w;
    int previous = -1;
    size_t i = 0, j = 0;
    unsigned kept = 0, changed = 0, added = 0, removed = 0, axis;
    if (!msg || msg->failed || !msg->data || !center) return 0;
    if (n > CODOL_QA_MAX_ENTITIES || old_n > CODOL_QA_MAX_ENTITIES || (n && !entities) || (old_n && !old)) return 0;
    w = *msg;
    while (i < n || j < old_n) {
        const codol_qa_entity_t *e = i < n ? &entities[i] : NULL;
        const codol_qa_entity_t *o = j < old_n ? &old[j] : NULL;
        if (e && (e->number >= CODOL_QA_ENTITY_NONE || (i && e->number <= entities[i - 1].number))) return 0;
        if (o && (!e || o->number < e->number)) {    /* gone */
            entity_index(&w, (int)o->number, &previous);
            CODOL_WriteBits(&w, 1, 1);
            CODOL_QADeltaTraceLine(" R %u t%u\n", o->number, o->etype);
            ++removed; ++j;
            continue;
        }
        if (o && o->number == e->number) {           /* still there */
            int did = 0;
            if (o->etype != e->etype || o->full != e->full)
                return delta_fail("type %u became %u", o->etype + (o->full ? 0u : 1000u), e->etype + (e->full ? 0u : 1000u));
            if (!e->full) {
                if (entity_short_equal(e, o)) { ++kept; ++i; ++j; continue; }
                if (e->client_num != o->client_num) return delta_fail("short entity client number");
                entity_index(&w, (int)e->number, &previous);
                if (!write_short_changed(&w, e, center) || w.failed) return 0;
                CODOL_QADeltaTraceLine(" C %u t%u short\n", e->number, e->etype);
                ++changed; ++i; ++j;
                continue;
            }
            {
                codol_msg_t before = w;
                int previous_before = previous;
                entity_index(&w, (int)e->number, &previous);
                if (!write_entity_changed(&w, e, o, center, &did) || w.failed) return 0;
                if (!did) { rewind_to(&w, &before); previous = previous_before; ++kept; }
                else { ++changed; CODOL_QADeltaTraceLine(" C %u t%u\n", e->number, e->etype); }
            }
            ++i; ++j;
            continue;
        }
        /* new: the full writer's forms, read from zero by the client */
        if (e->etype != CODOL_QA_ET_GENERAL && e->etype != CODOL_QA_ET_PLAYER &&
            !(e->full && e->etype < CODOL_QA_ETYPE_TABLES - 1 + CODOL_QA_EVENTS)) return delta_fail("new entity type %u", e->etype);
        {
            uint16_t payload[3];
            for (axis = 0; axis < 3; ++axis)
                if (!isfinite(e->origin[axis]) || !origin_payload(e->origin[axis], center[axis], &payload[axis]))
                    return delta_fail("new type %u origin out of range", e->etype);
            entity_index(&w, (int)e->number, &previous);
            CODOL_WriteBits(&w, 0, 1);               /* not removed */
            CODOL_WriteBits(&w, 1, 1);               /* changed */
            CODOL_WriteBits(&w, 0, 1);
            if (e->full) {
                if (!write_entity_full(&w, e, center) || w.failed) return delta_fail("new type %u value", e->etype);
            } else if (e->etype == CODOL_QA_ET_PLAYER) {
                if (e->client_num > 63 || !isfinite(e->pitch) || !isfinite(e->yaw)) return delta_fail("new player values");
                write_player(&w, e, payload);
            } else {
                CODOL_WriteBits(&w, 4, 6);
                gap(&w, 1);
                CODOL_WriteByte(&w, 0);
                gap(&w, 2);
                CODOL_WriteBits(&w, 1, 1); CODOL_WriteBits(&w, payload[0], 16);
                gap(&w, 1);
                CODOL_WriteBits(&w, 1, 1); CODOL_WriteBits(&w, payload[1], 16);
                gap(&w, 1);
                CODOL_WriteBits(&w, 1, 1); CODOL_WriteBits(&w, payload[2], 16);
            }
        }
        CODOL_QADeltaTraceLine(" A %u t%u %s\n", e->number, e->etype, e->full ? "full" : "short");
        ++added; ++i;
    }
    CODOL_WriteBits(&w, 0, 1);
    CODOL_WriteBits(&w, 1, 1);
    CODOL_WriteBits(&w, CODOL_QA_ENTITY_NONE, 11);
    if (w.failed) return 0;
    *msg = w;
    if (counts) { counts[0] = kept; counts[1] = changed; counts[2] = added; counts[3] = removed; }
    return 1;
}

int CODOL_WriteQAEntities(codol_msg_t *msg, const float center[3],
                          const codol_qa_entity_t *entities, size_t n)
{
    codol_msg_t w;
    int previous = -1;
    size_t i;
    unsigned axis;

    if (!msg || msg->failed || !msg->data) return 0;
    if (n > CODOL_QA_MAX_ENTITIES || (n && (!entities || !center))) return 0;
    w = *msg;

    entities_skipped = 0;
    entity_failure[0] = 0;
    for (i = 0; i < n; ++i) {
        const codol_qa_entity_t *e = &entities[i];
        uint16_t payload[3];
        int number = (int)e->number;
        /* A value one entity cannot carry leaves that entity out of this frame (rolled back to
         * here), not the whole snapshot: a dropped snapshot froze every player on the client. */
        const codol_msg_t before = w;
        const int previous_before = previous;
        int skip = 0;
        if (number <= previous || number < 0 || number >= CODOL_QA_ENTITY_NONE)
            return 0;
        if (e->etype != CODOL_QA_ET_GENERAL && e->etype != CODOL_QA_ET_PLAYER &&
            !(e->full && e->etype < CODOL_QA_ETYPE_TABLES - 1 + CODOL_QA_EVENTS)) return 0;
        if (e->etype == CODOL_QA_ET_PLAYER &&
            (e->client_num > 63 || !isfinite(e->pitch) || !isfinite(e->yaw))) return 0;
        for (axis = 0; axis < 3 && !skip; ++axis) {
            if (!isfinite(e->origin[axis]) ||
                !origin_payload(e->origin[axis], center[axis], &payload[axis])) {
                snprintf(entity_failure, sizeof(entity_failure),
                         "entity %u type %u origin %.0f %.0f %.0f outside the 16-bit range around the map centre",
                         e->number, e->etype, e->origin[0], e->origin[1], e->origin[2]);
                skip = 1;
            }
        }
        if (skip) { ++entities_skipped; continue; }
        if (number == previous + 1) {
            CODOL_WriteBits(&w, 1, 1);              /* previous + 1 */
        } else {
            CODOL_WriteBits(&w, 0, 1);
            CODOL_WriteBits(&w, 1, 1);              /* absolute number */
            CODOL_WriteBits(&w, (uint32_t)number, 11);
        }
        previous = number;
        CODOL_WriteBits(&w, 0, 1);                  /* not removed */
        CODOL_WriteBits(&w, 1, 1);                  /* changed */
        CODOL_WriteBits(&w, 0, 1);                  /* no cleared-origin flag */
        if (e->full) {
            if (!write_entity_full(&w, e, center) || w.failed) {
                rewind_to(&w, &before); previous = previous_before; ++entities_skipped;
            }
            continue;
        }
        if (e->etype == CODOL_QA_ET_PLAYER) { write_player(&w, e, payload); continue; }
        CODOL_WriteBits(&w, 4, 6);                  /* lastChanged = origin z */
        gap(&w, 1);                                 /* first field is 0 */
        CODOL_WriteByte(&w, 0);                     /* eType = ET_GENERAL */
        gap(&w, 2);                                 /* 0 -> index 2 */
        CODOL_WriteBits(&w, 1, 1);                  /* absolute origin form */
        CODOL_WriteBits(&w, payload[0], 16);
        gap(&w, 1);                                 /* 2 -> 3 */
        CODOL_WriteBits(&w, 1, 1);
        CODOL_WriteBits(&w, payload[1], 16);
        gap(&w, 1);                                 /* 3 -> 4 */
        CODOL_WriteBits(&w, 1, 1);
        CODOL_WriteBits(&w, payload[2], 16);
    }
    /* End of the entity list: absolute ENTITYNUM_NONE. */
    CODOL_WriteBits(&w, 0, 1);
    CODOL_WriteBits(&w, 1, 1);
    CODOL_WriteBits(&w, CODOL_QA_ENTITY_NONE, 11);
    if (w.failed) {
        msg->failed = 1;
        return 0;
    }
    *msg = w;
    return 1;
}
