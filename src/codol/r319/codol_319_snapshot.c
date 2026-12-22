/* CoD Online 3.19.26.22 snapshot message. See codol_319_snapshot.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_script_hud_notifications.h"
#include "codol_319_snapshot.h"
#include "codol_319_csmap.h"
#include "codol_player_arrays.h"
#include "codol_delta.h"
#include <math.h>
#include <stdio.h>
#include <string.h>
#ifdef CODOL_SERVER
#include "codol_glass_world.h"
#include "codol_glass_snapshot.h"
#include "codol_player_worldweapon.h"
#include "codol_debug_spec.h"
#include "qcommon_io.h"
#include "cvar.h"
#endif

static char snapshot_failure[256];
const char *CODOL_319SnapshotFailure(void) { return snapshot_failure; }
#define FAIL(...) do { snprintf(snapshot_failure, sizeof(snapshot_failure), __VA_ARGS__); \
                       msg->overflowed = qtrue; return 0; } while (0)

/* sub_671D80 after the field list: stats gate (write_stats), clips (4-bit slot, 11-bit weapon,
 * 2047 = none, per hand a bit + 9-bit count), weapons (15 slots: present, index bit + 11-bit weapon, 5 record bits,
 * a 12-bit value 3.19 added, sent 0), reserves (4-bit slot, 11-bit weapon, 12-bit count), then 13 empty gates.
 * Weapon numbers are 3.19's (CODOL_QABuildPlayerArrays in the 3.19 build). */
/* record_values: the 12-bit value each weapon record carries at +8 (3.19 reader sub_671D80 -> record +8), or NULL */
static void write_inventory_values(codol_msg_t *w, const codol_player_array_updates_t *u, const uint16_t *record_values);
static void write_inventory(codol_msg_t *w, const codol_player_array_updates_t *u)
{
    write_inventory_values(w, u, NULL);
}
/* Stats gate (sub_671D80 after the field list): a 17-bit mask, bits 0..2 i16 -> ps+420/+424/+428, bit 3 u8 -> +432,
 * bits 4..16 i16 -> +436..+484 (DMZ armor at +436 [4], DMZ reserve ammo pools at +456..+468 [9..12], and DMZ weapon
 * mp/dmzLoot.csv row indices at +480/+484 [15..16], verified in s_mp_coPerkStatsTable_csv_6EC3D0 and 11 retail DMZ
 * demos). Every 3.19 snapshot is full against an empty baseline, so leaving the gate off (as before 2026-11-18)
 * gave the client health 0 / max 0 for the whole match: blood overlay from the moment of spawning, and a death
 * camera stuck at yaw 0. */
static void write_stats(codol_msg_t *w, const codol_qa_playerstate_t *ps)
{
    unsigned i, mask = ps ? (ps->stats_mask & 0x1FFFFu) : 0u;
    CODOL_WriteBits(w, !!mask, 1);
    if (!mask) return;
    CODOL_WriteBits(w, mask, 17);
    for (i = 0; i < 3; ++i)
        if (mask & (1u << i)) CODOL_WriteShort(w, (uint32_t)(uint16_t)(int16_t)ps->stats[i]);
    if (mask & 8u) CODOL_WriteByte(w, (uint32_t)(uint8_t)ps->stats[3]);
    for (i = 4; i < 17; ++i)
        if (mask & (1u << i)) CODOL_WriteShort(w, (uint32_t)(uint16_t)(int16_t)ps->stats[i]);
}

static void write_inventory_values(codol_msg_t *w, const codol_player_array_updates_t *u, const uint16_t *record_values)
{
    unsigned i, hand;
    if (!u) {
        for (i = 0; i < 3; ++i) CODOL_WriteBits(w, 0, 1);
        return;
    }
    for (i = 0; i < 16; ++i) if (u->clip_mask & (1u << i)) {
        CODOL_WriteBits(w, 1, 1);
        CODOL_WriteBits(w, i, 4);
        CODOL_WriteBits(w, u->clip_index[i] < 0 ? 2047u : (uint32_t)u->clip_index[i] & 2047u, 11);
        for (hand = 0; hand < 2; ++hand) {
            int present = !!(u->clip_presence[i] & (1u << hand));
            CODOL_WriteBits(w, present, 1);
            if (present) CODOL_WriteBits(w, u->clip_ammo[i][hand] & 511u, 9);
        }
    }
    CODOL_WriteBits(w, 0, 1);                               /* clips: end */
    CODOL_WriteBits(w, !!u->weapons_mask, 1);
    if (u->weapons_mask) for (i = 0; i < 15; ++i) {
        int present = !!(u->weapons_mask & (1u << i));
        CODOL_WriteBits(w, present, 1);
        if (!present) continue;
        present = !!(u->weapon_index_mask & (1u << i));
        CODOL_WriteBits(w, present, 1);
        if (present) CODOL_WriteBits(w, u->weapon_index[i] & 2047u, 11);
        /* five bits, one per byte of the 3.19 weapon record (+0 raised before ... +3 rechamber pending, +4), then
         * the 12-bit value at +8 */
        CODOL_WriteBits(w, u->weapon_flags[i] & 31u, 5);
        CODOL_WriteBits(w, record_values ? record_values[i] & 4095u : 0u, 12);
    }
    for (i = 0; i < 16; ++i) if (u->reserve_mask & (1u << i)) {
        CODOL_WriteBits(w, 1, 1);
        CODOL_WriteBits(w, i, 4);
        CODOL_WriteBits(w, u->reserve_type[i] & 2047u, 11);
        CODOL_WriteBits(w, u->reserve_ammo[i] & 4095u, 12);
    }
    CODOL_WriteBits(w, 0, 1);                               /* reserves: end */
}

/* 3.19 hudelem table (sub_671B60, 42 fields at 0xDA9138): QA's fields in QA's order with three widths grown:
 * 14 flags 18 -> 25 bits, 22 (+140) and 33 (+72) 10 -> 11. Colours (0, 12, 27; code -85) use the colour codec,
 * x/y/z (2, 1, 8) the 16-bit centre form. */
static const int hud_bits_319[CODOL_HUD_FIELDS] = {
    CODOL_QA_COLOR_CODEC,-91,-92,4,10,10,10,11,-90,0,-97,8,CODOL_QA_COLOR_CODEC,16,25,4,-86,-97,16,-86,4,
    0,11,-97,16,10,10,CODOL_QA_COLOR_CODEC,-97,5,12,-65,-65,11,-97,-97,16,-99,-99,8,4,32
};

