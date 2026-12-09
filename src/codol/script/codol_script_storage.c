/* SPDX-License-Identifier: AGPL-3.0-or-later
 * Sandboxed GSC file I/O and key-value storage (IW4x / Plutonium surface).
 *
 * All file operations are strictly confined to a single server-owned directory
 * (codol_scriptDataPath, defaulting to <fs_homepath>/scriptdata). Path
 * traversal (".."), absolute paths, drive letters / Windows ADS (":"), and
 * control/wildcard characters are rejected before any filesystem call.
 */
#ifdef CODOL_SERVER
#include "codol_script_storage.h"

#include "q_shared.h"
#include "qcommon.h"
#include "cvar.h"
#include "scr_vm.h"

#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#ifdef _WIN32
#include <direct.h>
#define CODOL_MKDIR(p) _mkdir(p)
#else
#include <unistd.h>
#define CODOL_MKDIR(p) mkdir((p), 0755)
#endif

extern char *Scr_GetDebugString(unsigned int index);

#define SCRIPT_FILE_MAX_BYTES   (1024u * 1024u) /* 1 MiB cap per file */
#define SCRIPT_PATH_MAX_REL     192u
#define SCRIPT_PATH_MAX_DEPTH   3u

#define STORAGE_MAX_ENTRIES     8192u
#define STORAGE_MAX_KEY_LEN     256u
#define STORAGE_MAX_VAL_LEN     8192u
#define STORAGE_DEFAULT_FILE    "storage.kv"

static cvar_t *g_script_data_path = NULL;

/* -------------------------------------------------------------------------- */
/* Sandbox path resolution & directory creation                               */
/* -------------------------------------------------------------------------- */

static int get_sandbox_root(char *out, size_t out_sz)
{
    const char *configured = (g_script_data_path && g_script_data_path->string)
                                 ? g_script_data_path->string
                                 : "";
    const cvar_t *home;

    if (configured[0]) {
        Q_strncpyz(out, configured, (int)out_sz);
        return 1;
    }
    home = Cvar_FindVar("fs_homepath");
    if (home && home->string && home->string[0]) {
        int n = snprintf(out, out_sz, "%s/scriptdata", home->string);
        return n > 0 && (size_t)n < out_sz;
    }
    Q_strncpyz(out, "scriptdata", (int)out_sz);
    return 1;
}

static int ensure_dir_recursive(const char *dir_path)
{
    char tmp[1024];
    size_t len, i;

    if (!dir_path || !dir_path[0])
        return 0;
    Q_strncpyz(tmp, dir_path, sizeof(tmp));
    len = strlen(tmp);
    for (i = 0; i < len; ++i) {
        if (tmp[i] == '\\')
            tmp[i] = '/';
    }
    while (len > 1 && tmp[len - 1] == '/')
        tmp[--len] = '\0';

    for (i = 1; i < len; ++i) {
        if (tmp[i] == '/') {
            /* Skip Windows drive root like "C:/" */
            if (i == 2 && tmp[1] == ':')
                continue;
            tmp[i] = '\0';
            CODOL_MKDIR(tmp);
            tmp[i] = '/';
        }
    }
    if (CODOL_MKDIR(tmp) != 0 && errno != EEXIST) {
        struct stat st;
        if (stat(tmp, &st) != 0 || !(st.st_mode & S_IFDIR))
            return 0;
    }
    return 1;
}

static int resolve_sandbox_path(const char *rel, char *full_out, size_t full_sz,
                                int create_parents)
{
    char root[512];
    char norm[SCRIPT_PATH_MAX_REL + 1];
    size_t i = 0, out_i = 0, seg_len = 0, depth = 0;
    int n;

    if (!rel || !rel[0])
        return 0;
    if (rel[0] == '/' || rel[0] == '\\')
        return 0;

    for (i = 0; rel[i]; ++i) {
        unsigned char c = (unsigned char)rel[i];
        if (out_i >= SCRIPT_PATH_MAX_REL)
            return 0;
        if (c < 0x20u || c == ':' || c == '*' || c == '?' ||
            c == '"' || c == '<' || c == '>' || c == '|')
            return 0;
        if (c == '\\')
            c = '/';
        if (c == '/') {
            if (seg_len == 0)
                return 0; /* disallow "//" */
            if (seg_len == 1 && norm[out_i - 1] == '.')
                return 0;
            if (seg_len == 2 && norm[out_i - 2] == '.' && norm[out_i - 1] == '.')
                return 0;
            ++depth;
            if (depth > SCRIPT_PATH_MAX_DEPTH)
                return 0;
            norm[out_i++] = '/';
            seg_len = 0;
        } else {
            norm[out_i++] = (char)c;
            ++seg_len;
        }
    }
    if (seg_len == 0)
        return 0; /* trailing slash / directory path */
    if (seg_len == 1 && norm[out_i - 1] == '.')
        return 0;
    if (seg_len == 2 && norm[out_i - 2] == '.' && norm[out_i - 1] == '.')
        return 0;
    norm[out_i] = '\0';

    if (!get_sandbox_root(root, sizeof(root)))
        return 0;
    n = snprintf(full_out, full_sz, "%s/%s", root, norm);
    if (n <= 0 || (size_t)n >= full_sz)
        return 0;

    if (create_parents) {
        char parent[1024];
        char *slash;
        Q_strncpyz(parent, full_out, sizeof(parent));
        for (i = 0; parent[i]; ++i) {
            if (parent[i] == '\\')
                parent[i] = '/';
        }
        slash = strrchr(parent, '/');
        if (slash) {
            *slash = '\0';
            if (!ensure_dir_recursive(parent))
                return 0;
        }
    }
    return 1;
}

