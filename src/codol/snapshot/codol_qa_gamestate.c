/* SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_qa_gamestate.h"
#include "codol_319_csmap.h"
#include "v461_ncs.h"
#include "codol_player_arrays.h"
#include <ctype.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "codol_319_csmap.h"
#ifdef CODOL_SERVER
#include "cvar.h"
#include "codol_crypto.h"
#include "codol_qa_csmap.h"
#include "qcommon_io.h"
#include "codol_glass_world.h"
#include "codol_glass_snapshot.h"
int CODOL_QAGamestateProbeEnabled(void)
{
    const cvar_t *flag = Cvar_FindVar("codol_qaGamestateProbe");
    if (!CODOL_DtlsQa()) return 0;
    return !flag || flag->boolean;
}

int CODOL_QASnapshotProbeEnabled(void)
{
    const cvar_t *flag = Cvar_FindVar("codol_qaSnapshotProbe");
    return CODOL_QAGamestateProbeEnabled() && (!flag || flag->boolean);
}
#endif

int CODOL_WriteQAKeepaliveMessage(msg_t *msg, uint32_t reliable_ack)
{
    unsigned i;
    if (!msg) return 0;
    if (msg->overflowed || !msg->data || msg->splitData || msg->cursize ||
        msg->bit || msg->maxsize < 5) {
        msg->overflowed = qtrue;
        return 0;
    }
    for (i = 0; i < 4; ++i) msg->data[i] = (byte)(reliable_ack >> (8 * i));
    msg->data[4] = 6;
    msg->cursize = 5;
    msg->bit = 40;
    return 1;
}

int CODOL_WriteQAEmptySnapshotMessage(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags)
{
    return CODOL_WriteQASnapshotMessage(msg, reliable_ack, server_time, snap_flags, 0);
}

int CODOL_WriteQASnapshotMessage(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, int with_client0)
{
    return CODOL_WriteQASnapshotMessageEx(msg, reliable_ack, server_time, snap_flags,
                                          with_client0, NULL, 0);
}

static char *qa_dup(const char *text)
{
    size_t n = strlen(text) + 1;
    char *copy = (char *)malloc(n);
    if (copy) memcpy(copy, text, n);
    return copy;
}

void CODOL_QAReleaseConfigstringBank(char **values, size_t capacity)
{
    size_t i;
    if (!values) return;
    for (i = 0; i < capacity; ++i) { free(values[i]); values[i] = NULL; }
}

int CODOL_QALoadConfigstringBank(const char *path, char **values, size_t capacity,
                                 const uint8_t *types, size_t typecount)
{
    FILE *file;
    char line[1400];
    unsigned lineno = 0;
    if (!path || !*path || !values || !capacity) return -1;
    file = fopen(path, "rb");
    if (!file) return -1;
    while (fgets(line, (int)sizeof(line), file)) {
        char *tab, *end, *text;
        unsigned long index;
        size_t len;
        ++lineno;
        tab = strchr(line, '\t');
        if (!tab || tab == line) goto bad;
        *tab = 0;
        text = tab + 1;
        len = strlen(text);
        while (len && (text[len - 1] == '\n' || text[len - 1] == '\r')) text[--len] = 0;
        if (!len || len + 1 > CODOL_CONFIGSTRING_VALUE_CHARS) goto bad;
        errno = 0;
        index = strtoul(line, &end, 10);
        if (errno || *end || index >= capacity || index >= typecount) goto bad;
        /* QA CL_ParseConfigStrings rejects a plain string in a typed slot. */
        if (types[index] < 21 && types[index] != 19) goto bad;
        if (values[index]) goto bad;
        values[index] = qa_dup(text);
        if (!values[index]) goto bad;
    }
    if (ferror(file)) goto bad;
    fclose(file);
    return 0;
bad:
    fclose(file);
    CODOL_QAReleaseConfigstringBank(values, capacity);
    (void)lineno;
    return -1;
}

#ifdef CODOL_SERVER
static char *bank_values[CODOL_QA_MAX_CONFIGSTRINGS];
const char *CODOL_QAConfigstringsPath(void)
{
    const cvar_t *flag = Cvar_FindVar("codol_qaConfigstringsPath");
    return flag && flag->string && *flag->string ? flag->string : NULL;
}
static int bank_set(char **slot, const char *text)
{
    char *copy = NULL;
    if (text) {
        copy = qa_dup(text);
        if (!copy) return 0;
    }
    free(*slot);
    *slot = copy;
    return 1;
}
#endif

static int emit_command(char (*out)[CODOL_QA_BINCMD_TEXT_MAX], size_t max, size_t n,
                        const uint8_t *payload, size_t len)
{
    static const char digits[] = "0123456789abcdef";
    size_t i;
    if (n >= max) return 0;
    out[n][0] = 1;
    for (i = 0; i < len; ++i) {
        out[n][1 + 2 * i] = digits[payload[i] >> 4];
        out[n][2 + 2 * i] = digits[payload[i] & 15];
    }
    out[n][1 + 2 * len] = 0;
    return 1;
}

int CODOL_QAPlayerDataCommands(const uint8_t *blob, size_t size,
    char (*out)[CODOL_QA_BINCMD_TEXT_MAX], size_t max, size_t *count)
{
    uint8_t payload[CODOL_QA_BINCMD_PAYLOAD_MAX];
    size_t plen = 1, n = 0, pos = 0, limit = size < CODOL_QA_PLAYERDATA_LIMIT ?
        size : CODOL_QA_PLAYERDATA_LIMIT;
    if (!blob || !out || !count) return 0;
    payload[0] = 'J';
    while (pos < limit) {
        size_t start, end, scan, len, i;
        if (!blob[pos]) { ++pos; continue; }
        start = pos;
        end = pos + 1;
        for (;;) {   /* swallow short zero gaps: a new patch costs 5 bytes of header */
            scan = end;
            while (scan < limit && !blob[scan] && scan - end < 6) ++scan;
            if (scan < limit && blob[scan] && scan + 1 - start <= 255) { end = scan + 1; continue; }
            break;
        }
        len = end - start;
        if (plen + 5 + len > CODOL_QA_BINCMD_PAYLOAD_MAX) {
            if (!emit_command(out, max, n++, payload, plen)) return 0;
            plen = 1;
        }
        for (i = 0; i < 4; ++i) payload[plen++] = (uint8_t)(start >> (8 * i));
        payload[plen++] = (uint8_t)len;
        for (i = 0; i < len; ++i) payload[plen++] = blob[start + i];
        pos = end;
    }
    if (plen > 1 && !emit_command(out, max, n++, payload, plen)) return 0;
    *count = n;
    return 1;
}

