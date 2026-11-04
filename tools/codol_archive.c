/* codol_archive: open a CoDOL fastfile through the server's own loader (codol_fastfile.c) and summarise it.
 *
 *   codol_archive <file.ff> <C1.exe | c1_keys.bin> [type]
 *
 * Prints the fastfile version (334 = 1.1.1.13, 423 = QA 3.3.3.3), script-string and asset counts and the
 * assets per type. With a type, also lists the names of that type's assets that begin with an inline name
 * (rawfile 36 and stringtable 37: name pointer -1 then a 16-byte header). Reads only; prints no key material.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_assets.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define TYPES 64

/* zlib's allocator hooks; the server's (src/zlib/iw4ol_utils.c) use the engine's memory system. */
void *zcalloc(void *opaque, unsigned items, unsigned size) { (void)opaque; return calloc(items, size); }
void zcfree(void *opaque, void *ptr) { (void)opaque; free(ptr); }

#ifdef CODOL_ARCHIVE_REPLAY
#include "codol_load_blocks.h"
/* Replay every asset in order through the server's load-block replay (codol_load_blocks.c), the same
 * validation a mount runs. A failed asset is reported and the cursor moved to the next table entry, so one run
 * shows which asset types the replay cannot read yet (later references into skipped data may then fail too). */
static int replay(const codol_zone_t *zone, int verbose)
{
    codol_load_blocks_t stream;
    unsigned ok[TYPES] = {0}, bad[TYPES] = {0}, unsupported[TYPES] = {0}, i, failures = 0;
    if (!CODOL_BeginZoneReplay(zone, &stream)) { printf("replay: zone header/string pool rejected\n"); return 1; }
    stream.collect_asset_aliases = 1;
    for (i = 0; i < zone->asset_count; ++i) {
        const uint8_t *entry = zone->data + zone->table_offset + 16 * i;
        uint32_t type = entry[0] | entry[1] << 8 | entry[2] << 16 | (uint32_t)entry[3] << 24;
        size_t start = (size_t)(entry[4] | entry[5] << 8 | entry[6] << 16 | (uint32_t)entry[7] << 24) + 40;
        size_t extent = entry[12] | entry[13] << 8 | entry[14] << 16 | (uint32_t)entry[15] << 24;
        int status;
        stream.source_position = start;
        status = CODOL_ReplayZoneAsset(zone, i, &stream);
        if (type >= TYPES) type = TYPES - 1;
        if (status == 1) { ++ok[type]; continue; }
        if (status == 0) ++unsupported[type]; else ++bad[type];
        if (verbose && (failures < 12 || (type != 25 && type != 44))) {
            printf("  asset %u type %u (%zu bytes at %#zx): %s", i, type, extent, start,
                   status == 0 ? "unsupported type" : "stream mismatch");
            if (type == 4) {
                /* top-level models are size-checked by CODOL_ReadXModelExtent before the replay */
                codol_asset_t asset = {4, zone->data + start, extent};
                size_t consumed = 0;
                int read = CODOL_ReadXModelExtent(&asset, &consumed);
                printf(" (extent reader: %s, %zu bytes)", read ? "ok" : "rejected", consumed);
            }
            printf("\n");
        }
        ++failures;
    }
    printf("replay: %u of %u assets failed\n", failures, zone->asset_count);
    for (i = 0; i < TYPES; ++i)
        if (ok[i] || bad[i] || unsupported[i])
            printf("  type %2u: %u ok, %u mismatch, %u unsupported\n", i, ok[i], bad[i], unsupported[i]);
    CODOL_FreeLoadBlocks(&stream);
    return failures ? 1 : 0;
}
#endif

int main(int argc, char **argv)
{
    codol_zone_t zone = {0};
    unsigned counts[TYPES] = {0}, i;
    int list = -1;
    if (argc != 3 && argc != 4) {
        fprintf(stderr, "usage: codol_archive <file.ff> <C1.exe | c1_keys.bin> [type | replay]\n");
        return 2;
    }
    if (argc == 4 && strcmp(argv[3], "replay")) list = atoi(argv[3]);
    if (!CODOL_OpenFastFile(&zone, argv[1], argv[2])) {
        fprintf(stderr, "%s: cannot open (%s)\n", argv[1], CODOL_FastFileOpenFailure());
        return 1;
    }
#ifdef CODOL_ARCHIVE_REPLAY
    if (argc == 4 && !strcmp(argv[3], "replay")) {
        int status;
        printf("%s: version %u, %u assets\n", argv[1], zone.version, zone.asset_count);
        status = replay(&zone, 1);
        CODOL_CloseZone(&zone);
        return status;
    }
#endif
    printf("%s: version %u, %zu zone bytes, %u script strings, %u assets\n", argv[1], zone.version, zone.size,
           zone.string_count, zone.asset_count);
    for (i = 0; i < zone.asset_count; ++i) {
        codol_asset_t asset;
        if (!CODOL_ZoneAsset(&zone, i, &asset)) continue;
        if (asset.type < TYPES) ++counts[asset.type];
        if ((int)asset.type == list && asset.size > 16 && !memcmp(asset.data, "\xff\xff\xff\xff", 4)) {
            const char *name = (const char *)asset.data + 16;
            size_t n = strnlen(name, asset.size - 16);
            if (n < asset.size - 16) printf("  %u %s\n", asset.type, name);
        }
    }
    printf("per type:");
    for (i = 0; i < TYPES; ++i)
        if (counts[i]) printf(" %u:%u", i, counts[i]);
    printf("\n");
    CODOL_CloseZone(&zone);
    return 0;
}
