/* SPDX-License-Identifier: AGPL-3.0-or-later
 * Batch 1 GSC VM modding extensions (IW4x / Plutonium compatibility surface).
 */
#ifdef CODOL_SERVER
#include "codol_script_extensions.h"

#include "q_shared.h"
#include "qcommon.h"
#include "server.h"
#include "g_shared.h"
#include "g_sv_shared.h"
#include "scr_vm.h"
#include "cscr_variable.h"
#include "cscr_stringlist.h"

#include <ctype.h>
#include <errno.h>
#include <inttypes.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern char *Scr_GetDebugString(unsigned int index);

/* -------------------------------------------------------------------------- */
/* Scoped VM thread return-value capture (used by onPlayerSay without ASM)    */
/* -------------------------------------------------------------------------- */

volatile int g_codol_capture_return_active = 0;

static unsigned int g_capture_depth = 0;
static int g_capture_type = VAR_UNDEFINED;
static int g_capture_int = 0;
static char g_capture_str[256];

void CODOL_ScrOnRemoveRefReturn(int type, int raw_int, unsigned int raw_str)
{
    if (!g_codol_capture_return_active)
        return;
    if (gScrVmPub.function_count != g_capture_depth)
        return;

    g_capture_type = type;
    if (type == VAR_INTEGER) {
        g_capture_int = raw_int;
    } else if (type == VAR_STRING || type == VAR_ISTRING) {
        const char *s = raw_str ? SL_ConvertToString(raw_str) : "";
        Q_strncpyz(g_capture_str, s ? s : "", sizeof(g_capture_str));
    }
}

/* -------------------------------------------------------------------------- */
/* onPlayerSay( <callback> )                                                  */
/* -------------------------------------------------------------------------- */

#define MAX_SAY_CALLBACKS 32

typedef struct {
    const char *buffer;
    const char *pos;
} codol_say_cb_t;

static codol_say_cb_t g_say_callbacks[MAX_SAY_CALLBACKS];
static int g_say_callback_count = 0;

/* Track original client names per slot + connectTime for resetName(). */
typedef struct {
    int active;
    int connect_time;
    char original_name[MAX_NETNAME];
} codol_orig_name_t;

static codol_orig_name_t g_orig_names[MAX_CLIENTS];

void CODOL_ScriptExtensionsClear(void)
{
    g_say_callback_count = 0;
    g_codol_capture_return_active = 0;
    memset(g_orig_names, 0, sizeof(g_orig_names));
}

static int in_script_program(const char *p)
{
    return p && gScrVarPub.programBuffer && p >= gScrVarPub.programBuffer &&
           (!gScrVarPub.endScriptBuffer || p < gScrVarPub.endScriptBuffer);
}

void GScr_OnPlayerSay(void)
{
    VariableValue *v;
    const char *pos;
    int i;

    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: onPlayerSay( <callback> )");
        return;
    }
    v = &gScrVmPub.top[0];
    if (v->type != VAR_FUNCTION) {
        Scr_ParamError(0, va("onPlayerSay: expected script function, got %s",
                             var_typename[v->type]));
        return;
    }
    pos = v->u.codePosValue;
    if (!in_script_program(pos)) {
        Scr_ParamError(0, "onPlayerSay: function is outside the script program");
        return;
    }

    /* Deduplicate active registrations for the same function. */
    for (i = 0; i < g_say_callback_count; ++i) {
        if (g_say_callbacks[i].buffer == gScrVarPub.programBuffer &&
            g_say_callbacks[i].pos == pos)
            return;
    }
    if (g_say_callback_count >= MAX_SAY_CALLBACKS) {
        Scr_Error(va("onPlayerSay: more than %d callbacks registered", MAX_SAY_CALLBACKS));
        return;
    }
    g_say_callbacks[g_say_callback_count].buffer = gScrVarPub.programBuffer;
    g_say_callbacks[g_say_callback_count].pos = pos;
    ++g_say_callback_count;
}