/* QA mp/playerdata.def byte offsets (offset table entries 63, 65 + 26 * row + field, 559 + n) */
#define QA_PD_SCORELIMIT 63
#define QA_PD_TEAMSCORES 9778          /* aarTeamScores[0]; [1], [2] are the two teams */
#define QA_PD_SCOREBOARD 67            /* aarScoreboard[0].assists, the row's first byte */
#define QA_PD_SCOREBOARD_STRIDE 198
#define QA_PD_SCOREBOARD_ROWS 19

static int append_int_patch(char (*out)[CODOL_QA_BINCMD_TEXT_MAX], size_t max, size_t *n,
                            uint8_t *payload, size_t *plen, uint32_t offset, int value)
{
    size_t i;
    if (*plen + 9 > CODOL_QA_BINCMD_PAYLOAD_MAX) {
        if (!emit_command(out, max, (*n)++, payload, *plen)) return 0;
        *plen = 1;
    }
    for (i = 0; i < 4; ++i) payload[(*plen)++] = (uint8_t)(offset >> (8 * i));
    payload[(*plen)++] = 4;
    for (i = 0; i < 4; ++i) payload[(*plen)++] = (uint8_t)((uint32_t)value >> (8 * i));
    return 1;
}

int CODOL_QAScoreboardCommands(const codol_qa_score_row_t *rows, size_t nrows,
    int team1, int team2, int scorelimit,
    char (*out)[CODOL_QA_BINCMD_TEXT_MAX], size_t max, size_t *count)
{
    /* field offsets inside an aarScoreboard entry */
    static const uint32_t field[8] = { 177, 168, 70, 91, 0, 82, 164, 185 };
    uint8_t payload[CODOL_QA_BINCMD_PAYLOAD_MAX];
    size_t plen = 1, n = 0, r;
    if ((nrows && !rows) || !out || !count) return 0;
    payload[0] = 'J';
    if (!append_int_patch(out, max, &n, payload, &plen, QA_PD_SCORELIMIT, scorelimit) ||
        !append_int_patch(out, max, &n, payload, &plen, QA_PD_TEAMSCORES + 4, team1) ||
        !append_int_patch(out, max, &n, payload, &plen, QA_PD_TEAMSCORES + 8, team2))
        return 0;
    for (r = 0; r < nrows; ++r) {
        const int value[8] = { rows[r].score, rows[r].ping, rows[r].deaths, rows[r].kills,
                               rows[r].assists, rows[r].headshots, rows[r].objectives, rows[r].skill };
        uint32_t base;
        unsigned f;
        if (rows[r].slot < 0 || rows[r].slot >= QA_PD_SCOREBOARD_ROWS) continue;
        base = QA_PD_SCOREBOARD + QA_PD_SCOREBOARD_STRIDE * (uint32_t)rows[r].slot;
        for (f = 0; f < 8; ++f)
            if (!append_int_patch(out, max, &n, payload, &plen, base + field[f], value[f])) return 0;
    }
    if (plen > 1 && !emit_command(out, max, n++, payload, plen)) return 0;
    *count = n;
    return 1;
}

size_t CODOL_QADecodeBinaryCommand(const char *text, uint8_t *out, size_t cap)
{
    size_t n = 0;
    if (!text || !out || text[0] != 1) return 0;
    for (text++; text[0] && text[1]; text += 2, ++n) {
        unsigned hi, lo;
        hi = (unsigned char)text[0]; lo = (unsigned char)text[1];
        hi = hi >= 'a' ? hi - 'a' + 10 : hi - '0';
        lo = lo >= 'a' ? lo - 'a' + 10 : lo - '0';
        if (hi > 15 || lo > 15 || n >= cap) return 0;
        out[n] = (uint8_t)(hi << 4 | lo);
    }
    return *text ? 0 : n;
}

static int qa_snapshot_body(msg_t *msg, uint32_t reliable_ack, uint32_t server_time,
    uint8_t snap_flags, int client_mode, const codol_qa_client_t *clients,
    size_t nclients, const float map_center[3], const codol_qa_entity_t *entities,
    size_t nentities, const codol_qa_bincmd_t *cmds, size_t ncmds,
    const codol_qa_playerstate_t *ps);

int CODOL_WriteQASnapshotMessageEx(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, int with_client0,
    const codol_qa_bincmd_t *cmds, size_t ncmds)
{
    return qa_snapshot_body(msg, reliable_ack, server_time, snap_flags,
                            with_client0 ? 1 : 0, NULL, 0, NULL, NULL, 0, cmds, ncmds, NULL);
}

/* QA hudelem table (MSG_ReadDeltaHudElems 0x5A4010 -> 0xC56AC0): C1's field order and offsets,
 * with field 4 (material, +0x4c) 10 bits instead of 8 and field 14 (flags, +0xa4) 18 instead of 10.
 * Colours (0, 12, 27) use QA's colour codec; x/y/z (2, 1, 8: -92/-91/-90) are read like entity
 * origins, a 16-bit xor around the map center (sub_5A2320/sub_5A23D0), so they need that base. */
static const int qa_hud_bits[CODOL_HUD_FIELDS] = {
    CODOL_QA_COLOR_CODEC,-91,-92,4,10,10,10,11,-90,0,-97,8,CODOL_QA_COLOR_CODEC,16,18,4,-86,-97,16,-86,4,
    0,10,-97,16,10,10,CODOL_QA_COLOR_CODEC,-97,5,12,-65,-65,10,-97,-97,16,-99,-99,8,4,32
};

/* Gates after the reserve list: blocks A-D, objectives, HUD elements, lists L1-L4. The HUD is
 * encoded against the zero base of a full snapshot; a value the codecs cannot carry drops the
 * whole HUD for this frame (empty gate) instead of failing the snapshot. */
