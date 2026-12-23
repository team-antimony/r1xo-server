/* CoD Online 3.19.26.22 entity list writer (codoMP_319). See codol_319_entities.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_entities.h"
#include "codol_events.h"
#include "codol_delta.h"
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

static const short tables[CODOL_319_ETYPE_TABLES][CODOL_319_ENTITY_FIELDS][4] = {
#include "codol_319_entity_tables.inc"
};
static const unsigned char event_bits[CODOL_319_EVENTS] = {
#include "codol_319_event_bits.inc"
};
static const char *const event_names[CODOL_319_EVENTS] = {
#include "codol_319_event_names.inc"
};

static char failure[192];
static unsigned skipped;
const char *CODOL_319EntitiesFailure(void) { return failure; }
unsigned CODOL_319EntitiesSkipped(void) { return skipped; }

static unsigned table_of(unsigned etype)
{
    return etype < CODOL_319_ET_EVENTS ? etype : CODOL_319_ET_EVENTS;
}

const short *CODOL_319EntityField(unsigned etype, unsigned index)
{
    return index < CODOL_319_ENTITY_FIELDS ? tables[table_of(etype)][index] : NULL;
}

int CODOL_319EntityFieldAt(unsigned etype, unsigned offset)
{
    unsigned t = table_of(etype), i;
    for (i = 0; i < CODOL_319_ENTITY_FIELDS; ++i)
        if ((unsigned)tables[t][i][0] == offset) return (int)i;
    return -1;
}

unsigned CODOL_319EventParamBits(unsigned event)
{
    return event < CODOL_319_EVENTS ? event_bits[event] : 0;
}

const char *CODOL_319EventName(unsigned event)
{
    return event < CODOL_319_EVENTS ? event_names[event] : "?";
}

int CODOL_319EventFromEngine(unsigned engine_event)
{
    switch (engine_event) {
#include "codol_319_event_map.inc"
    default: return -1;
    }
}

static int fail(const codol_319_entity_t *e, unsigned offset, int code, uint32_t v, const char *what)
{
    snprintf(failure, sizeof(failure), "entity %u type %u field +%u code %d value 0x%08x: %s",
             e->number, e->etype, offset, code, v, what);
    return 0;
}

/* x87 fistp under the default round-to-nearest-even mode, which is what 3.19's reader uses. */
static long fistp_round(double x)
{
    double base = floor(x), part = x - base;
    return (long)(part > 0.5 || (part == 0.5 && fmod(base, 2.0) != 0) ? base + 1 : base);
}

/* Origins: the 16-bit form around the map centre. 3.19's reader (sub_66FC40 x/y, sub_66FCF0 z) converts the centre
 * and the old value with fistp(x + 2^-30), i.e. rounds to nearest; Hex-Rays prints that as an (int) cast. Truncating
 * the centre here put a map whose centre has a fraction >= .5 (mp_nuked "12.6501 460.6 -14") one unit off, which XORed
 * the low bits of every origin: entities zigzagged up to ~12 units (measured 2026-11-28). The value is rounded the
 * same way so the error is at most half a unit. */
static int origin_payload(float value, float center, uint16_t *payload)
{
    long c = fistp_round((double)center + 9.313225746154785e-10);
    long v;
    if (!isfinite(value)) return 0;
    v = fistp_round((double)value + 9.313225746154785e-10);
    long biased = v - c + 0x8000;
    long bias = (0x8000 - c) & 0xFFFF;
    if (!isfinite(value) || biased < 0 || biased > 0xFFFF) return 0;
    *payload = (uint16_t)((biased ^ bias) & 0xFFFF);
    return 1;
}

static uint32_t angle16(float degrees)
{
    long v = lround((double)degrees * (65536.0 / 360.0));
    return (uint32_t)(v & 0xFFFF);
}

