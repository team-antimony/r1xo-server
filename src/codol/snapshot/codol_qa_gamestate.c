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
#ifdef CODOL_SERVER
#include "cvar.h"
#include "codol_crypto.h"
#include "codol_qa_csmap.h"
#include "qcommon_io.h"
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

/* Why the last QA snapshot was not written, for the server's log; empty after a success. */
static char qa_snapshot_failure[256];
const char *CODOL_QASnapshotFailure(void) { return qa_snapshot_failure; }
#define QA_SNAPSHOT_FAIL(...) do { snprintf(qa_snapshot_failure, sizeof(qa_snapshot_failure), __VA_ARGS__);                                    msg->overflowed = qtrue; return 0; } while (0)

int CODOL_WriteQASnapshotMessageEx(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, int with_client0,
    const codol_qa_bincmd_t *cmds, size_t ncmds)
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
    /* CoD Online 3.19.26.22 minimal/probe snapshot (CL_ParseSnapshot sub_471E90):
     * always a full snapshot with empty playerstate, no actors, no entities,
     * optional unchanged client 0, no glass, and 3.19's end of message 5. */
    CODOL_WriteByte(&wire, 0);              /* deltaNum: full */
    CODOL_WriteByte(&wire, snap_flags);
    CODOL_WriteBits(&wire, 0, 1);           /* deltaPlayerState */
    CODOL_WriteBits(&wire, 0, 1);           /* predicted */
    CODOL_WriteBits(&wire, 0, 8);           /* changed field count (246 fields -> 8 bits) */
    for (i = 0; i < 17; ++i) CODOL_WriteBits(&wire, 0, 1);
    CODOL_WriteBits(&wire, 0, 1);           /* actor animation commands absent */
    CODOL_WriteBits(&wire, 0, 1);           /* actors: list end */
    CODOL_WriteBits(&wire, 0, 1);           /* entity number: not previous + 1 */
    CODOL_WriteBits(&wire, 1, 1);           /*   absolute number */
    CODOL_WriteBits(&wire, 2047, 11);       /*   2047 = end of entities */
    if (with_client0) {
        CODOL_WriteBits(&wire, 1, 1);       /* clients: another entry */
        CODOL_WriteBits(&wire, 1, 1);       /*   index = previous + 1 (= 0) */
        CODOL_WriteBits(&wire, 0, 1);       /*   not removed */
        CODOL_WriteBits(&wire, 0, 1);       /*   struct unchanged */
    }
    CODOL_WriteBits(&wire, 0, 1);           /* clients: list end */
    CODOL_WriteBits(&wire, 0, 1);           /* glass absent */
    CODOL_WriteByte(&wire, 5);              /* 3.19 end of message */
    if (wire.failed)
        QA_SNAPSHOT_FAIL("3.19 message buffer overflow or bad value after %u bytes", (unsigned)wire.size);
    msg->cursize = (int)wire.size;
    msg->bit = (int)wire.bit;
    return 1;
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