static void qa_write_tail_gates(codol_msg_t *w, const codol_qa_playerstate_t *ps, uint32_t server_time,
                                const float center[3])
{
    static uint8_t scratch[32768];
    unsigned i;
    int hud = 0;
    for (i = 0; i < 5; ++i) CODOL_WriteBits(w, 0, 1);
    if (ps && ps->hud && center && (ps->hud->count[0] || ps->hud->count[1])) {
        codol_msg_t trial;
        codol_delta_context_t ctx;
        memset(&ctx, 0, sizeof(ctx));
        ctx.server_time = server_time;
        CODOL_MsgWriteInit(&trial, scratch, sizeof(scratch));
        hud = CODOL_SetDeltaPositionBase(&ctx, center) &&
              CODOL_WriteHudElems(&trial, NULL, ps->hud, qa_hud_bits, &ctx) && !trial.failed;
        if (hud) {
            memset(&ctx, 0, sizeof(ctx));
            ctx.server_time = server_time;
            hud = CODOL_SetDeltaPositionBase(&ctx, center) &&
                  CODOL_WriteHudElems(w, NULL, ps->hud, qa_hud_bits, &ctx);
        }
    }
    if (!hud) CODOL_WriteBits(w, 0, 1);
    for (i = 0; i < 4; ++i) CODOL_WriteBits(w, 0, 1);
}

/* A delta snapshot, set by CODOL_WriteQASnapshotMessageSceneDelta around one qa_snapshot_body call: deltaNum is
 * written instead of 0, the entity list is the difference from `old` (the list the client holds from the snapshot
 * `num` messages back) and no client entry is written (the caller checked they are the base's, and unmentioned
 * entries are carried over). The player state, its arrays and the HUD keep their from-zero forms: CL_ParseSnapshot
 * (0x46D170) reads a bit for the player state's base, and 0 is "from zero" in a delta snapshot too. */
static struct { uint8_t num; const codol_qa_entity_t *old; size_t old_n; unsigned counts[4]; } qa_delta;

/* Why the last QA snapshot was not written, for the server's log; empty after a success. */
static char qa_snapshot_failure[256];
const char *CODOL_QASnapshotFailure(void) { return qa_snapshot_failure; }
#define QA_SNAPSHOT_FAIL(...) do { snprintf(qa_snapshot_failure, sizeof(qa_snapshot_failure), __VA_ARGS__);                                    msg->overflowed = qtrue; return 0; } while (0)

/* client_mode: 0 = no client entry, 1 = zero/unchanged entry (probe),
 *              2 = entry carrying the client's team (QA client field 23). */