/* mode-3 field gap */
static void gap(codol_msg_t *m, unsigned distance)
{
    unsigned run;
    if (!distance) { m->failed = 1; return; }
    if (distance == 1) { CODOL_WriteBits(m, 1, 1); return; }
    CODOL_WriteBits(m, 0, 1);
    run = distance - 1;
    while (run >= 7) { CODOL_WriteBits(m, 7, 3); run -= 7; }
    CODOL_WriteBits(m, run, 3);
}

static void rewind_to(codol_msg_t *w, const codol_msg_t *before)
{
    *w = *before;
    if ((w->bit & 7) && w->bit / 8 < w->size) w->data[w->bit / 8] &= (uint8_t)((1u << (w->bit & 7)) - 1u);
}

/* Codes the writer leaves at zero: the head-icon pair (-55), -101. Codec -56 is the packed 10-bit pair
 * used by ET_ACTOR_CORPSE attachments (+108 / +112, 3.19 sub_670010). The helicopter / vehicle origins
 * (-61..-59) are the shared long form, the plane's (-64..-62) the float form (QA's 0x5A27F0; 3.19's sub_6701D0
 * has the same cases). */
static int code_supported(int code)
{
    return code >= 0 || !(code == -55 || code == -101);
}

static int wire_code(int code)
{
    if (code >= -61 && code <= -59) return -88;
    if (code >= -64 && code <= -62) return 0;
    return code;
}

static int passthrough(int code)
{
    switch (code) {
    case -97: case -74: case -72: case -70: case -96: case -87: case -86: case -84:
    case -80: case -78: case -73: case -71: case -69: case -65: case -79:
        return 1;
    default:
        return 0;
    }
}

/* One field, against `old` (0 for an entity read from zero). The forms are those of QA's reader, which 3.19's
 * sub_6701D0 keeps: n-bit integers (bit, then the xor in low bits and whole bytes), floats (0,0 / 0,1 / 1,1 + long),
 * origins (1 + 16-bit centre form; the header bit makes them read from zero in a delta), events (-94: 1, byte,
 * 1 + the event's parameter width), eventSequence (-75: 0 + xor byte), eFlags (-98: 1 + 30 bits). */
