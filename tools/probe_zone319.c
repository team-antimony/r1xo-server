/* probe_zone319: open CoD Online 3.19.26.22 fastfiles (version 461) with
 * r1-server's own loader and check that its container, rawfile and stringtable
 * readers understand them. usage: probe_zone319 <client exe for the key>
 * <file.ff> [more.ff ...] [--find <name>] Build: tools/build_probe_zone319.ps1.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_assets.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* zlib's allocator hooks, which the server provides from its own memory system
 */
void *zcalloc(void *opaque, unsigned items, unsigned size) {
  (void)opaque;
  return calloc(items, size);
}
void zcfree(void *opaque, void *ptr) {
  (void)opaque;
  free(ptr);
}

int main(int argc, char **argv) {
  int i, a, ncs = 0;
  const char *find = NULL, *dump = NULL, *grep = NULL;
  if (argc < 3) {
    fprintf(stderr, "usage: %s <client exe> <file.ff>... [--find <name>]\n",
            argv[0]);
    return 2;
  }
  for (i = 2; i < argc; ++i)
    if (!strcmp(argv[i], "--find") && i + 1 < argc)
      find = argv[i + 1];
    else if (!strcmp(argv[i], "--dump") && i + 1 < argc)
      dump = argv[i + 1];
    else if (!strcmp(argv[i], "--ncs"))
      ncs = 1;
    else if (!strcmp(argv[i], "--grep") && i + 1 < argc)
      grep = argv[i + 1];
  for (i = 2; i < argc; ++i) {
    codol_zone_t zone;
    unsigned counts[64] = {0}, raw_ok = 0, raw_bad = 0, tab_ok = 0, tab_bad = 0;
    if (!strcmp(argv[i], "--find") || !strcmp(argv[i], "--dump") ||
        !strcmp(argv[i], "--grep")) {
      ++i;
      continue;
    }
    if (!strcmp(argv[i], "--ncs"))
      continue;
    memset(&zone, 0, sizeof(zone));
    if (!CODOL_OpenFastFile(&zone, argv[i], argv[1])) {
      printf("%s: NOT OPENED (%s)\n", argv[i], CODOL_FastFileOpenFailure());
      continue;
    }
    for (a = 0; a < (int)zone.asset_count; ++a) {
      codol_asset_t asset;
      if (!CODOL_ZoneAsset(&zone, (unsigned)a, &asset))
        continue;
      if (asset.type < 64)
        counts[asset.type]++;
      if (ncs && asset.type == 43 && asset.size > 12) {
        /* weaponattach (type 43): "wa <index> <size> <first 16 bytes hex>
         * <first string after the 12-byte header>" */
        size_t k, n = asset.size > 16 ? asset.size - 16 : 0;
        const uint8_t *z = n ? memchr(asset.data + 16, 0, n) : NULL;
        printf("wa\t%d\t%u\t", a, (unsigned)asset.size);
        for (k = 0; k < 16 && k < asset.size; ++k)
          printf("%02x", asset.data[k]);
        printf("\t%s\n", z ? (const char *)asset.data + 16 : "?");
      }
      if (grep && asset.size) {
        /* --grep <text>: every asset whose bytes contain the text
         * (case-sensitive), as "grep <index> type <t> size <n> @<offset>: <the
         * NUL-terminated string around it>" */
        size_t gl = strlen(grep), o;
        for (o = 0; o + gl <= asset.size; ++o)
          if (asset.data[o] == (uint8_t)grep[0] &&
              !memcmp(asset.data + o, grep, gl)) {
            size_t s = o, e = o;
            while (s > 0 && asset.data[s - 1] >= 32 && asset.data[s - 1] < 127)
              --s;
            while (e < asset.size && asset.data[e] >= 32 && asset.data[e] < 127)
              ++e;
            printf("grep\t%d\ttype %u\tsize %u\t@%u\t%.*s\n", a,
                   (unsigned)asset.type, (unsigned)asset.size, (unsigned)o,
                   (int)(e - s), (const char *)asset.data + s);
          }
      }
      if (asset.type == 44 && ncs && asset.size >= 20) {
        /* netconststrings (codol_load_blocks.c replay_net_const_strings):
         * 20-byte header, name at +0, count at +12, string array at +16; inline
         * data follows in that order, -1 marks inline. Prints "ncs <asset> <i>
         * <string>" in list order, the order the client numbers them in. */
        const uint8_t *d = asset.data, *end = asset.data + asset.size,
                      *p = d + 20, *names;
        const char *aname = "?";
        uint32_t count = (uint32_t)d[12] | (uint32_t)d[13] << 8 |
                         (uint32_t)d[14] << 16 | (uint32_t)d[15] << 24,
                 k;
        if (d[0] == 0xff && d[1] == 0xff && d[2] == 0xff && d[3] == 0xff) {
          const uint8_t *z = memchr(p, 0, (size_t)(end - p));
          if (!z) {
            printf("ncs\t?\tbad name\n");
            continue;
          }
          aname = (const char *)p;
          p = z + 1;
        }
        if (!(d[16] == 0xff && d[17] == 0xff && d[18] == 0xff &&
              d[19] == 0xff)) {
          printf("ncs\t%s\tcount %u, list not inline\n", aname,
                 (unsigned)count);
          continue;
        }
        /* no padding before the pointer array in the stream (checked against
         * r1-mod's client dump) */
        if ((size_t)(end - p) < (size_t)count * 4) {
          printf("ncs\t%s\ttruncated\n", aname);
          continue;
        }
        names = p;
        p += (size_t)count * 4;
        for (k = 0; k < count; ++k) {
          const uint8_t *s = names + 4 * k;
          if (s[0] == 0xff && s[1] == 0xff && s[2] == 0xff && s[3] == 0xff) {
            const uint8_t *z = memchr(p, 0, (size_t)(end - p));
            if (!z) {
              printf("ncs\t%s\t%u\t<truncated>\n", aname, (unsigned)k);
              break;
            }
            printf("ncs\t%s\t%u\t%s\n", aname, (unsigned)k, (const char *)p);
            p = z + 1;
          } else
            printf("ncs\t%s\t%u\t<ref %02x%02x%02x%02x>\n", aname, (unsigned)k,
                   s[3], s[2], s[1], s[0]);
        }
      }
      if (asset.type == CODOL_ASSET_ADDON_MAP_ENTS && dump) {
        /* the zone's addon_map_ents entity text as "<dir>/<zone
         * basename>.mapents" */
        char out[512], *base, *c;
        FILE *f;
        base = strrchr(argv[i], '/');
        base = base ? base + 1 : (char *)argv[i];
        snprintf(out, sizeof(out), "%s/%s", dump, base);
        for (c = out + strlen(dump) + 1; *c; ++c)
          if (*c == '.') {
            *c = 0;
            break;
          }
        strcat(out, ".mapents");
        if ((f = fopen(out, "wb"))) {
          fwrite(asset.data, 1, asset.size, f);
          fclose(f);
          printf("  mapents %s: %u bytes\n", out, (unsigned)asset.size);
        }
      }
      if (asset.type == CODOL_ASSET_RAWFILE) {
        const char *name = CODOL_RawFileName(&asset);
        uint8_t *data = NULL;
        size_t size = 0;
        if (CODOL_ReadRawFile(&asset, &data, &size)) {
          const char *label = name ? name : "<block-name>";
          ++raw_ok;
          if (grep && grep[0] && size) {
            size_t gl = strlen(grep), o;
            for (o = 0; o + gl <= size; ++o)
              if (data[o] == (uint8_t)grep[0] &&
                  !memcmp(data + o, grep, gl)) {
                printf("  rawfile %s: contains %s (asset %d)\n", label, grep,
                       a);
                break;
              }
          }
          if ((find && name && strstr(name, find)) || (dump && !name)) {
            if (name) {
              printf("  rawfile %s: %u bytes\n", name, (unsigned)size);
            } else {
              printf("  rawfile <block-name>: %u bytes (asset %d)\n",
                     (unsigned)size, a);
            }
          }
          if (dump && (!name || (find && strstr(name, find)))) {
            char out[512], *c;
            FILE *f;
            if (name)
              snprintf(out, sizeof(out), "%s/%s", dump, name);
            else
              snprintf(out, sizeof(out), "%s/raw_%d.bin", dump, a);
            for (c = out + strlen(dump) + 1; *c; ++c)
              if (*c == '/' || *c == 92 || *c == ':')
                *c = '_';
            if ((f = fopen(out, "wb"))) {
              fwrite(data, 1, size, f);
              fclose(f);
            }
          }
        } else {
          ++raw_bad;
          {
            unsigned k;
            printf("  rawfile %s: NOT READ (asset %d, %u bytes) head",
                   name ? name : "<unnamed>", a, (unsigned)asset.size);
            for (k = 0; k < 24 && k < asset.size; ++k)
              printf(" %02x", asset.data[k]);
            printf("\n");
          }
        }
        free(data);
      } else if (asset.type == CODOL_ASSET_STRINGTABLE) {
        codol_stringtable_t table;
        const char *name = CODOL_StringTableName(&asset);
        memset(&table, 0, sizeof(table));
        if (name && CODOL_ReadStringTable(&asset, &table)) {
          ++tab_ok;
          if (find && strstr(name, find)) {
            printf("  stringtable %s: %d x %d\n", name, (int)table.rows,
                   (int)table.columns);
            if (dump) {
              char out[512], *c;
              FILE *f;
              unsigned r, k;
              snprintf(out, sizeof(out), "%s/%s", dump, name);
              for (c = out + strlen(dump) + 1; *c; ++c)
                if (*c == '/' || *c == 92)
                  *c = '_';
              if ((f = fopen(out, "wb"))) {
                for (r = 0; r < table.rows; ++r) {
                  for (k = 0; k < table.columns; ++k) {
                    const codol_table_cell_t *cell =
                        CODOL_StringTableCell(&table, r, k);
                    fprintf(f, "%s%s", k ? "," : "",
                            cell && cell->text ? cell->text : "");
                  }
                  fputc('\n', f);
                }
                fclose(f);
              }
            }
          }
          CODOL_FreeStringTable(&table);
        } else
          ++tab_bad;
      }
    }
    printf("%s: version %u, %u assets, %u strings; rawfiles %u ok / %u not "
           "read; stringtables %u ok / %u not read\n  types:",
           argv[i], zone.version, zone.asset_count, zone.string_count, raw_ok,
           raw_bad, tab_ok, tab_bad);
    for (a = 0; a < 64; ++a)
      if (counts[a])
        printf(" %d:%u", a, counts[a]);
    printf("\n");
    CODOL_CloseZone(&zone);
  }
  return 0;
}