static int qa_snapshot_body(msg_t *msg, uint32_t reliable_ack, uint32_t server_time,
    uint8_t snap_flags, int client_mode, const codol_qa_client_t *clients,
    size_t nclients, const float map_center[3], const codol_qa_entity_t *entities,
    size_t nentities, const codol_qa_bincmd_t *cmds, size_t ncmds,
    const codol_qa_playerstate_t *ps)
{
    codol_msg_t wire;
    unsigned i;
    size_t c;
    if (!msg) return 0;
    if (msg->overflowed || !msg->data || msg->splitData || msg->cursize ||
        msg->bit || msg->maxsize < 64) {
        msg->overflowed = qtrue;
        return 0;
    }
    qa_snapshot_failure[0] = 0;
    CODOL_MsgWriteInit(&wire, msg->data, (size_t)msg->maxsize);
    CODOL_WriteLong(&wire, reliable_ack);
    for (c = 0; cmds && c < ncmds; ++c) {
        if (cmds[c].text) {
            CODOL_WriteByte(&wire, 1);      /* svc_serverCommand */
            CODOL_WriteLong(&wire, cmds[c].seq);
            CODOL_WriteData(&wire, (const uint8_t *)cmds[c].text, strlen(cmds[c].text) + 1);
            continue;
        }
        if (cmds[c].len > CODOL_QA_BINCMD_PAYLOAD_MAX) { msg->overflowed = qtrue; return 0; }
        CODOL_WriteByte(&wire, 2);          /* svc_binaryServerCommand */
        CODOL_WriteLong(&wire, cmds[c].seq);
        CODOL_WriteShort(&wire, cmds[c].len);
        CODOL_WriteData(&wire, cmds[c].data, cmds[c].len);
    }
    CODOL_WriteByte(&wire, 0);              /* svc_snapshot */
    CODOL_WriteLong(&wire, server_time);
    {
        /* CoD Online 3.19.26.22, first cut: CL_ParseSnapshot sub_471E90 has QA's shape (serverTime, deltaNum,
         * snapFlags, player state sub_671D80, actor commands sub_471D80, actors sub_471980, entities sub_471010,
         * clients sub_471560, glass sub_4475F0). Written here: always a full snapshot, the player state (QA fields
         * renumbered for 3.19 in CODOL_WriteQAPlayerStateFields), its 17 trailing section gates all empty (QA has
         * 14: stats with a 17-bit mask, clips, weapons, reserves, three more lists, HUD and four new lists), no
         * actors, no entities (3.19's entity tables are 24 x 63 against QA's 23 x 61), one client entry with no
         * changed field (3.19's client table is reordered, 87 fields), no glass, and 3.19's end of message 5. */
        CODOL_WriteByte(&wire, 0);          /* deltaNum: full */
        /* A full snapshot with flag 8 becomes the baseline (sub_471E90 stores it at 0xC89A490); one without it is
         * read against that baseline. The server's own flags already put 8 on the baseline frame only
         * (SV_QASnapFlags). Setting 8 on every snapshot (2026-11-16) left the 3.19 view black while the player
         * could move: suspected a per-snapshot reset in cgame. */
        CODOL_WriteByte(&wire, snap_flags);
        if (ps) {
            if (!CODOL_WriteQAPlayerStateFields(&wire, ps))
                QA_SNAPSHOT_FAIL("3.19 playerstate fields could not be encoded");
        } else {
            CODOL_WriteBits(&wire, 0, 1);   /* deltaPlayerState */
            CODOL_WriteBits(&wire, 0, 1);   /* predicted */
            CODOL_WriteBits(&wire, 0, 8);   /* changed field count (246 fields -> 8 bits) */
        }
        if (ps && ps->arrays) {
            /* the inventory (sub_671D80 after the fields): stats gate (17-bit mask in 3.19; not sent), clips
             * (4-bit slot, 11-bit weapon, 2047 = none, per hand a bit + 9-bit count), weapons (15 slots: present,
             * index bit + 11-bit weapon, 5 record bits, a new 12-bit value sent as 0), reserves (4-bit slot,
             * 11-bit weapon, 12-bit count): QA's sections with 3.19's widths; weapon numbers are 3.19's
             * (CODOL_QABuildPlayerArrays in 3.19 mode). The other 13 gates stay empty. */
            const codol_player_array_updates_t *u = ps->arrays;
            unsigned hand, any = 0;
            CODOL_WriteBits(&wire, 0, 1);                       /* stats */
            for (i = 0; i < 16; ++i) if (u->clip_mask & (1u << i)) {
                CODOL_WriteBits(&wire, 1, 1);
                CODOL_WriteBits(&wire, i, 4);
                CODOL_WriteBits(&wire, u->clip_index[i] < 0 ? 2047u : (uint32_t)u->clip_index[i] & 2047u, 11);
                for (hand = 0; hand < 2; ++hand) {
                    int present = !!(u->clip_presence[i] & (1u << hand));
                    CODOL_WriteBits(&wire, present, 1);
                    if (present) CODOL_WriteBits(&wire, u->clip_ammo[i][hand] & 511u, 9);
                }
                any = 1;
            }
            CODOL_WriteBits(&wire, 0, 1);                       /* clips: end (or none) */
            (void)any;
            CODOL_WriteBits(&wire, !!u->weapons_mask, 1);
            if (u->weapons_mask) for (i = 0; i < 15; ++i) {
                int present = !!(u->weapons_mask & (1u << i));
                CODOL_WriteBits(&wire, present, 1);
                if (!present) continue;
                present = !!(u->weapon_index_mask & (1u << i));
                CODOL_WriteBits(&wire, present, 1);
                if (present) CODOL_WriteBits(&wire, u->weapon_index[i] & 2047u, 11);
                CODOL_WriteBits(&wire, u->weapon_flags[i] & 31u, 5);
                CODOL_WriteBits(&wire, 0, 12);
            }
            for (i = 0; i < 16; ++i) if (u->reserve_mask & (1u << i)) {
                CODOL_WriteBits(&wire, 1, 1);
                CODOL_WriteBits(&wire, i, 4);
                CODOL_WriteBits(&wire, u->reserve_type[i] & 2047u, 11);
                CODOL_WriteBits(&wire, u->reserve_ammo[i] & 4095u, 12);
            }
            CODOL_WriteBits(&wire, 0, 1);                       /* reserves: end (or none) */
            for (i = 0; i < 13; ++i) CODOL_WriteBits(&wire, 0, 1);
        } else {
            for (i = 0; i < 17; ++i) CODOL_WriteBits(&wire, 0, 1);
        }
        CODOL_WriteBits(&wire, 0, 1);       /* actor animation commands absent */
        CODOL_WriteBits(&wire, 0, 1);       /* actors: list end */
        CODOL_WriteBits(&wire, 0, 1);       /* entity number: not previous + 1 */
        CODOL_WriteBits(&wire, 1, 1);       /*   absolute number */
        CODOL_WriteBits(&wire, 2047, 11);   /*   2047 = end of entities */
        if (client_mode && (client_mode == 1 || (clients && nclients))) {
            int slot = client_mode == 2 ? clients[0].slot : 0;
            if (slot < 0 || slot > 31) QA_SNAPSHOT_FAIL("3.19 client entry slot %d", slot);
            CODOL_WriteBits(&wire, 1, 1);   /* clients: another entry */
            if (slot == 0) {
                CODOL_WriteBits(&wire, 1, 1);   /* index = previous + 1 */
            } else {
                CODOL_WriteBits(&wire, 0, 1);
                CODOL_WriteBits(&wire, (uint32_t)slot, 5);
            }
            CODOL_WriteBits(&wire, 0, 1);   /*   not removed */
            if (0 && client_mode == 2 && clients[0].appearance && clients[0].char_type) { /* worse on 3.19 (2026-11-16): off */
                /* 3.19 client fields (table 0xDA8078, 87): 17 character type (+336, 4 bits), 18 gender (+340, 1),
                 * 19 skin (+344, 1; QA's is 2 bits). The 3.19 character items are twelve 32-bit item ids
                 * (fields 21..32, +76..+120), not QA's 21 packed look fields, and are not sent yet: with none
                 * the client drew a jacket without hands. Same encoding as QA's entries (lastChanged in 7 bits,
                 * unary field gaps, a nonzero bit, then the value's low bits and whole bytes). */
                static const uint8_t index[3] = {17, 18, 19}, bits[3] = {4, 1, 1};
                uint32_t value[3];
                unsigned a, prev = (unsigned)-1, k;
                value[0] = clients[0].char_type & 15u;
                value[1] = clients[0].gender & 1u;
                value[2] = clients[0].skin & 1u;
                CODOL_WriteBits(&wire, 1, 1);           /*   struct changed */
                CODOL_WriteBits(&wire, index[2], 7);    /*   lastChanged */
                for (a = 0; a < 3; ++a) {
                    for (k = 1; k < index[a] - prev; ++k) CODOL_WriteBits(&wire, 0, 1);
                    CODOL_WriteBits(&wire, 1, 1);
                    prev = index[a];
                    CODOL_WriteBits(&wire, value[a] ? 1u : 0u, 1);
                    if (value[a]) CODOL_WriteBits(&wire, value[a], bits[a]);
                }
            } else {
                CODOL_WriteBits(&wire, 0, 1);   /*   struct unchanged */
            }
        }
        CODOL_WriteBits(&wire, 0, 1);       /* clients: list end */
        CODOL_WriteBits(&wire, 0, 1);       /* glass absent */
        CODOL_WriteByte(&wire, 5);          /* 3.19 end of message */
        if (wire.failed)
            QA_SNAPSHOT_FAIL("3.19 message buffer overflow or bad value after %u bytes", (unsigned)wire.size);
        msg->cursize = (int)wire.size;
        msg->bit = (int)wire.bit;
        return 1;
    }
    CODOL_WriteByte(&wire, qa_delta.num);   /* deltaNum: 0 = full snapshot */
    CODOL_QADeltaTraceLine("S %u d%u f%u n%u old%u\n", (unsigned)server_time, (unsigned)qa_delta.num,
                           (unsigned)snap_flags, (unsigned)nentities, (unsigned)qa_delta.old_n);
    CODOL_WriteByte(&wire, snap_flags);
    if (ps) {
        if (!CODOL_WriteQAPlayerStateFields(&wire, ps))
            QA_SNAPSHOT_FAIL("playerstate fields could not be encoded");
    } else {
        CODOL_WriteBits(&wire, 0, 1);       /* deltaPlayerState */
        CODOL_WriteBits(&wire, 0, 1);       /* predicted */
        CODOL_WriteBits(&wire, 0, 8);       /* changed field count (235 fields -> 8 bits) */
    }
    if (ps && ps->arrays) {
        /* stats, clips, equipped weapons, reserves: the same bit layout C1 reads
         * (codol_player_arrays.c CODOL_WritePlayerArrays sections 1-4), with QA ids/keys */
        const codol_player_array_updates_t *u = ps->arrays;
        unsigned hand;
        if (u->stats_mask > 15 || u->weapons_mask > 0x7fff || u->weapon_index_mask > 0x7fff)
            QA_SNAPSHOT_FAIL("inventory masks out of range (stats %u weapons 0x%x index 0x%x)",
                             u->stats_mask, u->weapons_mask, u->weapon_index_mask);
        CODOL_WriteBits(&wire, !!u->stats_mask, 1);
        if (u->stats_mask) {
            CODOL_WriteBits(&wire, u->stats_mask, 4);
            for (i = 0; i < 4; ++i) if (u->stats_mask & (1u << i)) {
                if (i < 3) CODOL_WriteShort(&wire, (uint32_t)(uint16_t)(int16_t)u->stats[i]);
                else CODOL_WriteByte(&wire, (uint32_t)(uint8_t)u->stats[i]);
            }
        }
        for (i = 0; i < 16; ++i) if (u->clip_mask & (1u << i)) {
            CODOL_WriteBits(&wire, 1, 1); CODOL_WriteBits(&wire, i, 4);
            CODOL_WriteBits(&wire, u->clip_index[i] < 0 ? 1023 : (uint32_t)u->clip_index[i], 10);
            for (hand = 0; hand < 2; ++hand) {
                int present = !!(u->clip_presence[i] & (1u << hand));
                CODOL_WriteBits(&wire, present, 1);
                if (present) CODOL_WriteBits(&wire, u->clip_ammo[i][hand] & 511u, 9);
            }
        }
        CODOL_WriteBits(&wire, 0, 1);
        CODOL_WriteBits(&wire, !!u->weapons_mask, 1);
        if (u->weapons_mask) for (i = 0; i < 15; ++i) {
            int present = !!(u->weapons_mask & (1u << i));
            CODOL_WriteBits(&wire, present, 1);
            if (!present) continue;
            present = !!(u->weapon_index_mask & (1u << i));
            CODOL_WriteBits(&wire, present, 1);
            if (present) CODOL_WriteBits(&wire, u->weapon_index[i] & 1023u, 10);
            CODOL_WriteBits(&wire, u->weapon_flags[i] & 31u, 5);
        }
        for (i = 0; i < 16; ++i) if (u->reserve_mask & (1u << i)) {
            CODOL_WriteBits(&wire, 1, 1); CODOL_WriteBits(&wire, i, 4);
            CODOL_WriteBits(&wire, u->reserve_type[i] & 1023u, 10);
            CODOL_WriteBits(&wire, u->reserve_ammo[i] & 2047u, 11);
        }
        CODOL_WriteBits(&wire, 0, 1);
        qa_write_tail_gates(&wire, ps, server_time, map_center);
    } else {
    /* stats section: gate, 4-bit mask, i16 for mask bits 0-2, u8 for bit 3 */
    if (ps && (ps->stats_mask & 15u)) {
        CODOL_WriteBits(&wire, 1, 1);
        CODOL_WriteBits(&wire, ps->stats_mask & 15u, 4);
        for (i = 0; i < 3; ++i)
            if (ps->stats_mask & (1u << i))
                CODOL_WriteShort(&wire, (uint32_t)(uint16_t)(int16_t)ps->stats[i]);
        if (ps->stats_mask & 8u)
            CODOL_WriteByte(&wire, (uint32_t)(uint8_t)ps->stats[3]);
    } else {
        CODOL_WriteBits(&wire, 0, 1);
    }
    /* gates, all empty: ammo, weapon state, clip list */
    for (i = 0; i < 3; ++i) CODOL_WriteBits(&wire, 0, 1);
    qa_write_tail_gates(&wire, ps, server_time, map_center);
    }
    CODOL_WriteBits(&wire, 0, 1);           /* actor animation commands absent */
    CODOL_WriteBits(&wire, 0, 1);           /* actors: list end */
    if (qa_delta.num) {
        if (!map_center || !CODOL_WriteQAEntitiesDelta(&wire, map_center, entities, nentities,
                                                       qa_delta.old, qa_delta.old_n, qa_delta.counts))
            QA_SNAPSHOT_FAIL("delta entity list (%u entities against %u)", (unsigned)nentities, (unsigned)qa_delta.old_n);
    } else if (nentities && map_center) {
        if (!CODOL_WriteQAEntities(&wire, map_center, entities, nentities))
            QA_SNAPSHOT_FAIL("entity list (%u entities): %s", (unsigned)nentities,
                             CODOL_QAEntitiesFailure()[0] ? CODOL_QAEntitiesFailure() : "order, type or size");
    } else if (nentities) {
        QA_SNAPSHOT_FAIL("%u entities but no map centre", (unsigned)nentities);
    } else {
        CODOL_WriteBits(&wire, 0, 1);       /* entity number: not previous + 1 */
        CODOL_WriteBits(&wire, 1, 1);       /*   absolute number */
        CODOL_WriteBits(&wire, 2047, 11);   /*   2047 = end of entities */
    }
    if (qa_delta.num) {
        /* delta: the base's client entries are carried over */
    } else if (client_mode == 1) {
        CODOL_WriteBits(&wire, 1, 1);       /* clients: another entry */
        CODOL_WriteBits(&wire, 1, 1);       /*   index = previous + 1 (= 0) */
        CODOL_WriteBits(&wire, 0, 1);       /*   not removed */
        CODOL_WriteBits(&wire, 0, 1);       /*   struct unchanged: all-zero baseline */
    } else if (client_mode == 2) {
        /* QA client field 23 = offset 4, width 3. The 1.1.1.13 clientState_t
         * places `team` at offset 4 right after clientIndex, and the 2.6.9.7
         * capture showed the same field carrying the player's team.
         * Entries are emitted in ascending slot order; a repeated or descending
         * slot is a caller error and fails the message closed. An empty list is the
         * baseline frame's (snap flag 0x08): see SV_QASnapFlags. */
        int prev = -1;
        size_t k;
        if ((nclients && !clients) || nclients > CODOL_QA_MAX_CLIENTS)
            QA_SNAPSHOT_FAIL("client entries: %u", (unsigned)nclients);
        for (k = 0; k < nclients; ++k) {
            int slot = clients[k].slot;
            if (slot < 0 || slot > 31 || slot <= prev)
                QA_SNAPSHOT_FAIL("client entry slot %d after %d", slot, prev);
            CODOL_WriteBits(&wire, 1, 1);   /* clients: another entry */
            if (slot == prev + 1) {
                CODOL_WriteBits(&wire, 1, 1);   /* index = previous + 1 */
            } else {
                CODOL_WriteBits(&wire, 0, 1);
                CODOL_WriteBits(&wire, (uint32_t)slot, 5);
            }
            prev = slot;
            CODOL_WriteBits(&wire, 0, 1);   /* not removed */
            CODOL_WriteBits(&wire, 1, 1);   /* struct changed */
            {
                /* Changed fields in ascending client-field index: lastChanged (7 bits), then
                 * per field a unary gap (mode 1: zeros then a one) and the value (nonzero bit,
                 * then the field's width). Field 23 = team (offset 4, 3 bits) always. */
                static const uint8_t look_index[21] = {20,21,22,27,31,32,33,34,35,36,43,44,45,46,47,48,49,50,51,52,53};
                static const uint8_t look_bits[21] = {10,10,10,10,10,10,10,6,6,6,6,6,6,10,10,10,10,6,6,6,6};
                uint8_t fi[80], fb[80];
                uint32_t fv[80];
                unsigned nf = 0, a, b, field_prev;
                const codol_qa_client_t *e = &clients[k];
                if (e->abilities) {
                    /* masks: fields 2..6, 32 bits; values: fields 7..15 then 55..75, floats
                     * (width 0, written below as a full word). Zero words are left out. */
                    for (a = 0; a < CODOL_QA_ABILITY_MASKS_QA; ++a)
                        if (e->ability_masks[a]) { fi[nf] = (uint8_t)(2 + a); fb[nf] = 32; fv[nf++] = e->ability_masks[a]; }
                    for (a = 0; a < CODOL_QA_ABILITY_VALUES_QA; ++a) {
                        uint32_t word;
                        memcpy(&word, &e->ability_values[a], sizeof(word));
                        if (!word) continue;
                        fi[nf] = (uint8_t)(a < 9 ? 7 + a : 55 + (a - 9)); fb[nf] = 0; fv[nf++] = word;
                    }
                }
                if (e->appearance) {
                    fi[nf] = 16; fb[nf] = 4; fv[nf++] = e->char_type & 15u;
                    if (e->gender) { fi[nf] = 18; fb[nf] = 1; fv[nf++] = e->gender & 1u; }
                    if (e->skin) { fi[nf] = 19; fb[nf] = 2; fv[nf++] = e->skin & 3u; }
                    for (a = 0; a < 21; ++a)
                        if (e->look[a]) { fi[nf] = look_index[a]; fb[nf] = look_bits[a];
                                          fv[nf++] = e->look[a] & ((1u << look_bits[a]) - 1u); }
                }
                fi[nf] = 23; fb[nf] = 3; fv[nf++] = e->team & 7u;
                for (a = 1; a < nf; ++a)            /* insertion sort by field index */
                    for (b = a; b > 0 && fi[b - 1] > fi[b]; --b) {
                        uint8_t ti = fi[b], tb = fb[b]; uint32_t tv = fv[b];
                        fi[b] = fi[b - 1]; fb[b] = fb[b - 1]; fv[b] = fv[b - 1];
                        fi[b - 1] = ti; fb[b - 1] = tb; fv[b - 1] = tv;
                    }
                CODOL_WriteBits(&wire, fi[nf - 1], 7);  /* lastChanged (76 fields -> 7 bits) */
                field_prev = (unsigned)-1;
                for (a = 0; a < nf; ++a) {
                    unsigned gap = fi[a] - field_prev;
                    for (i = 1; i < gap; ++i) CODOL_WriteBits(&wire, 0, 1);
                    CODOL_WriteBits(&wire, 1, 1);
                    field_prev = fi[a];
                    CODOL_WriteBits(&wire, fv[a] ? 1u : 0u, 1);
                    if (fv[a] && !fb[a]) {
                        /* float field: not the 13-bit integer form, the whole word */
                        CODOL_WriteBits(&wire, 1, 1);
                        CODOL_WriteLong(&wire, fv[a]);
                    } else if (fv[a]) {
                        /* low (n & 7) bits in the bit stream, then whole bytes (MSG xor read) */
                        unsigned low = fb[a] & 7u, shift;
                        if (low) CODOL_WriteBits(&wire, fv[a] & ((1u << low) - 1u), low);
                        for (shift = low; shift < fb[a]; shift += 8)
                            CODOL_WriteByte(&wire, (uint8_t)((fv[a] >> shift) & 0xFFu));
                    }
                }
            }
        }
    }
    CODOL_WriteBits(&wire, 0, 1);           /* clients: list end */
#ifdef CODOL_SERVER
    {
        /* Glass: QA CL_ParseGlassState (0x43E070) reads the C1 CL_ParseGlass format bit for bit
         * (presence bit, sparse 11-bit index list ended by 1024 or a dense 11-bit count, 2-bit
         * state, impact byte and two 6-bit coordinates for a shattered piece). Sent in full every
         * snapshot, as the C1 path does; "absent" left broken glass intact on QA clients. */
        static codol_glass_wire_piece_t glass[CODOL_GLASS_MAX_PIECES];
        unsigned glass_count = 0;
        if (CODOL_GlassWorldEnsureMap() && CODOL_GlassWorldCapture(glass, CODOL_GLASS_MAX_PIECES, &glass_count))
            CODOL_WriteGlass(&wire, glass, glass_count, NULL, 0);
        else
            CODOL_WriteBits(&wire, 0, 1);   /* glass absent */
    }
#else
    CODOL_WriteBits(&wire, 0, 1);           /* glass absent */
#endif
    CODOL_WriteByte(&wire, 5); /* svc_EOF (3.19: 5, see CODOL_WriteQAGamestate) */
    if (wire.failed) {
        QA_SNAPSHOT_FAIL("message buffer overflow or bad value after %u bytes", (unsigned)wire.size);
    }
    msg->cursize = (int)wire.size;
    msg->bit = (int)wire.bit;
    return 1;
}