/* Validate one 3.19 hudelem against hud_bits_319; returns the failing field index or CODOL_HUD_FIELDS if encodable. */
static unsigned hud_elem_first_bad_field(const codol_hud_element_t *elem, const codol_delta_context_t *base_ctx)
{
    uint8_t buf[128];
    codol_msg_t probe;
    codol_delta_context_t ctx;
    unsigned f;
    if (!elem->field[3]) return 3u;
    for (f = 0; f < CODOL_HUD_FIELDS; ++f) {
        if (!elem->field[f]) continue;
        ctx = *base_ctx;
        CODOL_MsgWriteInit(&probe, buf, sizeof(buf));
        if (!CODOL_WriteDeltaValue(&probe, hud_bits_319[f], 0u, elem->field[f], &ctx) || probe.failed)
            return f;
    }
    return CODOL_HUD_FIELDS;
}

static void write_objectives_gate(codol_msg_t *w, const codol_hud_state_t *hud,
                                  uint32_t server_time, const float *center)
{
    /* 3.19 objective netfields (netfields_319.json "objective", 9 fields):
     *   0..2: origin[0..2] (0 = float), 3: icon (12 bits), 4: entNum (11 bits),
     *   5: teamNum (4 bits), 6..8: unused here (always 0).
     * Gate 7 (oracle_319.py): 1-bit gate, then 32 slots of 3-bit state +
     * 9-field delta_struct (4-bit last, mode=1 unary gaps). */
    static const int obj_bits[6] = {0, 0, 0, 12, 11, 4};
    static uint8_t obj_scratch[4096];
    codol_msg_t trial;
    codol_delta_context_t ctx;
    unsigned k, any = 0;

    if (!hud || !center) {
        CODOL_WriteBits(w, 0, 1);
        return;
    }
    for (k = 0; k < CODOL_OBJECTIVE_SLOTS; ++k) {
        if (hud->objectives[k].state) {
            any = 1;
            break;
        }
    }
    if (!any) {
        CODOL_WriteBits(w, 0, 1);
        return;
    }
    memset(&ctx, 0, sizeof(ctx));
    ctx.server_time = server_time;
    if (!CODOL_SetDeltaPositionBase(&ctx, center)) {
        CODOL_WriteBits(w, 0, 1);
        return;
    }
    CODOL_MsgWriteInit(&trial, obj_scratch, sizeof(obj_scratch));
    for (k = 0; k < CODOL_OBJECTIVE_SLOTS; ++k) {
        const codol_objective_t *o = &hud->objectives[k];
        int last = -1, prev = -1;
        unsigned f;
        CODOL_WriteBits(&trial, o->state & 7u, 3);
        if (o->state) {
            for (f = 0; f < 6; ++f)
                if (o->field[f]) last = (int)f;
        }
        if (last < 0) {
            CODOL_WriteBits(&trial, 0, 1);
            continue;
        }
        CODOL_WriteBits(&trial, 1, 1);
        CODOL_WriteBits(&trial, (uint32_t)last, 4); /* bitlen_for(9) == 4 */
        for (f = 0; f <= (unsigned)last; ++f) {
            unsigned delta;
            if (!o->field[f]) continue;
            delta = (unsigned)((int)f - prev);
            while (delta > 1) {
                CODOL_WriteBits(&trial, 0, 1);
                --delta;
            }
            CODOL_WriteBits(&trial, 1, 1);
            prev = (int)f;
            if (!CODOL_WriteDeltaValue(&trial, obj_bits[f], 0u, o->field[f], &ctx)) {
                CODOL_WriteBits(w, 0, 1);
                return;
            }
        }
    }
    if (trial.failed) {
        CODOL_WriteBits(w, 0, 1);
        return;
    }
    CODOL_WriteBits(w, 1, 1);
    for (k = 0; k < CODOL_OBJECTIVE_SLOTS; ++k) {
        const codol_objective_t *o = &hud->objectives[k];
        int last = -1, prev = -1;
        unsigned f;
        CODOL_WriteBits(w, o->state & 7u, 3);
        if (o->state) {
            for (f = 0; f < 6; ++f)
                if (o->field[f]) last = (int)f;
        }
        if (last < 0) {
            CODOL_WriteBits(w, 0, 1);
            continue;
        }
        CODOL_WriteBits(w, 1, 1);
        CODOL_WriteBits(w, (uint32_t)last, 4);
        for (f = 0; f <= (unsigned)last; ++f) {
            unsigned delta;
            if (!o->field[f]) continue;
            delta = (unsigned)((int)f - prev);
            while (delta > 1) {
                CODOL_WriteBits(w, 0, 1);
                --delta;
            }
            CODOL_WriteBits(w, 1, 1);
            prev = (int)f;
            CODOL_WriteDeltaValue(w, obj_bits[f], 0u, o->field[f], &ctx);
        }
    }
}

/* Pre-objective gate 1 (3.19 sub_671D80 @ 14560..14615, HudZombieArena
 * sub_717960): 1-bit any_changed; if 1, for each of 7 slots: 1-bit
 * slot_changed, if 1: 1-bit id_changed (+ raw LE int16 id via byte cursor),
 * 1-bit flags_changed (+ 28-bit flags & 0x0FFFFFFF). */
static void write_zarena_skills_gate(codol_msg_t *w, const int16_t skills[7])
{
    unsigned i;
    int any = 0;
    if (skills) {
        for (i = 0; i < 7u; ++i) {
            if (skills[i]) { any = 1; break; }
        }
    }
    if (!any) {
        CODOL_WriteBits(w, 0, 1);
        return;
    }
    CODOL_WriteBits(w, 1, 1);
    for (i = 0; i < 7u; ++i) {
        if (!skills[i]) {
            CODOL_WriteBits(w, 0, 1);
            continue;
        }
        CODOL_WriteBits(w, 1, 1); /* slot changed */
        CODOL_WriteBits(w, 1, 1); /* id changed */
        CODOL_WriteByte(w, (uint8_t)((uint16_t)skills[i] & 0xFFu));
        CODOL_WriteByte(w, (uint8_t)(((uint16_t)skills[i] >> 8) & 0xFFu));
        CODOL_WriteBits(w, 0, 1); /* flags unchanged */
    }
}

/* Trailing gate 12 (3.19 sub_671D80 @ ps+14388..14451 -> sub_52BA80 -> cg+0x192FD0..0x1930C0):
 * 1-bit present, then sparse loop of 4-bit slot (0..15) + 13-bit value + 1-bit has_more.
 * Feeds DMZ Jumbotron (shots/players/loot), bottom-left In Play X/Y, and Healing/Attachment bag slots. */
static void write_dmz_gate12(codol_msg_t *w, const uint16_t vals[16], uint16_t mask)
{
    unsigned i, remaining = 0;
    if (!vals || !mask) {
        CODOL_WriteBits(w, 0, 1);
        return;
    }
    for (i = 0; i < 16u; ++i)
        if (mask & (1u << i)) ++remaining;
    if (!remaining) {
        CODOL_WriteBits(w, 0, 1);
        return;
    }
    CODOL_WriteBits(w, 1, 1);
    for (i = 0; i < 16u; ++i) {
        if (!(mask & (1u << i))) continue;
        --remaining;
        CODOL_WriteBits(w, i, 4);
        CODOL_WriteBits(w, vals[i] & 0x1FFFu, 13);
        CODOL_WriteBits(w, remaining ? 1u : 0u, 1);
    }
}

