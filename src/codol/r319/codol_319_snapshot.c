/* CoD Online 3.19.26.22 snapshot message. See codol_319_snapshot.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_snapshot.h"
#include "codol_player_arrays.h"
#include "codol_delta.h"
#include <stdio.h>
#include <string.h>
#ifdef CODOL_SERVER
#include "codol_glass_world.h"
#include "codol_glass_snapshot.h"
#include "qcommon_io.h"
#endif

static char snapshot_failure[256];
const char *CODOL_319SnapshotFailure(void) { return snapshot_failure; }
#define FAIL(...) do { snprintf(snapshot_failure, sizeof(snapshot_failure), __VA_ARGS__); \
                       msg->overflowed = qtrue; return 0; } while (0)

/* sub_671D80 after the field list: stats gate (a 17-bit mask in 3.19; not sent), clips (4-bit slot, 11-bit weapon,
 * 2047 = none, per hand a bit + 9-bit count), weapons (15 slots: present, index bit + 11-bit weapon, 5 record bits,
 * a 12-bit value 3.19 added, sent 0), reserves (4-bit slot, 11-bit weapon, 12-bit count), then 13 empty gates.
 * Weapon numbers are 3.19's (CODOL_QABuildPlayerArrays in the 3.19 build). */
/* record_values: the 12-bit value each weapon record carries at +8 (3.19 reader sub_671D80 -> record +8), or NULL */
static void write_inventory_values(codol_msg_t *w, const codol_player_array_updates_t *u, const uint16_t *record_values);
static void write_inventory(codol_msg_t *w, const codol_player_array_updates_t *u)
{
    write_inventory_values(w, u, NULL);
}
static void write_inventory_values(codol_msg_t *w, const codol_player_array_updates_t *u, const uint16_t *record_values)
{
    unsigned i, hand;
    if (!u) {
        for (i = 0; i < 4; ++i) CODOL_WriteBits(w, 0, 1);
        return;
    }
    CODOL_WriteBits(w, 0, 1);                               /* stats */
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

/* The 13 gates after the reserves (sub_671D80): 8 (stats blocks, objectives ...) empty, the 9th the HUD (archival
 * then current element list, sub_671B60 x2: hitmarkers, timers, splashes the scripts draw), then 4 empty lists.
 * The HUD is encoded from zero; a frame whose HUD the codecs cannot carry goes without it. */
static void write_tail_gates(codol_msg_t *w, const codol_qa_playerstate_t *ps, uint32_t server_time,
                             const float *center)
{
    static uint8_t scratch[32768];
    unsigned i;
    int hud = 0;
    for (i = 0; i < 8; ++i) CODOL_WriteBits(w, 0, 1);
    if (ps && ps->hud && center && (ps->hud->count[0] || ps->hud->count[1])) {
        /* 3.19 numbers the HUD types one higher from 4 on: its draw switch (sub_54B3F0, 0x562B97) takes 5 as the
         * image (sub_539740, material at +0x54), 6..11 as the timers, 12/13 as the clocks ("needle") and tests 14
         * for the waypoint. QA and C1 send 4 for the image, so the hitmarker and every icon went undrawn (2026-11-17) */
        static codol_hud_state_t merged;
        unsigned a, m;
        merged = *ps->hud;
        for (a = 0; a < 2; ++a)
            for (m = 0; m < merged.count[a] && m < CODOL_HUD_SLOTS; ++m)
                if (merged.elements[a][m].field[3] >= 4) ++merged.elements[a][m].field[3];
        {
        const codol_hud_state_t *hud_out = &merged;
        codol_msg_t trial;
        codol_delta_context_t ctx;
        memset(&ctx, 0, sizeof(ctx));
        ctx.server_time = server_time;
        CODOL_MsgWriteInit(&trial, scratch, sizeof(scratch));   /* CODOL_WriteHudElems writes the gate bit */
        hud = CODOL_SetDeltaPositionBase(&ctx, center) &&
              CODOL_WriteHudElems(&trial, NULL, hud_out, hud_bits_319, &ctx) && !trial.failed;
        if (hud) {
            memset(&ctx, 0, sizeof(ctx));
            ctx.server_time = server_time;
            hud = CODOL_SetDeltaPositionBase(&ctx, center) && CODOL_WriteHudElems(w, NULL, hud_out, hud_bits_319, &ctx);
        }
        }
    }
    if (!hud) CODOL_WriteBits(w, 0, 1);
    for (i = 0; i < 4; ++i) CODOL_WriteBits(w, 0, 1);
}

/* One client state against the all-zero baseline (the baseline frame carries no clients): struct-changed bit,
 * lastChanged (87 fields -> 7 bits), mode-1 gaps (zeros, then a one), each value: nonzero bit, then the low
 * (n & 7) bits and whole bytes; a float (width 0) as bit 1 + the whole word. */
static int write_client(codol_msg_t *w, const codol_qa_client_t *e)
{
    uint8_t fi[CODOL_319_CLIENT_FIELDS], fb[CODOL_319_CLIENT_FIELDS];
    uint32_t fv[CODOL_319_CLIENT_FIELDS];
    unsigned nf = 0, a, b, prev, i;
    if (e->abilities) {
        /* cgame 0x54BD92 / 0x54C236: entry +152..+172 (fields 2..7) -> ps+1424 masks, +176..+316 (fields 8..16, then
         * 60..86) -> ps+1448, 36 value slots in a row (sub_4E8020). Was 3+a / 66+..: every perk read one word off. */
        for (a = 0; a < CODOL_QA_ABILITY_MASKS; ++a)
            if (e->ability_masks[a]) { fi[nf] = (uint8_t)(2 + a); fb[nf] = 32; fv[nf++] = e->ability_masks[a]; }
        for (a = 0; a < CODOL_QA_ABILITY_VALUES; ++a) {
            uint32_t word;
            memcpy(&word, &e->ability_values[a], sizeof(word));
            if (!word) continue;
            fi[nf] = (uint8_t)(a < 9 ? 8 + a : 60 + (a - 9)); fb[nf] = 0; fv[nf++] = word;
        }
    }
    fi[nf] = CODOL_319_CF_TEAM; fb[nf] = 11; fv[nf++] = e->team;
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
        fi[nf] = 17; fb[nf] = 4; fv[nf++] = e->char_type ? e->char_type & 15u : 1u;
        fi[nf] = 18; fb[nf] = 1; fv[nf++] = gender >= 0 ? (uint32_t)gender : e->gender & 1u;
        fi[nf] = 19; fb[nf] = 1; fv[nf++] = e->skin & 1u;
        fi[nf] = 20; fb[nf] = 16; fv[nf++] = op & 0xFFFFu;
        for (w = 0; w < 12; ++w)
            if (mask[w]) { fi[nf] = (uint8_t)(21 + w); fb[nf] = 32; fv[nf++] = mask[w]; }
    }
    for (a = 1; a < nf; ++a)
        for (b = a; b > 0 && fi[b - 1] > fi[b]; --b) {
            uint8_t ti = fi[b], tb = fb[b]; uint32_t tv = fv[b];
            fi[b] = fi[b - 1]; fb[b] = fb[b - 1]; fv[b] = fv[b - 1];
            fi[b - 1] = ti; fb[b - 1] = tb; fv[b - 1] = tv;
        }
    CODOL_WriteBits(w, 1, 1);                               /* struct changed */
    CODOL_WriteBits(w, fi[nf - 1], 7);                      /* lastChanged */
    prev = (unsigned)-1;
    for (a = 0; a < nf; ++a) {
        for (i = 1; i < fi[a] - prev; ++i) CODOL_WriteBits(w, 0, 1);
        CODOL_WriteBits(w, 1, 1);
        prev = fi[a];
        CODOL_WriteBits(w, fv[a] ? 1u : 0u, 1);
        if (!fv[a]) continue;
        if (!fb[a]) {
            CODOL_WriteBits(w, 1, 1);
            CODOL_WriteLong(w, fv[a]);
        } else {
            unsigned low = fb[a] & 7u, shift;
            uint32_t v = fb[a] == 32 ? fv[a] : fv[a] & ((UINT32_C(1) << fb[a]) - 1u);
            if (low) CODOL_WriteBits(w, v & ((1u << low) - 1u), low);
            for (shift = low; shift < fb[a]; shift += 8) CODOL_WriteByte(w, (uint8_t)((v >> shift) & 0xFFu));
        }
    }
    return !w->failed;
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
        if (!CODOL_WriteQAPlayerStateFields(&wire, s->ps)) FAIL("player state fields could not be encoded");
    } else {
        CODOL_WriteBits(&wire, 0, 1);                       /* deltaPlayerState */
        CODOL_WriteBits(&wire, 0, 1);                       /* predicted */
        CODOL_WriteBits(&wire, 0, 8);                       /* changed field count (246 fields) */
    }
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
    write_tail_gates(&wire, s->ps, s->server_time, s->center);
    CODOL_WriteBits(&wire, 0, 1);                           /* actor animation commands absent */
    CODOL_WriteBits(&wire, 0, 1);                           /* actors: end */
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
    if (!s->delta_num) {
        int prev = -1;
        size_t k;
        if ((s->nclients && !s->clients) || s->nclients > CODOL_QA_MAX_CLIENTS) FAIL("client entries: %u", (unsigned)s->nclients);
        for (k = 0; k < s->nclients; ++k) {
            int slot = s->clients[k].slot;
            if (slot < 0 || slot > 31 || slot <= prev) FAIL("client entry slot %d after %d", slot, prev);
            CODOL_WriteBits(&wire, 1, 1);                   /* another entry */
            if (slot == prev + 1) CODOL_WriteBits(&wire, 1, 1);
            else { CODOL_WriteBits(&wire, 0, 1); CODOL_WriteBits(&wire, (uint32_t)slot, 5); }
            prev = slot;
            CODOL_WriteBits(&wire, 0, 1);                   /* not removed */
            if (!write_client(&wire, &s->clients[k])) FAIL("client %d entry", slot);
        }
    }
    CODOL_WriteBits(&wire, 0, 1);                           /* clients: end */
#ifdef CODOL_SERVER
    {
        static codol_glass_wire_piece_t glass[CODOL_GLASS_MAX_PIECES];
        unsigned glass_count = 0;
        if (CODOL_GlassWorldEnsureMap() && CODOL_GlassWorldCapture(glass, CODOL_GLASS_MAX_PIECES, &glass_count))
            CODOL_WriteGlass(&wire, glass, glass_count, NULL, 0);
        else
            CODOL_WriteBits(&wire, 0, 1);
    }
#else
    CODOL_WriteBits(&wire, 0, 1);
#endif
    CODOL_WriteByte(&wire, 5);                              /* 3.19 svc_EOF */
    if (wire.failed) FAIL("message buffer overflow or bad value after %u bytes", (unsigned)wire.size);
    msg->cursize = (int)wire.size;
    msg->bit = (int)wire.bit;
    return 1;
}