int CODOL_WriteQASnapshotMessagePs(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, int with_client0,
    const codol_qa_bincmd_t *cmds, size_t ncmds, const codol_qa_playerstate_t *ps)
{
    return qa_snapshot_body(msg, reliable_ack, server_time, snap_flags,
                            with_client0 ? 1 : 0, NULL, 0, NULL, NULL, 0, cmds, ncmds, ps);
}

int CODOL_QAParseAppearance(const char *spec, codol_qa_client_t *client)
{
    unsigned values[14] = {0}, count = 0;
    uint16_t keys[11];
    codol_qa_client_t parsed;
    unsigned i;
    if (!spec || !client) return 0;
    while (*spec) {
        unsigned value = 0;
        while (isspace((unsigned char)*spec)) ++spec;
        if (!*spec) break;
        if (count == 14 || *spec < '0' || *spec > '9') return 0;
        do {
            unsigned digit = (unsigned)(*spec++ - '0');
            /* No valid key exceeds 256; bound before any integer narrowing. */
            if (value > (256u - digit) / 10u) return 0;
            value = value * 10u + digit;
        } while (*spec >= '0' && *spec <= '9');
        if (*spec && !isspace((unsigned char)*spec)) return 0;
        values[count++] = value;
    }
    if (count < 3 || !values[0] || values[0] > 15 || values[1] > 1 || values[2] > 3)
        return 0;
    for (i = 0; i < 11; ++i) keys[i] = (uint16_t)values[i + 3];
    parsed = *client;
    if (!CODOL_QAPackAppearance(keys, parsed.look)) return 0;
    parsed.appearance = 1;
    parsed.char_type = (uint8_t)values[0];
    parsed.gender = (uint8_t)values[1];
    parsed.skin = (uint8_t)values[2];
    *client = parsed;
    return 1;
}