int CODOL_ScriptOnPlayerSay(gentity_t *ent, int mode, char *textbuf, size_t textbuf_size)
{
    int i;
    int reentrant;
    char clean[256];
    size_t src_i, dst_i = 0;

    if (!ent || !textbuf || textbuf_size == 0 || g_say_callback_count == 0)
        return 1;
    if (!gScrVarPub.programBuffer)
        return 1;

    /* Guard against a callback calling sayAll/sayTeam recursively. */
    reentrant = g_codol_capture_return_active;
    if (reentrant)
        return 1;

    /* Strip control bytes (< 0x20, e.g. 0x14/0x15 chat prefixes) before handing
     * the message to GSC callbacks, matching CoD4x Scr_PlayerSay. */
    for (src_i = 0; textbuf[src_i] && dst_i + 1 < sizeof(clean); ++src_i) {
        if ((unsigned char)textbuf[src_i] < 0x20u)
            continue;
        clean[dst_i++] = textbuf[src_i];
    }
    clean[dst_i] = '\0';

    for (i = 0; i < g_say_callback_count; ++i) {
        int handle;
        short thread_id;

        if (g_say_callbacks[i].buffer != gScrVarPub.programBuffer)
            continue;
        if (!in_script_program(g_say_callbacks[i].pos))
            continue;

        handle = (int)(g_say_callbacks[i].pos - gScrVarPub.programBuffer);
        if (handle <= 0)
            continue;

        /* GSC argument order: last pushed is param 0 (message), first pushed is param 1 (mode). */
        Scr_AddInt(mode);
        Scr_AddString(clean);

        g_capture_depth = gScrVmPub.function_count;
        g_capture_type = VAR_UNDEFINED;
        g_capture_int = 1;
        g_capture_str[0] = '\0';
        g_codol_capture_return_active = 1;

        thread_id = Scr_ExecEntThread(ent, handle, 2);

        g_codol_capture_return_active = 0;
        Scr_FreeThread(thread_id);

        if (g_capture_type == VAR_INTEGER && g_capture_int == 0)
            return 0;
        if (g_capture_type == VAR_STRING || g_capture_type == VAR_ISTRING) {
            if (g_capture_str[0] == '\0')
                return 0;
            Q_strncpyz(clean, g_capture_str, sizeof(clean));
            Q_strncpyz(textbuf, g_capture_str, (int)textbuf_size);
        }
    }
    return 1;
}

/* -------------------------------------------------------------------------- */
/* printConsole( <arg>, ... )                                                 */
/* -------------------------------------------------------------------------- */

void GScr_PrintConsole(void)
{
    char buffer[2048];
    int count = Scr_GetNumParam();
    int i;

    buffer[0] = '\0';
    for (i = 0; i < count; ++i)
        Q_strncat(buffer, sizeof(buffer), Scr_GetDebugString(i));

    Com_Printf(CON_CHANNEL_SERVER, "%s\n", buffer);
}

/* -------------------------------------------------------------------------- */
/* Player identity / network methods: getIP, setName, resetName, setClanTag   */
/* -------------------------------------------------------------------------- */

static gentity_t *ext_player_entity(scr_entref_t ref)
{
    if (ref.classnum) {
        Scr_ObjectError("not an entity");
        return NULL;
    }
    if (ref.entnum >= MAX_CLIENTS || (int)ref.entnum >= level.maxclients ||
        !g_entities[ref.entnum].client) {
        Scr_ObjectError(va("entity %i is not a player", ref.entnum));
        return NULL;
    }
    return &g_entities[ref.entnum];
}

void PlayerCmd_GetIP(scr_entref_t ref)
{
    gentity_t *ent = ext_player_entity(ref);
    client_t *cl;

    if (!ent)
        return;
    cl = &svs.clients[ent->s.number];
    if (cl->netchan.remoteAddress.type == NA_BOT) {
        Scr_AddString("0.0.0.0");
        return;
    }
    Scr_AddString(NET_AdrToStringShort(&cl->netchan.remoteAddress));
}

static void apply_player_name(int client_num, const char *raw_name)
{
    client_t *cl = &svs.clients[client_num];
    gentity_t *ent = &g_entities[client_num];
    char clean[MAX_NETNAME];
    size_t i, j = 0;

    for (i = 0; raw_name[i] && j + 1 < sizeof(clean); ++i) {
        unsigned char c = (unsigned char)raw_name[i];
        if (c < 0x20u || c == '\\' || c == ';' || c == '"')
            continue;
        clean[j++] = (char)c;
    }
    clean[j] = '\0';
    if (clean[0] == '\0') {
        Scr_Error("setName: name must contain at least one printable character");
        return;
    }

    Q_strncpyz(cl->name, clean, sizeof(cl->name));
    Info_SetValueForKey(cl->userinfo, "name", clean);
    if (ent->client)
        Q_strncpyz(ent->client->sess.cs.netname, clean, sizeof(ent->client->sess.cs.netname));
    ClientUserinfoChanged(client_num);
}