/* The 13 gates after the reserves (sub_671D80): 7 pre-objective gates
 * (gate 1 = 7-slot Zarena skill block at ps+14560..14615), gate 7 = objectives
 * (32 slots, compass/minimap icons), gate 8 = HUD (archival then current
 * element list, sub_671B60 x2: hitmarkers, timers, splashes), then 4 trailing
 * lists (gates 9..11 empty; gate 12 = 16x13-bit DMZ counters/bag). */
static void write_tail_gates(codol_msg_t *w, const codol_qa_playerstate_t *ps, uint32_t server_time,
                             const float *center, const int16_t zarena_skills[7],
                             const uint16_t dmz_gate12[16], uint16_t dmz_gate12_mask)
{
    static uint8_t scratch[32768];
    unsigned i;
    int hud = 0;
    CODOL_WriteBits(w, 0, 1); /* pre-obj gate 0 (14500) */
    write_zarena_skills_gate(w, zarena_skills); /* pre-obj gate 1 (14560..14615) */
    for (i = 2; i < 7; ++i) CODOL_WriteBits(w, 0, 1);
    write_objectives_gate(w, ps ? ps->hud : NULL, server_time, center);
    if (ps && ps->hud && center && (ps->hud->count[0] || ps->hud->count[1])) {
        /* 3.19 numbers the HUD types one higher from 4 on: its draw switch (sub_54B3F0, 0x562B97) takes 5 as the
         * image (sub_539740, material at +0x54), 6..11 as the timers, 12/13 as the clocks ("needle") and tests 14
         * for the waypoint. QA and C1 send 4 for the image, so the hitmarker and every icon went undrawn (2026-11-17) */
        static codol_hud_state_t merged;
        codol_delta_context_t ctx;
        unsigned a, m;
        memset(&ctx, 0, sizeof(ctx));
        ctx.server_time = server_time;
        if (CODOL_SetDeltaPositionBase(&ctx, center)) {
            memset(&merged, 0, sizeof(merged));
            for (a = 0; a < 2; ++a) {
                unsigned kept = 0;
                for (m = 0; m < ps->hud->count[a] && m < CODOL_HUD_SLOTS; ++m) {
                    codol_hud_element_t elem = ps->hud->elements[a][m];
                    unsigned bad_f;
                    if (elem.field[3] >= 4u) ++elem.field[3];
                    /* -65 codec (fxDecayStartTime/fxDecayDuration) requires multiples of 100ms up to 102300ms. */
                    if (elem.field[31]) {
                        uint32_t v = elem.field[31];
                        if (v > 102300u) v = 102300u;
                        else if (v % 100u) v = ((v + 50u) / 100u) * 100u;
                        if (v > 102300u) v = 102300u;
                        elem.field[31] = v;
                    }
                    if (elem.field[32]) {
                        uint32_t v = elem.field[32];
                        if (v > 102300u) v = 102300u;
                        else if (v % 100u) v = ((v + 50u) / 100u) * 100u;
                        if (v > 102300u) v = 102300u;
                        elem.field[32] = v;
                    }
                    bad_f = hud_elem_first_bad_field(&elem, &ctx);
                    if (bad_f < CODOL_HUD_FIELDS) {
#if defined(CODOL_DEBUG_BUILD) && defined(CODOL_SERVER)
                        CODOL_SPEC_VIOLATION(SPEC_WIRE,
                            "3.19 HUD dropped %s[%u] type=%u: field %u (bits %d) val=0x%08x",
                            a ? "cur" : "arc", m, elem.field[3], bad_f, hud_bits_319[bad_f], elem.field[bad_f]);
#endif
                        continue;
                    }
                    merged.elements[a][kept++] = elem;
                }
                merged.count[a] = kept;
            }
            if (merged.count[0] || merged.count[1]) {
                const codol_hud_state_t *hud_out = &merged;
                codol_msg_t trial;
                codol_delta_context_t tctx = ctx;
                CODOL_MsgWriteInit(&trial, scratch, sizeof(scratch));   /* CODOL_WriteHudElems writes the gate bit */
                hud = CODOL_WriteHudElems(&trial, NULL, hud_out, hud_bits_319, &tctx) && !trial.failed;
                if (hud) {
                    codol_delta_context_t wctx = ctx;
                    hud = CODOL_WriteHudElems(w, NULL, hud_out, hud_bits_319, &wctx);
                } else {
#if defined(CODOL_DEBUG_BUILD) && defined(CODOL_SERVER)
                    CODOL_SPEC_VIOLATION(SPEC_WIRE,
                        "3.19 HUD trial encode failed (arc=%u cur=%u, bytes=%u)",
                        merged.count[0], merged.count[1], (unsigned)trial.size);
#endif
                }
            }
        }
    }
    if (!hud) CODOL_WriteBits(w, 0, 1);
    for (i = 0; i < 3; ++i) CODOL_WriteBits(w, 0, 1);
    write_dmz_gate12(w, dmz_gate12, dmz_gate12_mask);
}

/* Bit widths for the 87-field 3.19 client state table (0 = 32-bit float; 0xFF = unused by server). */
static const uint8_t client_field_bits[CODOL_319_CLIENT_FIELDS] = {
    /* 0..7   */ 11, 32, 32, 32, 32, 32, 32, 32,
    /* 8..16  */ 0, 0, 0, 0, 0, 0, 0, 0, 0,
    /* 17..20 */ 4, 1, 1, 16,
    /* 21..32 */ 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32,
    /* 33..39 */ 0xFF, 0xFF, 0xFF, 11, 0xFF, 0xFF, 3,
    /* 40..49 */ 0xFF, 11, 0xFF, 8, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 8,
    /* 50..59 */ 0xFF, 10, 10, 11, 10, 10, 0xFF, 0xFF, 0xFF, 0xFF,
    /* 60..69 */ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    /* 70..79 */ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    /* 80..86 */ 0, 0, 0, 0, 0, 0, 0
};