int CODOL_QAPackAppearance(const uint16_t keys[11], uint16_t look[21])
{
    static const uint8_t slot_bits[11] = {7, 4, 8, 8, 6, 7, 8, 5, 0, 8, 0};
    static const uint8_t field_bits[21] = {10,10,10,10,10,10,10,6,6,6,6,6,6,10,10,10,10,6,6,6,6};
    uint8_t stream[32];
    unsigned pos = 0, s, b, f;
    memset(stream, 0, sizeof(stream));
    memset(look, 0, 21 * sizeof(look[0]));
#define PUT_BIT(v_) do { if (v_) stream[pos >> 3] |= (uint8_t)(1u << (pos & 7)); ++pos; } while (0)
    for (s = 0; s < 11; ++s) {
        if (!keys[s]) { PUT_BIT(0); continue; }
        if ((unsigned)(keys[s] - 1) >= (1u << slot_bits[s]) && slot_bits[s]) return 0;
        if (!slot_bits[s] && keys[s] != 1) return 0;
        PUT_BIT(1);
        for (b = 0; b < slot_bits[s]; ++b) PUT_BIT(((unsigned)(keys[s] - 1) >> b) & 1u);
    }
#undef PUT_BIT
    pos = 0;
    for (f = 0; f < 21; ++f)
        for (b = 0; b < field_bits[f]; ++b, ++pos)
            if (stream[pos >> 3] & (1u << (pos & 7))) look[f] |= (uint16_t)(1u << b);
    return 1;
}