static int write_field(codol_msg_t *w, const codol_319_entity_t *e, unsigned row, uint32_t v, uint32_t old,
                       const float center[3], codol_delta_context_t *ctx)
{
    const short *f = tables[table_of(e->etype)][row];
    const int code = wire_code(f[1]);
    const unsigned offset = (unsigned)f[0];
    if ((code >= 1 && code <= 32) || (code <= -1 && code >= -32)) {
        const unsigned n = (unsigned)(code > 0 ? code : -code);
        uint32_t mask = n == 32 ? 0xFFFFFFFFu : (UINT32_C(1) << n) - 1, x;
        unsigned low = n & 7u, shift;
        if (code < 0 && n < 32) {
            int32_t s = (int32_t)v;
            if (s < -(INT32_C(1) << (n - 1)) || s >= (INT32_C(1) << (n - 1)))
                return fail(e, offset, code, v, "signed value out of range");
        }
        v &= mask;
        if (!v) { CODOL_WriteBits(w, 0, 1); return 1; }
        x = v ^ (old & mask);
        CODOL_WriteBits(w, 1, 1);
        if (low) CODOL_WriteBits(w, x & ((1u << low) - 1u), low);
        for (shift = low; shift < n; shift += 8) CODOL_WriteByte(w, (uint8_t)((x >> shift) & 0xFFu));
        return 1;
    }
    switch (code) {
    case 0:
        if (v == 0) { CODOL_WriteBits(w, 0, 1); CODOL_WriteBits(w, 0, 1); }
        else if (v == 0x80000000u) { CODOL_WriteBits(w, 0, 1); CODOL_WriteBits(w, 1, 1); }
        else { CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, 1, 1); CODOL_WriteLong(w, v ^ old); }
        return 1;
    case -83: case -82: case -81: {
        float fv; uint16_t payload;
        unsigned axis = code == -83 ? 0 : code == -82 ? 1 : 2;
        memcpy(&fv, &v, 4);
        if (!center || !origin_payload(fv, center[axis], &payload))
            return fail(e, offset, code, v, "origin outside the 16-bit range around the map centre");
        CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, payload, 16);
        return 1;
    }
    case -77:
        CODOL_WriteByte(w, (uint8_t)v);
        return 1;
    case -94: {
        unsigned slot, bits;
        uint32_t p;
        if (offset < CODOL_319_ES_EVENT0 || (offset - CODOL_319_ES_EVENT0) % 8u || offset > CODOL_319_ES_EVENT0 + 24 ||
            v >= CODOL_319_EVENTS)
            return fail(e, offset, code, v, "event number or slot");
        slot = (offset - CODOL_319_ES_EVENT0) / 8u;
        bits = event_bits[v];
        p = e->event_param[slot];
        CODOL_WriteBits(w, 1, 1); CODOL_WriteByte(w, (uint8_t)v);
        if (bits) {
            if (bits < 32) p &= (UINT32_C(1) << bits) - 1;
            CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, p, bits);
        }
        return 1;
    }
    case -75:
    case -76:
        if (code == -76 && ((int32_t)v < -128 || (int32_t)v > 127)) return fail(e, offset, code, v, "signed byte");
        CODOL_WriteBits(w, 0, 1); CODOL_WriteByte(w, (uint8_t)((v ^ old) & 0xFFu));
        return 1;
    case -93:
        if (e->etype >= CODOL_319_ET_EVENTS) {
            unsigned bits = CODOL_319EventParamBits(e->etype - CODOL_319_ET_EVENTS);
            if (!bits) return fail(e, offset, code, v, "event entity parameter without a width");
            if (bits < 32) v &= (UINT32_C(1) << bits) - 1;
            CODOL_WriteBits(w, v, bits);
            return 1;
        }
        return CODOL_WriteDeltaValue(w, -93, 0, v & 2047u, ctx) ? 1 : fail(e, offset, code, v, "parameter codec");
    case -98:
        CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, v & 0x3FFFFFFFu, 30);
        return 1;
    case -100: {
        float fv;
        memcpy(&fv, &v, 4);
        if (!isfinite(fv)) return fail(e, offset, code, v, "angle not finite");
        CODOL_WriteBits(w, 0, 1); CODOL_WriteBits(w, 0, 1); CODOL_WriteShort(w, angle16(fv));
        return 1;
    }
    case -88:
        CODOL_WriteLong(w, v ^ old);
        return 1;
    case -89:
        CODOL_WriteBits(w, 1, 1); CODOL_WriteLong(w, v ^ old);
        return 1;
    case -56: {
        /* Retail 3.19 sub_670010: two independent 10-bit XOR-delta uint16 halves. */
        uint32_t xlo = (v & 0xFFFFu) ^ (old & 0xFFFFu);
        uint32_t xhi = (v >> 16) ^ (old >> 16);
        if (xlo > 0x3FFu || xhi > 0x3FFu)
            return fail(e, offset, code, v, "packed 10-bit pair out of range");
        if (xlo) { CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, xlo, 10); }
        else CODOL_WriteBits(w, 0, 1);
        if (xhi) { CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, xhi, 10); }
        else CODOL_WriteBits(w, 0, 1);
        return 1;
    }
    case -99:
        if (!v) CODOL_WriteBits(w, 0, 1);
        else { CODOL_WriteBits(w, 1, 1); CODOL_WriteBits(w, 1, 1); CODOL_WriteLong(w, v ^ old); }
        return 1;
    default:
        if (!passthrough(code) && !(old == 0 && code < 0))
            return fail(e, offset, code, v, "code not written");
        return CODOL_WriteDeltaValue(w, code, 0, v, ctx) ? 1 : fail(e, offset, code, v, "value codec");
    }
}

/* the value the wire carries for row i (unsupported codes stay at zero; field 0 is the eType) */
static uint32_t wire_value(const codol_319_entity_t *e, unsigned i)
{
    const short *f = tables[table_of(e->etype)][i];
    if (i == 0) return e->etype;
    return code_supported(f[1]) ? e->field[i] : 0;
}