static void build_client_wire(const codol_qa_client_t *e,
                              const codol_319_entity_t *ents, size_t nents, int archived,
                              codol_319_client_wire_t *out)
{
    unsigned a;
    memset(out, 0, sizeof(*out));
    if (e->abilities) {
        /* cgame 0x54BD92 / 0x54C236: entry +152..+172 (fields 2..7) -> ps+1424 masks, +176..+316 (fields 8..16, then
         * 60..86) -> ps+1448, 36 value slots in a row (sub_4E8020). Was 3+a / 66+..: every perk read one word off. */
        for (a = 0; a < CODOL_QA_ABILITY_MASKS; ++a)
            out->val[2 + a] = e->ability_masks[a];
        for (a = 0; a < CODOL_QA_ABILITY_VALUES; ++a) {
            uint32_t word;
            memcpy(&word, &e->ability_values[a], sizeof(word));
            out->val[a < 9 ? 8 + a : 60 + (a - 9)] = word;
        }
    }
    out->val[CODOL_319_CF_TEAM] = e->team & 0x7FFu;
    /* 3.19 client entry field 1 (table 0xDA8078: offset +0x40, 32 bits); cgame 0x54BD53 copies
     * entry+0x40 to clientinfo+0xA4, which sub_466450 reads as the Zombie Siege battery charge. */
    out->val[1] = e->battery_energy;
    /* Character: 3.19 builds a player's body only from these (cgame sub_541800 -> sub_80E600): +336 type (> 0, else
     * the legacy attach-model path, whose null body model crashed cgame at 0x783440 looking up a tag), +340 gender,
     * +344 skin, +124 the character's marketplace item id (16 bits), and +76..+120 a 384-bit mask of the
     * customization items of that character's list that are worn (0 = its default parts). */
    {
        /* the player's own operator and worn customization items (CODOL_319CharacterLook, sv_snapshot.c) */
        unsigned op, w;
        uint32_t mask[12];
        int gender;
        CODOL_319CharacterLook(e->slot, &op, mask, &gender);
        out->val[17] = e->char_type ? e->char_type & 15u : 1u;
        out->val[18] = gender >= 0 ? ((uint32_t)gender & 1u) : (e->gender & 1u);
        out->val[19] = e->skin & 1u;
        out->val[20] = op & 0xFFFFu;
        for (w = 0; w < 12; ++w)
            out->val[21 + w] = mask[w];
    }
    {
        /* The action slot [{ACTION_SLOT_HELP}] names in a killstreak splash (script setActionSlotHelp, set before the
         * splash): 3.19 client field 39, offset 16, 3 bits, slot - 1 as in C1's client state. Without it every hint said
         * slot 1's key (7) whichever slot the reward was in. */
        unsigned help = CODOL_ClientActionSlotHelp((unsigned)e->slot);
        if (help > 1 && help <= 8) out->val[39] = (help - 1u) & 7u;
    }
    {
        /* The killcam playercard: cgame 0x54BD4A..0x54BE1E copies entry +68 / +72 (fields 43 rank, 49 prestige) to
         * clientinfo +0x9C / +0xA0 and +128..+144 (fields 51..55: icon, title, background, nameplate, frame rows) to
         * +0x3C0..+0x3D0; the 'L' command's card slot (sub_7C31B0) takes them from there. Without them every card in a
         * killcam was level 1 with the default emblem, title, background and name colour. */
        static const uint8_t card_field[CODOL_319_CARD_VALUES] = {43, 49, 51, 52, 53, 54, 55};
        static const uint8_t card_bits[CODOL_319_CARD_VALUES] = {8, 8, 10, 10, 11, 10, 10};
        unsigned card[CODOL_319_CARD_VALUES], k;
        if (CODOL_319ClientCard(e->slot, card)) {
            for (k = 0; k < CODOL_319_CARD_VALUES; ++k) {
                uint32_t mask = (UINT32_C(1) << card_bits[k]) - 1u;
                out->val[card_field[k]] = card[k] & mask;
            }
        }
    }
    {
        /* The world gun per hand: 3.19 cgame copies entry +320 / +324 (fields 0 / 41, 11 bits each; client netfield
         * table 0xDA8074, clientNum at +0 so ebx = entry + 4 in sub_54B3F0 0x54BD7A / 0x54BD86, build 1649370) to
         * client info +916 / +920. A shot (sub_595DF0) looks up tag_flash on that entity's DObj (word_7855720[n]);
         * with 0 it uses the shooter's own body, which holds no gun on codoMP_319 (the gun is the linked mover of
         * codol_player_worldweapon.c): no muzzle flash, tracer from the head (2026-11-26). Fields 86 / 0 (+316 /
         * +320) were one word early: the right gun went into the last ability slot and the left one into hand 0.
         * During archived (killcam) snapshots, derive the world-gun entity numbers from the snapshot's own entity
         * list rather than live g_entities (dead or weapon-switched players already freed their live mover). */
        unsigned right = 0, left = 0;
        if (archived && ents && nents) {
            int f_weap = CODOL_319EntityFieldAt(6, 104);
            int f_link = CODOL_319EntityFieldAt(6, 236);
            size_t ei;
            if (f_weap >= 0 && f_link >= 0) {
                for (ei = 0; ei < nents; ++ei) {
                    uint32_t link;
                    if (ents[ei].etype != 6 || !ents[ei].field[f_weap]) continue;
                    link = ents[ei].field[f_link];
                    if ((link & 0xFFFFu) != (unsigned)(e->slot + 1)) continue;
                    if (((link >> 16) & 0xFFu) == CODOL_319_LINK_TAG_FIRST + 1u)
                        left = ents[ei].number;
                    else
                        right = ents[ei].number;
                }
            }
        } else {
            right = CODOL_PlayerWorldWeaponEntity((unsigned)e->slot, 0);
            left = CODOL_PlayerWorldWeaponEntity((unsigned)e->slot, 1);
        }
        if (right && right < 2048) out->val[0] = right & 0x7FFu;
        if (left && left < 2048) out->val[41] = left & 0x7FFu;
    }
}

/* One client state against `old` (or all-zero when old == NULL): struct-changed bit,
 * lastChanged (87 fields -> 7 bits), mode-1 gaps (zeros, then a one), each value: nonzero bit, then the low
 * (n & 7) bits and whole bytes; a float (width 0) as bit 1 + the whole word. */