int CODOL_WriteQASnapshotMessageGame(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, const codol_qa_playerstate_t *ps,
    int client_slot, unsigned client_team, const codol_qa_bincmd_t *cmds, size_t ncmds)
{
    codol_qa_client_t one;
    if (client_slot < 0 || client_slot > 31)
        return qa_snapshot_body(msg, reliable_ack, server_time, snap_flags,
                                0, NULL, 0, NULL, NULL, 0, cmds, ncmds, ps);
    memset(&one, 0, sizeof(one));
    one.slot = (uint8_t)client_slot;
    one.team = (uint8_t)(client_team & 7u);
    return qa_snapshot_body(msg, reliable_ack, server_time, snap_flags,
                            2, &one, 1, NULL, NULL, 0, cmds, ncmds, ps);
}

int CODOL_WriteQASnapshotMessageClients(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, const codol_qa_playerstate_t *ps,
    const codol_qa_client_t *clients, size_t nclients,
    const codol_qa_bincmd_t *cmds, size_t ncmds)
{
    return qa_snapshot_body(msg, reliable_ack, server_time, snap_flags,
                            clients && nclients ? 2 : 0, clients, nclients,
                            NULL, NULL, 0, cmds, ncmds, ps);
}

int CODOL_WriteQASnapshotMessageScene(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, const codol_qa_playerstate_t *ps,
    const codol_qa_client_t *clients, size_t nclients,
    const float map_center[3], const codol_qa_entity_t *entities, size_t nentities,
    const codol_qa_bincmd_t *cmds, size_t ncmds)
{
    return qa_snapshot_body(msg, reliable_ack, server_time, snap_flags,
                            clients && nclients ? 2 : 0, clients, nclients,
                            map_center, entities, nentities, cmds, ncmds, ps);
}