/* -------------------------------------------------------------------------- */
/* File I/O builtins: fileRead, fileWrite, fileExists, fileRemove             */
/* -------------------------------------------------------------------------- */

static void GScr_FileRead(void)
{
    char full[1024];
    FILE *fp;
    long fsz;
    size_t sz, got;
    char *buf;

    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: fileRead( <path> )");
        return;
    }
    if (!resolve_sandbox_path(Scr_GetString(0), full, sizeof(full), 0)) {
        Scr_AddString("");
        return;
    }
    fp = fopen(full, "rb");
    if (!fp) {
        Scr_AddString("");
        return;
    }
    if (fseek(fp, 0, SEEK_END) != 0) {
        fclose(fp);
        Scr_AddString("");
        return;
    }
    fsz = ftell(fp);
    if (fsz <= 0) {
        fclose(fp);
        Scr_AddString("");
        return;
    }
    if ((uint64_t)fsz > SCRIPT_FILE_MAX_BYTES) {
        fclose(fp);
        Scr_Error(va("fileRead: file exceeds %u byte limit", SCRIPT_FILE_MAX_BYTES));
        return;
    }
    rewind(fp);
    sz = (size_t)fsz;
    buf = (char *)malloc(sz + 1);
    if (!buf) {
        fclose(fp);
        Scr_Error("fileRead: out of memory");
        return;
    }
    got = fread(buf, 1, sz, fp);
    fclose(fp);
    buf[got] = '\0';
    Scr_AddString(buf);
    free(buf);
}

static void GScr_FileWrite(void)
{
    int n = Scr_GetNumParam();
    const char *rel, *data;
    int append = 0;
    char full[1024];
    size_t len;
    FILE *fp;

    if (n != 2 && n != 3) {
        Scr_Error("Usage: fileWrite( <path>, <data> [, <append>] )");
        return;
    }
    rel = Scr_GetString(0);
    data = Scr_GetString(1);
    if (n == 3)
        append = Scr_GetInt(2) != 0;

    if (!data)
        data = "";
    len = strlen(data);
    if (len > SCRIPT_FILE_MAX_BYTES) {
        Scr_Error(va("fileWrite: data exceeds %u byte limit", SCRIPT_FILE_MAX_BYTES));
        return;
    }
    if (!resolve_sandbox_path(rel, full, sizeof(full), 1)) {
        Scr_AddBool(qfalse);
        return;
    }
    if (append) {
        FILE *probe = fopen(full, "rb");
        if (probe) {
            long cur_sz = (fseek(probe, 0, SEEK_END) == 0) ? ftell(probe) : 0;
            fclose(probe);
            if (cur_sz > 0 && (uint64_t)cur_sz + len > SCRIPT_FILE_MAX_BYTES) {
                Scr_AddBool(qfalse);
                return;
            }
        }
    }
    fp = fopen(full, append ? "ab" : "wb");
    if (!fp) {
        Scr_AddBool(qfalse);
        return;
    }
    if (len > 0 && fwrite(data, 1, len, fp) != len) {
        fclose(fp);
        Scr_AddBool(qfalse);
        return;
    }
    fclose(fp);
    Scr_AddBool(qtrue);
}

static void GScr_FileExists(void)
{
    char full[1024];
    FILE *fp;

    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: fileExists( <path> )");
        return;
    }
    if (!resolve_sandbox_path(Scr_GetString(0), full, sizeof(full), 0)) {
        Scr_AddBool(qfalse);
        return;
    }
    fp = fopen(full, "rb");
    if (fp) {
        fclose(fp);
        Scr_AddBool(qtrue);
    } else {
        Scr_AddBool(qfalse);
    }
}

static void GScr_FileRemove(void)
{
    char full[1024];

    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: fileRemove( <path> )");
        return;
    }
    if (!resolve_sandbox_path(Scr_GetString(0), full, sizeof(full), 0)) {
        Scr_AddBool(qfalse);
        return;
    }
    Scr_AddBool(remove(full) == 0);
}