static int write_client_delta(codol_msg_t *w, const codol_319_client_wire_t *cur,
                              const codol_319_client_wire_t *old)
{
    uint8_t fi[CODOL_319_CLIENT_FIELDS];
    unsigned nf = 0, a, prev, i;
    for (i = 0; i < CODOL_319_CLIENT_FIELDS; ++i) {
        uint32_t ov;
        if (client_field_bits[i] == 0xFF) continue;
        ov = old ? old->val[i] : 0u;
        if (cur->val[i] != ov || (!old && i == CODOL_319_CF_TEAM))
            fi[nf++] = (uint8_t)i;
    }
    if (!nf) {
        CODOL_WriteBits(w, 0, 1);                           /* struct unchanged */
        return !w->failed;
    }
    CODOL_WriteBits(w, 1, 1);                               /* struct changed */
    CODOL_WriteBits(w, fi[nf - 1], 7);                      /* lastChanged */
    prev = (unsigned)-1;
    for (a = 0; a < nf; ++a) {
        unsigned idx = fi[a];
        uint8_t bits = client_field_bits[idx];
        uint32_t val = cur->val[idx];
        for (i = 1; i < idx - prev; ++i) CODOL_WriteBits(w, 0, 1);
        CODOL_WriteBits(w, 1, 1);
        prev = idx;
        if (!bits) {
            uint32_t ov = old ? old->val[idx] : 0u;
            if (val == 0u) {
                CODOL_WriteBits(w, 0, 1);
                CODOL_WriteBits(w, 0, 1);
            } else if (val == 0x80000000u) {
                CODOL_WriteBits(w, 0, 1);
                CODOL_WriteBits(w, 1, 1);
            } else {
                CODOL_WriteBits(w, 1, 1);
                CODOL_WriteBits(w, 1, 1);
                CODOL_WriteLong(w, val ^ ov);
            }
        } else {
            CODOL_WriteBits(w, val ? 1u : 0u, 1);
            if (!val) continue;
            {
                unsigned low = bits & 7u, shift;
                uint32_t ov = old ? old->val[idx] : 0u;
                uint32_t x = val ^ ov;
                uint32_t v = bits == 32 ? x : x & ((UINT32_C(1) << bits) - 1u);
                if (low) CODOL_WriteBits(w, v & ((1u << low) - 1u), low);
                for (shift = low; shift < bits; shift += 8) CODOL_WriteByte(w, (uint8_t)((v >> shift) & 0xFFu));
            }
        }
    }
    return !w->failed;
}

static int client_wire_equal(const codol_319_client_wire_t *a, const codol_319_client_wire_t *b)
{
    return memcmp(a->val, b->val, sizeof(a->val)) == 0;
}

/* Actor composition list (3.19 sub_471980 / MSG_ReadDeltaStruct sub_670FF0, the same framing as QA's codol_actors.c): per
 * entry a "more" bit, a "next slot" bit or a 5-bit slot, a "removed" bit, then the fields that differ from the BASELINE
 * (a changed bit, the last changed field in 5 bits, mode-3 gaps, each value in the table's code). The baseline of a new
 * actor is NOT zero: the client starts it from a default record (0xDA9920, 88 bytes; Ember Forge's server holds the same
 * bytes at 0x853D40 and builds every actor from them), e.g. base model 0x4f2, part 0 model 0x4f3, flags 3. A value is
 * XOR-coded against that default, and a field the server leaves alone must equal it. Codes of the 24 rows (0xDA63E8). */
static const int actor_codes_319[CODOL_319_ACTOR_FIELDS] = {
    -58,-100,-100,-57,-97,16,-57,-100,10,12,-97,-57,32,10,10,6,10,6,10,6,11,11,11,6
};
/* the default record's value of each of the 24 rows (the bytes at the row's offset) */
static const uint32_t actor_default_319[CODOL_319_ACTOR_FIELDS] = {
    0,0,0,0,0,0,0,0, 0x4f2, 0,0,1, 3, 0x4f3, 0x525, 3, 0,0,0,0, 0x159, 2, 0xFFFFFFFFu, 0
};
const uint32_t *CODOL_319ActorDefault(void) { return actor_default_319; }
static int write_actors(codol_msg_t *m, const codol_319_actor_t *a, size_t n)
{
    codol_delta_context_t ctx;
    int last = -1;
    size_t k;
    unsigned i;
    memset(&ctx, 0, sizeof(ctx));
    for (k = 0; k < n; ++k) {
        int lc = -1, previous = -1;
        if (a[k].number >= 32 || (k && a[k].number <= a[k - 1].number)) { m->failed = 1; return 0; }
        CODOL_WriteBits(m, 1, 1);
        CODOL_WriteBits(m, a[k].number == (unsigned)(last + 1), 1);
        if (a[k].number != (unsigned)(last + 1)) CODOL_WriteBits(m, a[k].number, 5);
        last = (int)a[k].number;
        CODOL_WriteBits(m, 0, 1);                           /* not removed */
        for (i = 0; i < CODOL_319_ACTOR_FIELDS; ++i) if (a[k].field[i] != actor_default_319[i]) lc = (int)i;
        CODOL_WriteBits(m, lc >= 0, 1);
        if (lc < 0) continue;
        CODOL_WriteBits(m, (uint32_t)lc, 5);
        for (i = 0; (int)i <= lc; ++i) {
            unsigned gap;
            if (a[k].field[i] == actor_default_319[i]) continue;
            gap = (unsigned)((int)i - previous); previous = (int)i;
            CODOL_WriteBits(m, gap == 1, 1);
            if (gap != 1) {
                --gap;
                while (gap >= 7) { CODOL_WriteBits(m, 7, 3); gap -= 7; }
                CODOL_WriteBits(m, gap, 3);
            }
            if (!CODOL_WriteDeltaValue(m, actor_codes_319[i], actor_default_319[i], a[k].field[i], &ctx)) {
                m->failed = 1; return 0;
            }
        }
    }
    CODOL_WriteBits(m, 0, 1);                               /* actors: end */
    return !m->failed;
}

/* ---- actor animation commands (client sub_471D80 / sub_671650 / sub_671700; layout from Ember Forge's sub_4B8A0B) ----
 * One bit "any commands", then (bit 1, a byte count, that many 12-bit animation numbers: the table every record indexes
 * with bitlength(count - 1) bits), then per record: bit 0 (new), an entity (command 3, 11 bits) and a time (command 4,
 * delta to the server time) when they change, the type's command (1 anim, 2 knob, 8 knob-all, 11 clear, 12 clear-all,
 * 13 set-time), the table index (a second for knob-all), and the weights; the list ends with command 5. Commands use
 * the prefix code of sub_4B88D4: 1..4 '1'+2 bits, 5..8 '01'+2, 9..12 '001'+2, 13..16 '000'+2. */