static int event_param_changed(const codol_319_entity_t *e, const codol_319_entity_t *o, unsigned i)
{
    const short *f = tables[table_of(e->etype)][i];
    unsigned offset = (unsigned)f[0];
    if (f[1] != -94 || offset < CODOL_319_ES_EVENT0 || (offset - CODOL_319_ES_EVENT0) % 8u) return 0;
    return e->event_param[(offset - CODOL_319_ES_EVENT0) / 8u] != o->event_param[(offset - CODOL_319_ES_EVENT0) / 8u];
}

/* An entity from zero: lastChanged, then every nonzero row up to it.
 * Rows with hint == 2 (ET_PLANE, eType 14) are skipped in the gap pass when
 * strictly before `last`, and written unconditionally in ascending order after
 * the gap pass, matching C1/3.19 MSG_ReadDeltaEntity (codol_entities.c:83-92). */
static int write_full(codol_msg_t *w, const codol_319_entity_t *e, const float center[3])
{
    const unsigned t = table_of(e->etype);
    codol_delta_context_t ctx;
    unsigned i, last = 0, previous = 0;
    int first = 1;
    memset(&ctx, 0, sizeof(ctx));
    ctx.server_time = e->server_time;
    for (i = 1; i < CODOL_319_ENTITY_FIELDS; ++i) if (wire_value(e, i)) last = i;
    CODOL_WriteBits(w, last, 6);
    for (i = 0; i <= last; ++i) {
        uint32_t v = wire_value(e, i);
        if (i && !v) continue;
        if (tables[t][i][2] == 2 && i < last) continue;
        gap(w, first ? i + 1 : i - previous);
        first = 0; previous = i;
        if (!write_field(w, e, i, v, 0, center, &ctx)) return 0;
    }
    for (i = 0; i < last; ++i) {
        if (tables[t][i][2] == 2)
            if (!write_field(w, e, i, wire_value(e, i), 0, center, &ctx)) return 0;
    }
    return !w->failed;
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

static int sendable(const codol_319_entity_t *e)
{
    return e->etype < CODOL_319_ET_EVENTS + CODOL_319_EVENTS && e->etype != 22;
}

int CODOL_Write319Entities(codol_msg_t *msg, const float center[3], const codol_319_entity_t *entities, size_t n)
{
    codol_msg_t w;
    int previous = -1;
    size_t i;
    if (!msg || msg->failed || !msg->data || n > CODOL_319_MAX_ENTITIES || (n && (!entities || !center))) return 0;
    w = *msg;
    skipped = 0;
    failure[0] = 0;
    for (i = 0; i < n; ++i) {
        const codol_319_entity_t *e = &entities[i];
        const codol_msg_t before = w;
        const int previous_before = previous;
        if ((int)e->number <= previous || e->number >= CODOL_319_ENTITY_NONE) return 0;
        if (!sendable(e)) { ++skipped; continue; }
        entity_index(&w, (int)e->number, &previous);
        CODOL_WriteBits(&w, 0, 1);      /* not removed */
        CODOL_WriteBits(&w, 1, 1);      /* changed */
        CODOL_WriteBits(&w, 0, 1);      /* no "from zero" flag: a new entity is read from zero anyway */
        if (!write_full(&w, e, center) || w.failed) {
            rewind_to(&w, &before);
            previous = previous_before;
            ++skipped;
        }
    }
    CODOL_WriteBits(&w, 0, 1);
    CODOL_WriteBits(&w, 1, 1);
    CODOL_WriteBits(&w, CODOL_319_ENTITY_NONE, 11);
    if (w.failed) return 0;
    *msg = w;
    return 1;
}

/* A changed entity: only the rows that differ, with the header's "codes -83..-78 from zero" bit set. Returns 1
 * with *did = 0 when nothing differs (then the caller rewinds: the entity is carried over). */
static int write_changed(codol_msg_t *w, const codol_319_entity_t *e, const codol_319_entity_t *o,
                         const float center[3], int *did)
{
    const unsigned t = table_of(e->etype);
    codol_delta_context_t ctx;
    unsigned char changed[CODOL_319_ENTITY_FIELDS];
    unsigned i, last = 0, previous = 0;
    int first = 1, any = 0;
    *did = 0;
    memset(&ctx, 0, sizeof(ctx));
    ctx.server_time = e->server_time;
    for (i = 1; i < CODOL_319_ENTITY_FIELDS; ++i) {
        changed[i] = wire_value(e, i) != wire_value(o, i) || (wire_value(e, i) && event_param_changed(e, o, i));
        if (changed[i]) { last = i; any = 1; }
    }
    if (!any) return 1;
    *did = 1;
    CODOL_WriteBits(w, 0, 1);           /* not removed */
    CODOL_WriteBits(w, 1, 1);           /* changed */
    CODOL_WriteBits(w, 1, 1);           /* codes -83..-78 read from zero */
    CODOL_WriteBits(w, last, 6);
    for (i = 1; i <= last; ++i) {
        if (!changed[i]) continue;
        if (tables[t][i][2] == 2 && i < last) continue;
        gap(w, first ? i + 1 : i - previous);
        first = 0; previous = i;
        if (!write_field(w, e, i, wire_value(e, i), wire_value(o, i), center, &ctx)) return 0;
    }
    for (i = 0; i < last; ++i) {
        if (tables[t][i][2] == 2)
            if (!write_field(w, e, i, wire_value(e, i), wire_value(o, i), center, &ctx)) return 0;
    }
    return !w->failed;
}

int CODOL_Write319EntitiesDelta(codol_msg_t *msg, const float center[3], const codol_319_entity_t *entities,
                                size_t n, const codol_319_entity_t *old, size_t old_n, unsigned counts[4])
{
    codol_msg_t w;
    int previous = -1;
    size_t i = 0, j = 0;
    unsigned kept = 0, changed = 0, added = 0, removed = 0;
    if (!msg || msg->failed || !msg->data || !center) return 0;
    if (n > CODOL_319_MAX_ENTITIES || old_n > CODOL_319_MAX_ENTITIES || (n && !entities) || (old_n && !old)) return 0;
    skipped = 0;
    w = *msg;
    while (i < n || j < old_n) {
        const codol_319_entity_t *e = i < n ? &entities[i] : NULL;
        const codol_319_entity_t *o = j < old_n ? &old[j] : NULL;
        if (e && (e->number >= CODOL_319_ENTITY_NONE || (i && e->number <= entities[i - 1].number))) return 0;
        if (e && !sendable(e)) { ++i; continue; }
        if (o && !sendable(o)) { ++j; continue; }
        if (o && (!e || o->number < e->number)) {
            entity_index(&w, (int)o->number, &previous);
            CODOL_WriteBits(&w, 1, 1);  /* removed */
            ++removed; ++j;
            continue;
        }
        if (o && o->number == e->number) {
            codol_msg_t before = w;
            int previous_before = previous, did = 0;
            if (o->etype != e->etype) return 0;
            entity_index(&w, (int)e->number, &previous);
            if (!write_changed(&w, e, o, center, &did) || w.failed) return 0;
            if (!did) { rewind_to(&w, &before); previous = previous_before; ++kept; }
            else ++changed;
            ++i; ++j;
            continue;
        }
        entity_index(&w, (int)e->number, &previous);
        CODOL_WriteBits(&w, 0, 1);
        CODOL_WriteBits(&w, 1, 1);
        CODOL_WriteBits(&w, 0, 1);
        if (!write_full(&w, e, center) || w.failed) return 0;
        ++added; ++i;
    }
    CODOL_WriteBits(&w, 0, 1);
    CODOL_WriteBits(&w, 1, 1);
    CODOL_WriteBits(&w, CODOL_319_ENTITY_NONE, 11);
    if (w.failed) return 0;
    *msg = w;
    if (counts) { counts[0] = kept; counts[1] = changed; counts[2] = added; counts[3] = removed; }
    return 1;
}
