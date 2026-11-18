/* probe_zone319: open CoD Online 3.19.26.22 fastfiles (version 461) with r1-server's own loader and check that its
 * container, rawfile and stringtable readers understand them.
 * usage: probe_zone319 <client exe for the key> <file.ff> [more.ff ...] [--find <name>]
 * Build: tools/build_probe_zone319.ps1. SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_assets.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* zlib's allocator hooks, which the server provides from its own memory system */
void *zcalloc(void *opaque, unsigned items, unsigned size) { (void)opaque; return calloc(items, size); }
void zcfree(void *opaque, void *ptr) { (void)opaque; free(ptr); }

int main(int argc, char **argv)
{
    int i, a;
    const char *find = NULL, *dump = NULL;
    if (argc < 3) {
        fprintf(stderr, "usage: %s <client exe> <file.ff>... [--find <name>]\n", argv[0]);
        return 2;
    }
    for (i = 2; i < argc; ++i)
        if (!strcmp(argv[i], "--find") && i + 1 < argc) find = argv[i + 1];
        else if (!strcmp(argv[i], "--dump") && i + 1 < argc) dump = argv[i + 1];
    for (i = 2; i < argc; ++i) {
        codol_zone_t zone;
        unsigned counts[64] = {0}, raw_ok = 0, raw_bad = 0, tab_ok = 0, tab_bad = 0;
        if (!strcmp(argv[i], "--find") || !strcmp(argv[i], "--dump")) { ++i; continue; }
        memset(&zone, 0, sizeof(zone));
        if (!CODOL_OpenFastFile(&zone, argv[i], argv[1])) {
            printf("%s: NOT OPENED (%s)\n", argv[i], CODOL_FastFileOpenFailure());
            continue;
        }
        for (a = 0; a < (int)zone.asset_count; ++a) {
            codol_asset_t asset;
            if (!CODOL_ZoneAsset(&zone, (unsigned)a, &asset)) continue;
            if (asset.type < 64) counts[asset.type]++;
            if (asset.type == CODOL_ASSET_RAWFILE) {
                const char *name = CODOL_RawFileName(&asset);
                uint8_t *data = NULL; size_t size = 0;
                if (name && CODOL_ReadRawFile(&asset, &data, &size)) {
                    ++raw_ok;
                    if (find && strstr(name, find)) printf("  rawfile %s: %u bytes\n", name, (unsigned)size);
                } else ++raw_bad;
                free(data);
            } else if (asset.type == CODOL_ASSET_STRINGTABLE) {
                codol_stringtable_t table;
                const char *name = CODOL_StringTableName(&asset);
                memset(&table, 0, sizeof(table));
                if (name && CODOL_ReadStringTable(&asset, &table)) {
                    ++tab_ok;
                    if (find && strstr(name, find)) {
                        printf("  stringtable %s: %d x %d\n", name, (int)table.rows, (int)table.columns);
                        if (dump) {
                            char out[512], *c;
                            FILE *f;
                            unsigned r, k;
                            snprintf(out, sizeof(out), "%s/%s", dump, name);
                            for (c = out + strlen(dump) + 1; *c; ++c) if (*c == '/' || *c == 92) *c = '_';
                            if ((f = fopen(out, "wb"))) {
                                for (r = 0; r < table.rows; ++r) {
                                    for (k = 0; k < table.columns; ++k) {
                                        const codol_table_cell_t *cell = CODOL_StringTableCell(&table, r, k);
                                        fprintf(f, "%s%s", k ? "," : "", cell && cell->text ? cell->text : "");
                                    }
                                    fputc('\n', f);
                                }
                                fclose(f);
                            }
                        }
                    }
                    CODOL_FreeStringTable(&table);
                } else ++tab_bad;
            }
        }
        printf("%s: version %u, %u assets, %u strings; rawfiles %u ok / %u not read; stringtables %u ok / %u not read\n  types:",
               argv[i], zone.version, zone.asset_count, zone.string_count, raw_ok, raw_bad, tab_ok, tab_bad);
        for (a = 0; a < 64; ++a) if (counts[a]) printf(" %d:%u", a, counts[a]);
        printf("\n");
        CODOL_CloseZone(&zone);
    }
    return 0;
}
