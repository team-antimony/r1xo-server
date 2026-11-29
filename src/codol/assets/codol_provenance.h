/* Measurement for the 3.19 / QA split (docs/PLAN_VERSION_SPLIT.md, Phase 1): which file every asset, table, script
 * and streamed model really comes from, and switches that take one old source away. All of it is driven by environment
 * variables and does nothing when they are unset. Header only (each user keeps its own state), so the test targets
 * that name their sources need no new file. They are not command-line settings because the engine keeps at most 64
 * command-line entries and the launcher is close to that. SPDX-License-Identifier: AGPL-3.0-or-later
 *
 *   CODOL_PROVENANCE=<file>        append one tab-separated row per distinct use: kind, type, name, version, source, note
 *   CODOL_WITHOUT_ZONES=<a;b>      do not mount a zone whose path contains one of these
 *   CODOL_WITHOUT_STREAM=<a;b>     do not read streamed models from: iwd, qa, 319
 *   CODOL_WITHOUT_SCRIPTS=1        do not read the reference (1.1.1.13) script tree
 *   CODOL_DUMP_RAW=<folder>        write each raw file as loaded to <folder>/<zone version>/<name>, to compare versions
 * Matching ignores case and treats \ as /. */
#ifndef CODOL_PROVENANCE_H
#define CODOL_PROVENANCE_H
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <direct.h>
#endif

static __inline__ void codol_prov_fold(const char *in, char *out, size_t size)
{
    size_t i;
    for (i = 0; in && in[i] && i + 1 < size; ++i) {
        char c = in[i];
        out[i] = c == '\\' ? '/' : (c >= 'A' && c <= 'Z') ? (char)(c + 32) : c;
    }
    out[i] = 0;
}

/* 1 when one of the ';'-separated entries of the environment variable occurs in text */
static __inline__ int CODOL_Without(const char *variable, const char *text)
{
    const char *list = getenv(variable);
    char folded[1024], entry[512], item[512];
    size_t n;
    if (!list || !*list) return 0;
    codol_prov_fold(text, folded, sizeof(folded));
    while (*list) {
        n = strcspn(list, ";");
        if (n && n < sizeof(item)) {
            memcpy(item, list, n); item[n] = 0;
            codol_prov_fold(item, entry, sizeof(entry));
            if (strstr(folded, entry)) return 1;
        }
        list += n + (list[n] == ';');
    }
    return 0;
}

static __inline__ void CODOL_DumpRaw(const char *name, unsigned version, const void *data, size_t size)
{
    const char *root = getenv("CODOL_DUMP_RAW");
    char path[1024];
    size_t i, start;
    FILE *file;
    if (!root || !*root || !name || strstr(name, "..") || strchr(name, ':')) return;
    if (snprintf(path, sizeof(path), "%s/%u/%s", root, version, name) >= (int)sizeof(path)) return;
    start = strlen(root) + 1;
    for (i = start; path[i]; ++i)
        if (path[i] == '/') {
            path[i] = 0;
#ifdef _WIN32
            _mkdir(path);
#endif
            path[i] = '/';
        }
    if ((file = fopen(path, "wb"))) { fwrite(data, 1, size, file); fclose(file); }
}

/* a string table as loaded, to <folder>/<zone version>/tables/<name>: cells end in 0x1F, rows in 0x1E */
static __inline__ void CODOL_DumpTable(const char *name, unsigned version, const char *const *values, int columns,
                                       int rows)
{
    const char *root = getenv("CODOL_DUMP_RAW");
    char *text;
    size_t size = 0, used = 0, i, count = (size_t)(columns < 0 ? 0 : columns) * (size_t)(rows < 0 ? 0 : rows);
    char path[512];
    if (!root || !*root || !name || !count) return;
    for (i = 0; i < count; ++i) size += (values[i] ? strlen(values[i]) : 0) + 2;
    if (!(text = (char *)malloc(size))) return;
    for (i = 0; i < count; ++i) {
        size_t n = values[i] ? strlen(values[i]) : 0;
        if (n) memcpy(text + used, values[i], n);
        used += n;
        text[used++] = 0x1F;
        if ((i + 1) % (size_t)columns == 0) text[used++] = 0x1E;
    }
    snprintf(path, sizeof(path), "tables/%s", name);
    CODOL_DumpRaw(path, version, text, used);
    free(text);
}

#define CODOL_PROV_SLOTS (1u << 16)
static __inline__ void CODOL_Provenance(const char *kind, unsigned type, const char *name, unsigned version,
                                        const char *source, const char *note)
{
    static FILE *file;
    static int state;
    static unsigned *seen, used;
    char row[1400];
    unsigned hash = 2166136261u, slot;
    const char *p;
    if (!state) {
        const char *path = getenv("CODOL_PROVENANCE");
        state = -1;
        if (path && *path && (file = fopen(path, "ab")) && (seen = calloc(CODOL_PROV_SLOTS, sizeof(*seen))))
            state = 1;
    }
    if (state < 0 || !name) return;
    snprintf(row, sizeof(row), "%s\t%u\t%s\t%u\t%s\t%s", kind, type, name, version, source ? source : "", note ? note : "");
    for (p = row; *p; ++p) hash = (hash ^ (unsigned char)*p) * 16777619u;
    if (!hash) hash = 1;
    for (slot = hash & (CODOL_PROV_SLOTS - 1); seen[slot]; slot = (slot + 1) & (CODOL_PROV_SLOTS - 1))
        if (seen[slot] == hash) return;
    if (used < CODOL_PROV_SLOTS - CODOL_PROV_SLOTS / 8) { seen[slot] = hash; ++used; }
    /* one write per row, flushed: the server is killed at the end of a test run, and several units share the file */
    fprintf(file, "%s\n", row);
    fflush(file);
}
#endif