/* -------------------------------------------------------------------------- */
/* Key-value storage: storageSet/Get/Has/Remove/Dump/Load                     */
/* -------------------------------------------------------------------------- */

typedef struct {
    uint32_t hash;
    char *key;
    char *val;
} kv_entry_t;

static kv_entry_t *g_kv = NULL;
static size_t g_kv_count = 0;
static size_t g_kv_cap = 0;

static uint32_t kv_hash(const char *s)
{
    uint32_t h = 2166136261u;
    while (*s) {
        h ^= (unsigned char)*s++;
        h *= 16777619u;
    }
    return h;
}

static char *kv_strdup(const char *s)
{
    size_t n = strlen(s) + 1;
    char *p = (char *)malloc(n);
    if (p)
        memcpy(p, s, n);
    return p;
}

static kv_entry_t *kv_find(const char *key, uint32_t h, size_t *index_out)
{
    size_t i;
    for (i = 0; i < g_kv_count; ++i) {
        if (g_kv[i].hash == h && !strcmp(g_kv[i].key, key)) {
            if (index_out)
                *index_out = i;
            return &g_kv[i];
        }
    }
    return NULL;
}

static int kv_set_internal(const char *key, const char *val)
{
    size_t klen, vlen;
    uint32_t h;
    kv_entry_t *e;
    char *vcopy, *kcopy;

    if (!key || !key[0])
        return 0;
    klen = strlen(key);
    vlen = val ? strlen(val) : 0;
    if (klen > STORAGE_MAX_KEY_LEN || vlen > STORAGE_MAX_VAL_LEN)
        return 0;

    h = kv_hash(key);
    e = kv_find(key, h, NULL);
    vcopy = kv_strdup(val ? val : "");
    if (!vcopy)
        return 0;

    if (e) {
        free(e->val);
        e->val = vcopy;
        return 1;
    }
    if (g_kv_count >= STORAGE_MAX_ENTRIES) {
        free(vcopy);
        return 0;
    }
    if (g_kv_count == g_kv_cap) {
        size_t new_cap = g_kv_cap ? g_kv_cap * 2 : 64;
        kv_entry_t *grown = (kv_entry_t *)realloc(g_kv, new_cap * sizeof(*grown));
        if (!grown) {
            free(vcopy);
            return 0;
        }
        g_kv = grown;
        g_kv_cap = new_cap;
    }
    kcopy = kv_strdup(key);
    if (!kcopy) {
        free(vcopy);
        return 0;
    }
    g_kv[g_kv_count].hash = h;
    g_kv[g_kv_count].key = kcopy;
    g_kv[g_kv_count].val = vcopy;
    ++g_kv_count;
    return 1;
}

static void GScr_StorageSet(void)
{
    const char *key, *val;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: storageSet( <key>, <value> )");
        return;
    }
    key = Scr_GetString(0);
    val = Scr_GetDebugString(1);
    if (!kv_set_internal(key, val ? val : "")) {
        Scr_Error("storageSet: invalid key/value or storage capacity exceeded");
    }
}

static void GScr_StorageGet(void)
{
    const char *key;
    kv_entry_t *e;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: storageGet( <key> )");
        return;
    }
    key = Scr_GetString(0);
    if (!key || !key[0]) {
        Scr_AddUndefined();
        return;
    }
    e = kv_find(key, kv_hash(key), NULL);
    if (!e) {
        Scr_AddUndefined();
        return;
    }
    Scr_AddString(e->val);
}

static void GScr_StorageHas(void)
{
    const char *key;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: storageHas( <key> )");
        return;
    }
    key = Scr_GetString(0);
    Scr_AddBool(key && key[0] && kv_find(key, kv_hash(key), NULL) != NULL);
}

static void GScr_StorageRemove(void)
{
    const char *key;
    size_t idx = 0;
    kv_entry_t *e;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: storageRemove( <key> )");
        return;
    }
    key = Scr_GetString(0);
    if (!key || !key[0]) {
        Scr_AddBool(qfalse);
        return;
    }
    e = kv_find(key, kv_hash(key), &idx);
    if (!e) {
        Scr_AddBool(qfalse);
        return;
    }
    free(e->key);
    free(e->val);
    g_kv[idx] = g_kv[--g_kv_count];
    Scr_AddBool(qtrue);
}

static int write_escaped(FILE *fp, const char *s, int escape_eq)
{
    while (*s) {
        unsigned char c = (unsigned char)*s++;
        if (c == '\\') {
            if (fputs("\\\\", fp) == EOF) return 0;
        } else if (c == '\n') {
            if (fputs("\\n", fp) == EOF) return 0;
        } else if (c == '\r') {
            if (fputs("\\r", fp) == EOF) return 0;
        } else if (escape_eq && c == '=') {
            if (fputs("\\=", fp) == EOF) return 0;
        } else {
            if (fputc(c, fp) == EOF) return 0;
        }
    }
    return 1;
}