static void anim_command(codol_msg_t *m, unsigned c)
{
    if (c <= 4) { CODOL_WriteBits(m, 1, 1); CODOL_WriteBits(m, c - 1, 2); }
    else {
        CODOL_WriteBits(m, 0, 1);
        if (c <= 8) { CODOL_WriteBits(m, 1, 1); CODOL_WriteBits(m, c - 5, 2); }
        else { CODOL_WriteBits(m, 0, 1); CODOL_WriteBits(m, c <= 12, 1); CODOL_WriteBits(m, c - (c < 13 ? 9 : 13), 2); }
    }
}
static unsigned anim_quant(double x) { double f = floor(x); return f < 0 ? 0u : f > 31 ? 31u : (unsigned)f; }
static void anim_blend(codol_msg_t *m, float v)
{
    unsigned n = (unsigned)floor(((double)(v + 0.05f)) * 10.0);
    int small;
    CODOL_WriteBits(m, n != 2, 1);
    if (n == 2) return;
    CODOL_WriteBits(m, n != 1, 1);
    if (n == 1) return;
    small = n == 0 || (n >= 3 && n <= 5);
    CODOL_WriteBits(m, small, 1);
    if (small) CODOL_WriteBits(m, n ? n - 2 : 0, 2);
    else CODOL_WriteBits(m, n > 12 ? 7u : n - 6, 3);
}
static int anim_ok(float v, float max) { return v == v && v >= 0.0f && max >= v; }
static const unsigned char anim_code[7] = { 0, 11, 12, 1, 2, 8, 13 };
/* 1 = written (or nothing to write), 0 = the list cannot be expressed (the caller writes "no commands") */
static int write_anim_commands(codol_msg_t *m, const codol_319_animcmd_t *c, size_t n, uint32_t server_time)
{
    uint16_t table[260];
    unsigned nt = 0, width = 0, i, j;
    long ent = -1;
    uint32_t last_time = 0;
    int have_time = 0;
    if (!n) { CODOL_WriteBits(m, 0, 1); return 1; }
    if (n > 0x400 || !c) return 0;
    for (i = 0; i < n; ++i) {
        const codol_319_animcmd_t *r = &c[i];
        unsigned ids[2], k, nid = r->type == 5 ? 2u : 1u;
        if (r->type < 1 || r->type > 6 || r->entity > 2043 || r->arg2 > 3 || (r->type < 3 && r->arg2) || r->id > 0xFFE ||
            r->id2 > 0xFFE || !anim_ok(r->goal_weight, 5.0f) || !anim_ok(r->playback_rate, 5.0f) ||
            !anim_ok(r->blend, 1.7f) || !anim_ok(r->fraction, 1.0f))
            return 0;
        ids[0] = r->id; ids[1] = r->id2;
        for (k = 0; k < nid; ++k) {
            for (j = 0; j < nt && table[j] != ids[k]; ++j) {}
            if (j == nt) { if (nt >= 255) return 0; table[nt++] = (uint16_t)ids[k]; }
        }
    }
    CODOL_WriteBits(m, 1, 1);
    CODOL_WriteBits(m, 1, 1);
    /* the table count is a BYTE (client sub_66ED70 reads data[readcount++], not 8 bits of the bit stream): written as a
     * byte after the partial byte the two flag bits sit in. As 8 bits it straddled that byte and every later field read
     * from the wrong place ("156 1070", "155 bathroom": 2026-11-19). */
    CODOL_WriteByte(m, nt);
    for (i = 0; i < nt; ++i) CODOL_WriteBits(m, table[i], 12);
    if (nt > 1) { unsigned v = nt - 1; while (v) { ++width; v >>= 1; } }
    for (i = 0; i < n; ++i) {
        const codol_319_animcmd_t *r = &c[i];
        unsigned idx;
        CODOL_WriteBits(m, 0, 1);
        if ((long)r->entity != ent) { anim_command(m, 3); CODOL_WriteBits(m, r->entity, 11); ent = r->entity; }
        if (!have_time || r->time != last_time) {
            uint32_t delta = server_time - r->time;
            anim_command(m, 4);
            CODOL_WriteBits(m, delta > 0xFF, 1);
            if (delta > 0xFF) CODOL_WriteLong(m, r->time); else CODOL_WriteBits(m, delta, 8);
            last_time = r->time; have_time = 1;
        }
        anim_command(m, anim_code[r->type]);
        if (r->type >= 3 && r->type <= 5) CODOL_WriteBits(m, r->arg2, 2);
        for (idx = 0; idx < nt && table[idx] != r->id; ++idx) {}
        CODOL_WriteBits(m, idx, width);
        if (r->type == 5) {
            for (idx = 0; idx < nt && table[idx] != r->id2; ++idx) {}
            CODOL_WriteBits(m, idx, width);
        }
        if (r->type <= 2) anim_blend(m, r->blend);
        else if (r->type > 5) CODOL_WriteBits(m, anim_quant(((double)(r->fraction + 0.016129032f)) * 31.0), 5);
        else {
            float w = r->goal_weight, rate = r->playback_rate;
            if (fabs(w - 1.0f) >= 0.032258064f && fabs(w) >= 0.032258064f) {
                float lo = w > 1.0f ? 1.0f : 0.0f, range = w > 1.0f ? 4.0f : 1.0f;
                CODOL_WriteBits(m, 1, 1);
                CODOL_WriteBits(m, w > 1.0f, 1);
                CODOL_WriteBits(m, anim_quant((double)((range * 0.032258064f * 0.5f + (w - lo)) / range) * 31.0), 5);
            } else {
                CODOL_WriteBits(m, 0, 1);
                CODOL_WriteBits(m, fabs(w - 1.0f) < 0.032258064f, 1);
            }
            anim_blend(m, r->blend);
            CODOL_WriteBits(m, fabs(rate - 1.0f) >= 0.032258064f, 1);
            if (fabs(rate - 1.0f) >= 0.032258064f) {
                float lo = rate > 2.0f ? 2.0f : 0.0f, range = rate > 2.0f ? 3.0f : 2.0f;
                CODOL_WriteBits(m, rate > 2.0f, 1);
                CODOL_WriteBits(m, anim_quant((double)((range * 0.032258064f * 0.5f + (rate - lo)) / range) * 31.0), 5);
            }
        }
    }
    CODOL_WriteBits(m, 0, 1);
    anim_command(m, 5);
    return !m->failed;
}