int CODOL_WriteQASnapshotMessageSceneDelta(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, const codol_qa_playerstate_t *ps,
    const codol_qa_client_t *clients, size_t nclients,
    const float map_center[3], const codol_qa_entity_t *entities, size_t nentities,
    const codol_qa_bincmd_t *cmds, size_t ncmds,
    uint8_t delta_num, const codol_qa_entity_t *old_entities, size_t old_n, unsigned counts[4])
{
    int ok;
    if (!delta_num || !map_center) return 0;
    qa_delta.num = delta_num; qa_delta.old = old_entities; qa_delta.old_n = old_n;
    memset(qa_delta.counts, 0, sizeof(qa_delta.counts));
    ok = qa_snapshot_body(msg, reliable_ack, server_time, snap_flags,
                          clients && nclients ? 2 : 0, clients, nclients,
                          map_center, entities, nentities, cmds, ncmds, ps);
    qa_delta.num = 0; qa_delta.old = NULL; qa_delta.old_n = 0;
    if (ok && counts) memcpy(counts, qa_delta.counts, sizeof(qa_delta.counts));
    return ok;
}

int CODOL_WriteQAGamestateProbeMessage(msg_t *msg, const char *types_path,
    const char *checksum, const codol_qa_gamestate_t *state)
{
    codol_msg_t wire;
    if (!msg) return 0;
    if (msg->overflowed || !msg->data || msg->splitData || msg->cursize < 0 ||
        msg->maxsize < msg->cursize || msg->bit < 0 ||
        (size_t)msg->bit > (size_t)msg->cursize * 8) goto fail;
    CODOL_MsgWriteInit(&wire, msg->data, (size_t)msg->maxsize);
    wire.size = (size_t)msg->cursize;
    wire.bit = (size_t)msg->bit;
    if (!CODOL_WriteQAGamestateProbe(&wire, types_path, checksum, state)) goto fail;
    msg->cursize = (int)wire.size;
    msg->bit = (int)wire.bit;
    return 1;
fail:
    msg->overflowed = qtrue;
    return 0;
}

int CODOL_WriteQAGamestateProbe(codol_msg_t *msg, const char *types_path,
    const char *checksum, const codol_qa_gamestate_t *state)
{
    uint8_t types[CODOL_QA_MAX_CONFIGSTRINGS];
    const char *values[CODOL_QA_MAX_CONFIGSTRINGS] = {0};
    FILE *file;
    size_t n;
    uint32_t crc;
    if (!msg || msg->failed || !state ||
        !state->serverinfo || !*state->serverinfo || !state->server_id ||
        !*state->server_id) goto fail;
    if (types_path && *types_path && (file = fopen(types_path, "rb")) != NULL) {
        n = fread(types, 1, sizeof(types), file);
        {
            int exact = n == sizeof(types) && fgetc(file) == EOF && !ferror(file);
            if (fclose(file)) exact = 0;
            if (!exact) goto fail;
        }
    } else {
#ifdef CODOL_SERVER
        if (!V461_NcsIsLoaded() && !V461_NcsBuildFromCvars(state->zone_type, state->map))
            goto fail;
        memset(types, 255, sizeof(types));
        types[0] = 19; types[2] = 19; types[3] = 19; types[16] = 19;
#else
        goto fail;
#endif
    }
    crc = 0;
    if (!checksum || !*checksum) goto fail;
    while (*checksum) {
        unsigned digit = (unsigned char)*checksum++ - (unsigned)'0';
        if (digit > 9 || crc > (UINT32_MAX - digit) / 10) goto fail;
        crc = crc * 10 + digit;
    }
    values[0] = state->serverinfo;
    values[2] = "cod";
    values[3] = state->server_id;
    values[16] = state->map_center;
#ifdef CODOL_SERVER
    {
        /* A bank file replaces the four-slot probe with a whole map's
         * configstrings. Core slots stay authoritative over the file. */
        const char *bank_path = CODOL_QAConfigstringsPath();
        const cvar_t *ncs = Cvar_FindVar("codol_qaNcsPath");
        int native_ncs = V461_NcsIsLoaded();
        if (bank_path || (ncs && ncs->string[0]) || native_ncs) {
            CODOL_QAReleaseConfigstringBank(bank_values, CODOL_QA_MAX_CONFIGSTRINGS);
            if (bank_path &&
                CODOL_QALoadConfigstringBank(bank_path, bank_values, CODOL_QA_MAX_CONFIGSTRINGS,
                                             types, CODOL_QA_MAX_CONFIGSTRINGS))
                goto fail;
            if (!bank_set(&bank_values[0], state->serverinfo) ||
                !bank_set(&bank_values[2], "cod") ||
                !bank_set(&bank_values[3], state->server_id) ||
                !bank_set(&bank_values[16], state->map_center) ||
                /* C1's own slow motion, if any, replaces this in the overlay below */
                !bank_set(&bank_values[CODOL_QA_CS_SLOWMOTION], CODOL_QA_SLOWMOTION_NONE))
                goto fail;
            /* the server's own configstrings in 3.19/QA numbering (vision sets, models, menus...) */
            if ((ncs && ncs->string[0]) || native_ncs)
                Com_Printf(CON_CHANNEL_SERVER, "3.19 gamestate: %u live configstring(s) translated\n",
                    (unsigned)CODOL_QAOverlayServerConfigstrings(bank_values, types,
                        CODOL_QA_MAX_CONFIGSTRINGS));
            return CODOL_WriteQAGamestate(msg, (const char *const *)bank_values, types,
                CODOL_QA_MAX_CONFIGSTRINGS,
                state->map, state->zone_type, crc, state->command_sequence,
                state->client_number, state->checksum_feed);
        }
    }
#endif
    return CODOL_WriteQAGamestate(msg, values, types, CODOL_QA_MAX_CONFIGSTRINGS,
        state->map, state->zone_type, crc, state->command_sequence,
        state->client_number, state->checksum_feed);
fail:
    if (msg) msg->failed = 1;
    return 0;
}