static void unescape_field(const char *in, size_t len, char *out, size_t out_sz)
{
    size_t i = 0, j = 0;
    while (i < len && j + 1 < out_sz) {
        if (in[i] == '\\' && i + 1 < len) {
            char next = in[i + 1];
            if (next == 'n') out[j++] = '\n';
            else if (next == 'r') out[j++] = '\r';
            else out[j++] = next;
            i += 2;
        } else {
            out[j++] = in[i++];
        }
    }
    out[j] = '\0';
}

static void GScr_StorageDump(void)
{
    int n = Scr_GetNumParam();
    const char *rel = STORAGE_DEFAULT_FILE;
    char full[1024], tmp[1040];
    FILE *fp;
    size_t i;

    if (n > 1) {
        Scr_Error("Usage: storageDump( [<filename>] )");
        return;
    }
    if (n == 1)
        rel = Scr_GetString(0);
    if (!resolve_sandbox_path(rel, full, sizeof(full), 1)) {
        Scr_AddBool(qfalse);
        return;
    }
    snprintf(tmp, sizeof(tmp), "%s.tmp", full);
    fp = fopen(tmp, "wb");
    if (!fp) {
        Scr_AddBool(qfalse);
        return;
    }
    for (i = 0; i < g_kv_count; ++i) {
        if (!write_escaped(fp, g_kv[i].key, 1) ||
            fputc('=', fp) == EOF ||
            !write_escaped(fp, g_kv[i].val, 0) ||
            fputc('\n', fp) == EOF) {
            fclose(fp);
            remove(tmp);
            Scr_AddBool(qfalse);
            return;
        }
    }
    fclose(fp);
    remove(full);
    if (rename(tmp, full) != 0) {
        remove(tmp);
        Scr_AddBool(qfalse);
        return;
    }
    Scr_AddBool(qtrue);
}

static void GScr_StorageLoad(void)
{
    int n = Scr_GetNumParam();
    const char *rel = STORAGE_DEFAULT_FILE;
    char full[1024];
    FILE *fp;
    char line[STORAGE_MAX_KEY_LEN * 2 + STORAGE_MAX_VAL_LEN * 2 + 16];
    int loaded = 0;

    if (n > 1) {
        Scr_Error("Usage: storageLoad( [<filename>] )");
        return;
    }
    if (n == 1)
        rel = Scr_GetString(0);
    if (!resolve_sandbox_path(rel, full, sizeof(full), 0)) {
        Scr_AddInt(0);
        return;
    }
    fp = fopen(full, "rb");
    if (!fp) {
        Scr_AddInt(0);
        return;
    }
    while (fgets(line, sizeof(line), fp)) {
        size_t len = strlen(line);
        size_t sep = 0;
        int found = 0;
        char key[STORAGE_MAX_KEY_LEN + 1];
        char val[STORAGE_MAX_VAL_LEN + 1];

        while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r'))
            line[--len] = '\0';
        if (len == 0)
            continue;

        for (sep = 0; sep < len; ++sep) {
            if (line[sep] == '\\' && sep + 1 < len) {
                ++sep;
                continue;
            }
            if (line[sep] == '=') {
                found = 1;
                break;
            }
        }
        if (!found || sep == 0)
            continue;

        unescape_field(line, sep, key, sizeof(key));
        unescape_field(line + sep + 1, len - sep - 1, val, sizeof(val));
        if (kv_set_internal(key, val))
            ++loaded;
    }
    fclose(fp);
    Scr_AddInt(loaded);
}

void CODOL_RegisterScriptStorageBuiltins(void)
{
    g_script_data_path = Cvar_RegisterString(
        "codol_scriptDataPath", "", 0,
        "Sandbox directory for GSC fileRead/fileWrite/storageDump (empty = <fs_homepath>/scriptdata)");

    Scr_AddFunction("fileread", GScr_FileRead, 0);
    Scr_AddFunction("filewrite", GScr_FileWrite, 0);
    Scr_AddFunction("fileexists", GScr_FileExists, 0);
    Scr_AddFunction("fileremove", GScr_FileRemove, 0);

    Scr_AddFunction("storageset", GScr_StorageSet, 0);
    Scr_AddFunction("storageget", GScr_StorageGet, 0);
    Scr_AddFunction("storagehas", GScr_StorageHas, 0);
    Scr_AddFunction("storageremove", GScr_StorageRemove, 0);
    Scr_AddFunction("storagedump", GScr_StorageDump, 0);
    Scr_AddFunction("storageload", GScr_StorageLoad, 0);
}

#endif /* CODOL_SERVER */