void PlayerCmd_SetName(scr_entref_t ref)
{
    gentity_t *ent = ext_player_entity(ref);
    int client_num;
    client_t *cl;
    const char *new_name;

    if (!ent)
        return;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <player> setName( <name> )");
        return;
    }
    new_name = Scr_GetString(0);
    if (!new_name || !new_name[0]) {
        Scr_ParamError(0, "setName: name cannot be empty");
        return;
    }

    client_num = ent->s.number;
    cl = &svs.clients[client_num];
    if (!g_orig_names[client_num].active ||
        g_orig_names[client_num].connect_time != cl->connectedTime) {
        g_orig_names[client_num].active = 1;
        g_orig_names[client_num].connect_time = cl->connectedTime;
        Q_strncpyz(g_orig_names[client_num].original_name, cl->name,
                   sizeof(g_orig_names[client_num].original_name));
    }
    apply_player_name(client_num, new_name);
}

void PlayerCmd_ResetName(scr_entref_t ref)
{
    gentity_t *ent = ext_player_entity(ref);
    int client_num;
    client_t *cl;

    if (!ent)
        return;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> resetName()");
        return;
    }
    client_num = ent->s.number;
    cl = &svs.clients[client_num];
    if (g_orig_names[client_num].active &&
        g_orig_names[client_num].connect_time == cl->connectedTime &&
        g_orig_names[client_num].original_name[0]) {
        apply_player_name(client_num, g_orig_names[client_num].original_name);
        g_orig_names[client_num].active = 0;
    }
}

void PlayerCmd_SetClanTag(scr_entref_t ref)
{
    gentity_t *ent = ext_player_entity(ref);
    client_t *cl;
    const char *raw_tag;
    char clean[16];
    size_t i, j = 0;

    if (!ent)
        return;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <player> setClanTag( <tag> )");
        return;
    }
    raw_tag = Scr_GetString(0);
    cl = &svs.clients[ent->s.number];

    if (raw_tag) {
        size_t cap = sizeof(cl->clantag) < sizeof(clean) ? sizeof(cl->clantag) : sizeof(clean);
        for (i = 0; raw_tag[i] && j + 1 < cap; ++i) {
            unsigned char c = (unsigned char)raw_tag[i];
            if (c < 0x20u || c == '\\' || c == ';' || c == '"')
                continue;
            clean[j++] = (char)c;
        }
    }
    clean[j] = '\0';
    Q_strncpyz(cl->clantag, clean, sizeof(cl->clantag));
    ClientUserinfoChanged(ent->s.number);
}

/* -------------------------------------------------------------------------- */
/* 64-bit integer math & casting helpers                                      */
/* -------------------------------------------------------------------------- */

static int parse_int64_param(unsigned int index, int64_t *out)
{
    unsigned int type = Scr_GetType(index);

    if (type == VAR_INTEGER) {
        *out = (int64_t)Scr_GetInt(index);
        return 1;
    }
    if (type == VAR_FLOAT) {
        *out = (int64_t)Scr_GetFloat(index);
        return 1;
    }
    if (type == VAR_STRING) {
        const char *s = Scr_GetString(index);
        char *end = NULL;
        long long v;

        if (!s || !s[0]) {
            Scr_ParamError(index, "expected 64-bit integer string, got empty string");
            return 0;
        }
        errno = 0;
        v = strtoll(s, &end, 10);
        if (errno == ERANGE || end == s || *end != '\0') {
            Scr_ParamError(index, va("invalid 64-bit integer \"%s\"", s));
            return 0;
        }
        *out = (int64_t)v;
        return 1;
    }
    Scr_ParamError(index, va("expected int or string for 64-bit value, got %s",
                             type < VAR_COUNT ? var_typename[type] : "unknown"));
    return 0;
}

static void add_int64_string(int64_t v)
{
    char buf[32];
    snprintf(buf, sizeof(buf), "%" PRId64, v);
    Scr_AddString(buf);
}