int CODOL_Write319Snapshot(msg_t *msg, codol_319_snapshot_t *s)
{
    codol_msg_t wire;
    size_t c;
    if (!msg) return 0;
    if (!s || msg->overflowed || !msg->data || msg->splitData || msg->cursize || msg->bit || msg->maxsize < 64) {
        msg->overflowed = qtrue;
        return 0;
    }
    snapshot_failure[0] = 0;
    CODOL_MsgWriteInit(&wire, msg->data, (size_t)msg->maxsize);
    CODOL_WriteLong(&wire, s->reliable_ack);
    for (c = 0; s->cmds && c < s->ncmds; ++c) {
        if (s->cmds[c].text) {
            CODOL_WriteByte(&wire, 1);                      /* svc_serverCommand */
            CODOL_WriteLong(&wire, s->cmds[c].seq);
            CODOL_WriteData(&wire, (const uint8_t *)s->cmds[c].text, strlen(s->cmds[c].text) + 1);
            continue;
        }
        if (s->cmds[c].len > CODOL_QA_BINCMD_PAYLOAD_MAX) FAIL("binary command too long");
        CODOL_WriteByte(&wire, 2);                          /* svc_binaryServerCommand */
        CODOL_WriteLong(&wire, s->cmds[c].seq);
        CODOL_WriteShort(&wire, s->cmds[c].len);
        CODOL_WriteData(&wire, s->cmds[c].data, s->cmds[c].len);
    }
    CODOL_WriteByte(&wire, 0);                              /* svc_snapshot */
    CODOL_WriteLong(&wire, s->server_time);
    CODOL_WriteByte(&wire, s->delta_num);
    /* flag 8 makes a full snapshot the baseline (sub_471E90 keeps it at 0xC89A490), which the server sends empty
     * (SV_QASnapFlags); the others are read against it. */
    CODOL_WriteByte(&wire, s->snap_flags);
    if (s->ps) {
#if defined(CODOL_DEBUG_BUILD) && defined(CODOL_SERVER)
        CODOL_SPEC_CHECK(SPEC_WIRE,
            isfinite(s->ps->origin[0]) && isfinite(s->ps->origin[1]) && isfinite(s->ps->origin[2]) &&
            isfinite(s->ps->velocity[0]) && isfinite(s->ps->velocity[1]) && isfinite(s->ps->velocity[2]) &&
            isfinite(s->ps->yaw) && isfinite(s->ps->pitch),
            "3.19 snapshot ps client=%u has non-finite origin/velocity/angles",
            (unsigned)s->ps->client_num);
        if (s->ps->viewmodel_index == 1023u) {
            CODOL_SPEC_VIOLATION(SPEC_WIRE,
                "3.19 snapshot ps client=%u fell back to unmapped arms sentinel slot 1023",
                (unsigned)s->ps->client_num);
        }
#endif
        if (!CODOL_WriteQAPlayerStateFields(&wire, s->ps)) FAIL("player state fields could not be encoded");
    } else {
        CODOL_WriteBits(&wire, 0, 1);                       /* deltaPlayerState */
        CODOL_WriteBits(&wire, 0, 1);                       /* predicted */
        CODOL_WriteBits(&wire, 0, 8);                       /* changed field count (246 fields) */
    }
    write_stats(&wire, s->ps);
    if (s->ps && s->ps->weap319) {
        /* the inventory of the 3.19 block the server's PM_Weapon runs on (weapons +756, their records +816, reserves
         * +1052, clips +1172), not the engine's: a clip only the block holds (an alternate fire's) never reached the
         * client, which then predicted it empty and would not fire it; any drift between the two was a correction */
        static codol_player_array_updates_t own;
        static uint16_t record_values[15];
        const unsigned char *b = s->ps->weap319;
        unsigned k;
        memset(&own, 0, sizeof(own));
        memset(record_values, 0, sizeof(record_values));
        for (k = 0; k < 15; ++k) {
            int32_t key, a0, a1;
            memcpy(&key, b + 756 + 4 * k, 4);
            if (key >= (int32_t)CODOL_319_COMPOSED_FIRST) {
                const char *ct = CODOL_319ComposedText((unsigned)(key - (int32_t)CODOL_319_COMPOSED_FIRST));
                if (ct && !ct[0]) {
                    extern unsigned CODOL_319ServerAltToClient(int client, unsigned server_alt);
                    int alt_client = s->ps->recipient_client_plus_one
                                         ? (int)(s->ps->recipient_client_plus_one - 1u)
                                         : (int)s->ps->client_num;
                    unsigned cli_alt = CODOL_319ServerAltToClient(alt_client, (unsigned)key);
                    if (cli_alt) {
                        key = (int32_t)cli_alt;
                    } else if (key > (int32_t)CODOL_319_COMPOSED_FIRST) {
                        const char *parent_ct = CODOL_319ComposedText(
                            (unsigned)(key - 1 - (int32_t)CODOL_319_COMPOSED_FIRST));
                        if (!parent_ct || !parent_ct[0]) key = 0;
                    } else {
                        key = 0;
                    }
                }
            }
            if (key > 0) {
                own.weapons_mask |= 1u << k; own.weapon_index_mask |= 1u << k;
                /* each of the record's first five bytes is one bit on the wire (the client reads them back byte by
                 * byte): sending byte 0 alone cleared the client's "rechamber pending" byte (+3) every snapshot, so it
                 * never rechambered while the server did (fire, then ready on screen while the server refused; live
                 * prediction log 2026-11-17) */
                unsigned bit;
                int32_t value;
                own.weapon_index[k] = key; own.weapon_flags[k] = 0;
                for (bit = 0; bit < 5; ++bit) if (b[816 + 12 * k + bit]) own.weapon_flags[k] |= (uint8_t)(1u << bit);
                memcpy(&value, b + 816 + 12 * k + 8, 4);
                record_values[k] = (uint16_t)(value > 0 ? value & 4095 : 0);
            }
            memcpy(&key, b + 1172 + 12 * k, 4); memcpy(&a0, b + 1172 + 12 * k + 4, 4); memcpy(&a1, b + 1172 + 12 * k + 8, 4);
            if (key >= (int32_t)CODOL_319_COMPOSED_FIRST) {
                const char *ct = CODOL_319ComposedText((unsigned)(key - (int32_t)CODOL_319_COMPOSED_FIRST));
                if (ct && !ct[0]) {
                    extern unsigned CODOL_319ServerAltToClient(int client, unsigned server_alt);
                    int alt_client = s->ps->recipient_client_plus_one
                                         ? (int)(s->ps->recipient_client_plus_one - 1u)
                                         : (int)s->ps->client_num;
                    unsigned cli_alt = CODOL_319ServerAltToClient(alt_client, (unsigned)key);
                    if (cli_alt) key = (int32_t)cli_alt;
                }
            }
            if (key > 0) {
                own.clip_mask |= 1u << k; own.clip_index[k] = key;
                own.clip_presence[k] = 1u | (a1 > 0 ? 2u : 0u);
                own.clip_ammo[k][0] = a0 > 0 ? (uint32_t)a0 : 0u; own.clip_ammo[k][1] = a1 > 0 ? (uint32_t)a1 : 0u;
            }
            memcpy(&key, b + 1052 + 8 * k, 4); memcpy(&a0, b + 1052 + 8 * k + 4, 4);
            if (key > 0) {
                own.reserve_mask |= 1u << k; own.reserve_type[k] = key;
                own.reserve_ammo[k] = a0 > 0 ? (uint32_t)a0 : 0u;
            }
        }
        write_inventory_values(&wire, &own, record_values);
    } else
        write_inventory(&wire, s->ps ? s->ps->arrays : NULL);
    write_tail_gates(&wire, s->ps, s->server_time, s->center, s->zarena_skills,
                     s->dmz_gate12, s->dmz_gate12_mask);
    /* actor animation commands; a list the format cannot hold is dropped whole (the actors still go out) */
    /* codol_319ActorAnims 0 (default): no commands. The first client to receive them (2026-11-19, 155 commands in one
     * snapshot) failed in the snapshot parser right after ("156 1070": an 11-bit entity number past 1024; "155 bathroom":
     * an event number 221 past the 185 events), so the encoder is suspected of a bit misalignment until it is proven. */
    {
        static const cvar_t *gate;
        if (!gate) gate = Cvar_FindVar("codol_319ActorAnims");
        if (!(gate && gate->integer) || !write_anim_commands(&wire, s->anims, s->anims ? s->nanims : 0, s->server_time))
            CODOL_WriteBits(&wire, 0, 1);
    }
    if (!write_actors(&wire, s->actors, s->actors ? s->nactors : 0)) FAIL("actor list (%u)", (unsigned)s->nactors);
    if (s->delta_num) {
        if (!CODOL_Write319EntitiesDelta(&wire, s->center, s->entities, s->nentities, s->old, s->old_n, s->counts))
            FAIL("delta entity list (%u against %u)", (unsigned)s->nentities, (unsigned)s->old_n);
    } else if (s->nentities) {
        if (!s->center) FAIL("%u entities but no map centre", (unsigned)s->nentities);
        if (!CODOL_Write319Entities(&wire, s->center, s->entities, s->nentities))
            FAIL("entity list (%u): %s", (unsigned)s->nentities, CODOL_319EntitiesFailure());
    } else {
        CODOL_WriteBits(&wire, 0, 1);
        CODOL_WriteBits(&wire, 1, 1);
        CODOL_WriteBits(&wire, CODOL_319_ENTITY_NONE, 11);
    }
    {
        static codol_319_client_wire_t cur_clients[32];
        uint32_t cur_mask = 0;
        int archived = s->ps && s->ps->delta_time != 0;
        int prev = -1;
        size_t k;
        if (!s->delta_num || s->old_clients || s->cur_clients_out) {
            if ((s->nclients && !s->clients) || s->nclients > CODOL_QA_MAX_CLIENTS)
                FAIL("client entries: %u", (unsigned)s->nclients);
            for (k = 0; k < s->nclients; ++k) {
                int slot = s->clients[k].slot;
                if (slot < 0 || slot > 31 || slot <= prev)
                    FAIL("client entry slot %d after %d", slot, prev);
                prev = slot;
                build_client_wire(&s->clients[k], s->entities, s->nentities, archived, &cur_clients[slot]);
                cur_mask |= UINT32_C(1) << slot;
            }
            if (s->cur_clients_out) {
                for (k = 0; k < 32; ++k) {
                    if (cur_mask & (UINT32_C(1) << k))
                        s->cur_clients_out[k] = cur_clients[k];
                }
            }
            if (s->cur_client_mask_out) *s->cur_client_mask_out = cur_mask;
        }
        prev = -1;
        if (!s->delta_num) {
            for (k = 0; k < 32; ++k) {
                int slot = (int)k;
                if (!(cur_mask & (UINT32_C(1) << k))) continue;
                CODOL_WriteBits(&wire, 1, 1);                   /* another entry */
                if (slot == prev + 1) CODOL_WriteBits(&wire, 1, 1);
                else { CODOL_WriteBits(&wire, 0, 1); CODOL_WriteBits(&wire, (uint32_t)slot, 5); }
                prev = slot;
                CODOL_WriteBits(&wire, 0, 1);                   /* not removed */
                if (!write_client_delta(&wire, &cur_clients[slot], NULL)) FAIL("client %d entry", slot);
            }
        } else if (s->old_clients) {
            uint32_t both = cur_mask | s->old_client_mask;
            for (k = 0; k < 32; ++k) {
                int slot = (int)k;
                uint32_t bit = UINT32_C(1) << k;
                int in_cur = (cur_mask & bit) != 0;
                int in_old = (s->old_client_mask & bit) != 0;
                if (!(both & bit)) continue;
                if (in_cur && in_old && client_wire_equal(&cur_clients[slot], &s->old_clients[slot]))
                    continue;
                CODOL_WriteBits(&wire, 1, 1);                   /* another entry */
                if (slot == prev + 1) CODOL_WriteBits(&wire, 1, 1);
                else { CODOL_WriteBits(&wire, 0, 1); CODOL_WriteBits(&wire, (uint32_t)slot, 5); }
                prev = slot;
                if (!in_cur) {
                    CODOL_WriteBits(&wire, 1, 1);               /* removed */
                } else {
                    CODOL_WriteBits(&wire, 0, 1);               /* not removed */
                    if (!write_client_delta(&wire, &cur_clients[slot],
                                            in_old ? &s->old_clients[slot] : NULL))
                        FAIL("client %d delta entry", slot);
                }
            }
        }
    }
    CODOL_WriteBits(&wire, 0, 1);                           /* clients: end */
#ifdef CODOL_SERVER
    {
        static codol_glass_wire_piece_t glass[CODOL_GLASS_MAX_PIECES];
        unsigned glass_count = 0;
        if (CODOL_GlassWorldEnsureMap() && CODOL_GlassWorldCapture(glass, CODOL_GLASS_MAX_PIECES, &glass_count)) {
            const codol_glass_wire_piece_t *old_g =
                (s->delta_num && s->old_glass) ? (const codol_glass_wire_piece_t *)s->old_glass : NULL;
            size_t old_gn = old_g ? s->old_glass_count : 0;
            if (s->cur_glass_out && glass_count)
                memcpy(s->cur_glass_out, glass, (size_t)glass_count * sizeof(glass[0]));
            if (s->cur_glass_count_out) *s->cur_glass_count_out = glass_count;
            CODOL_WriteGlass(&wire, glass, glass_count, old_g, old_gn);
        } else {
            if (s->cur_glass_count_out) *s->cur_glass_count_out = 0;
            CODOL_WriteBits(&wire, 0, 1);
        }
    }
#else
    CODOL_WriteBits(&wire, 0, 1);
#endif
    CODOL_WriteByte(&wire, 5);                              /* 3.19 svc_EOF */
    if (wire.failed) FAIL("message buffer overflow or bad value after %u bytes", (unsigned)wire.size);
#if defined(CODOL_DEBUG_BUILD) && defined(CODOL_SERVER)
    if (msg->maxsize > 0 && wire.size * 100u >= (size_t)msg->maxsize * 85u) {
        CODOL_SPEC_VIOLATION(SPEC_WIRE,
            "3.19 snapshot size near limit: %u / %d bytes (%u%%), entities=%u",
            (unsigned)wire.size, msg->maxsize,
            (unsigned)((wire.size * 100u) / (size_t)msg->maxsize), (unsigned)s->nentities);
    }
    if (s->nentities >= 870u) {
        CODOL_SPEC_VIOLATION(SPEC_WIRE,
            "3.19 snapshot entity count near 1024 limit: %u entities", (unsigned)s->nentities);
    }
#endif
    msg->cursize = (int)wire.size;
    msg->bit = (int)wire.bit;
    return 1;
}