void GScr_Int64Op(void)
{
    int64_t a, b, res = 0;
    const char *op;

    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: int64Op( <a>, <op>, <b> )");
        return;
    }
    if (!parse_int64_param(0, &a))
        return;
    op = Scr_GetString(1);
    if (!parse_int64_param(2, &b))
        return;

    if (!strcmp(op, "+")) {
        res = (int64_t)((uint64_t)a + (uint64_t)b);
        add_int64_string(res);
    } else if (!strcmp(op, "-")) {
        res = (int64_t)((uint64_t)a - (uint64_t)b);
        add_int64_string(res);
    } else if (!strcmp(op, "*")) {
        res = (int64_t)((uint64_t)a * (uint64_t)b);
        add_int64_string(res);
    } else if (!strcmp(op, "/")) {
        if (b == 0) {
            Scr_Error("int64Op: division by zero");
            return;
        }
        if (a == INT64_MIN && b == -1)
            res = INT64_MIN;
        else
            res = a / b;
        add_int64_string(res);
    } else if (!strcmp(op, "%")) {
        if (b == 0) {
            Scr_Error("int64Op: modulo by zero");
            return;
        }
        if (a == INT64_MIN && b == -1)
            res = 0;
        else
            res = a % b;
        add_int64_string(res);
    } else if (!strcmp(op, "&")) {
        res = (int64_t)((uint64_t)a & (uint64_t)b);
        add_int64_string(res);
    } else if (!strcmp(op, "|")) {
        res = (int64_t)((uint64_t)a | (uint64_t)b);
        add_int64_string(res);
    } else if (!strcmp(op, "^")) {
        res = (int64_t)((uint64_t)a ^ (uint64_t)b);
        add_int64_string(res);
    } else if (!strcmp(op, "<<")) {
        if (b < 0 || b >= 64) {
            Scr_ParamError(2, "int64Op: shift count must be in 0..63");
            return;
        }
        res = (int64_t)((uint64_t)a << (unsigned int)b);
        add_int64_string(res);
    } else if (!strcmp(op, ">>")) {
        if (b < 0 || b >= 64) {
            Scr_ParamError(2, "int64Op: shift count must be in 0..63");
            return;
        }
        res = (int64_t)((uint64_t)a >> (unsigned int)b);
        add_int64_string(res);
    } else if (!strcmp(op, "min")) {
        add_int64_string(a < b ? a : b);
    } else if (!strcmp(op, "max")) {
        add_int64_string(a > b ? a : b);
    } else if (!strcmp(op, "==")) {
        Scr_AddBool(a == b);
    } else if (!strcmp(op, "!=")) {
        Scr_AddBool(a != b);
    } else if (!strcmp(op, "<")) {
        Scr_AddBool(a < b);
    } else if (!strcmp(op, "<=")) {
        Scr_AddBool(a <= b);
    } else if (!strcmp(op, ">")) {
        Scr_AddBool(a > b);
    } else if (!strcmp(op, ">=")) {
        Scr_AddBool(a >= b);
    } else {
        Scr_ParamError(1, va("int64Op: unknown operator \"%s\"", op));
    }
}

void GScr_Int64ToInt(void)
{
    int64_t v;

    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: int64ToInt( <value> )");
        return;
    }
    if (!parse_int64_param(0, &v))
        return;
    Scr_AddInt((int32_t)v);
}

void GScr_Int64IsInt(void)
{
    int64_t v;

    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: int64IsInt( <value> )");
        return;
    }
    if (!parse_int64_param(0, &v))
        return;
    Scr_AddBool(v >= (int64_t)INT32_MIN && v <= (int64_t)INT32_MAX);
}

void GScr_CastFloat(void)
{
    unsigned int type;

    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: castFloat( <value> )");
        return;
    }
    type = Scr_GetType(0);
    if (type == VAR_FLOAT) {
        Scr_AddFloat(Scr_GetFloat(0));
    } else if (type == VAR_INTEGER) {
        Scr_AddFloat((float)Scr_GetInt(0));
    } else if (type == VAR_STRING) {
        const char *s = Scr_GetString(0);
        char *end = NULL;
        float f = strtof(s ? s : "", &end);
        Scr_AddFloat(end != s ? f : 0.0f);
    } else {
        Scr_ParamError(0, va("castFloat: cannot convert %s to float",
                             type < VAR_COUNT ? var_typename[type] : "unknown"));
    }
}

void GScr_Strtol(void)
{
    int n = Scr_GetNumParam();
    const char *s;
    int base = 10;
    long v;

    if (n != 1 && n != 2) {
        Scr_Error("Usage: strtol( <string> [, <base>] )");
        return;
    }
    s = Scr_GetString(0);
    if (n == 2) {
        base = Scr_GetInt(1);
        if (base != 0 && (base < 2 || base > 36)) {
            Scr_ParamError(1, "strtol: base must be 0 or 2..36");
            return;
        }
    }
    v = strtol(s ? s : "", NULL, base);
    Scr_AddInt((int32_t)v);
}

void GScr_GetChar(void)
{
    const char *s;
    int idx;
    size_t len;
    char out[2];

    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: getChar( <string>, <index> )");
        return;
    }
    s = Scr_GetString(0);
    idx = Scr_GetInt(1);
    len = s ? strlen(s) : 0;
    if (idx < 0 || (size_t)idx >= len) {
        Scr_AddString("");
        return;
    }
    out[0] = s[idx];
    out[1] = '\0';
    Scr_AddString(out);
}

#endif /* CODOL_SERVER */
