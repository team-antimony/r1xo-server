/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Unit tests for v461_bin_cache: atomic round-trip, CRC-32 corruption,
 * magic/schema/fingerprint invalidation, and writer/reader edge cases. */

#include "v461_bin_cache.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <sys/stat.h>
#include <unistd.h>
#endif

static int g_failures;

/* Minimal stubs for standalone unit test linkage. */
uint64_t V461_IfsArchiveFingerprint(void) { return 0xCAFEBABE12345678ULL; }
int V461_ResolveZonePath(const v461_ncs_paths_t *paths, const char *zone_name,
                         int include_map_dir, char *out, size_t out_sz) {
  (void)paths;
  (void)zone_name;
  (void)include_map_dir;
  if (out && out_sz)
    out[0] = '\0';
  return 0;
}

#define CHECK(cond, msg)                                                       \
  do {                                                                         \
    if (!(cond)) {                                                             \
      fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, (msg));        \
      ++g_failures;                                                            \
    }                                                                          \
  } while (0)

static void make_temp_dir(char *out, size_t out_sz) {
#ifdef _WIN32
  char base[MAX_PATH];
  DWORD n = GetTempPathA((DWORD)sizeof(base), base);
  if (!n || n >= sizeof(base))
    strcpy(base, ".");
  snprintf(out, out_sz, "%s\\r1_v461_cache_test_%lu", base,
           (unsigned long)GetCurrentProcessId());
  CreateDirectoryA(out, NULL);
#else
  snprintf(out, out_sz, "/tmp/r1_v461_cache_test_%d", (int)getpid());
  mkdir(out, 0755);
#endif
}

static void remove_file(const char *dir, const char *name) {
  char path[640];
  snprintf(path, sizeof(path), "%s/%s", dir, name);
  remove(path);
}

static void test_writer_reader(void) {
  v461_bw_t w;
  v461_br_t r;
  int is_null = 0;
  const char *s1, *s2, *s3;
  const uint8_t blob[5] = {0xDE, 0xAD, 0xBE, 0xEF, 0x42};
  const uint8_t *rb;

  v461_bw_init(&w, 8); /* force growth */
  v461_bw_u8(&w, 0xA5);
  v461_bw_u16(&w, 0x1234);
  v461_bw_i16(&w, -12345);
  v461_bw_u32(&w, 0x89ABCDEFu);
  v461_bw_i32(&w, -987654321);
  v461_bw_bytes(&w, blob, sizeof(blob));
  v461_bw_str(&w, "hello_v461");
  v461_bw_str(&w, "");
  v461_bw_str(&w, NULL);
  CHECK(!w.failed, "writer did not fail");

  v461_br_init(&r, w.data, w.len);
  CHECK(v461_br_u8(&r) == 0xA5, "u8 round-trip");
  CHECK(v461_br_u16(&r) == 0x1234, "u16 round-trip");
  CHECK(v461_br_i16(&r) == -12345, "i16 round-trip");
  CHECK(v461_br_u32(&r) == 0x89ABCDEFu, "u32 round-trip");
  CHECK(v461_br_i32(&r) == -987654321, "i32 round-trip");
  rb = v461_br_bytes(&r, sizeof(blob));
  CHECK(rb && memcmp(rb, blob, sizeof(blob)) == 0, "bytes round-trip");

  s1 = v461_br_str(&r, &is_null);
  CHECK(!is_null && s1 && strcmp(s1, "hello_v461") == 0, "non-empty str");
  s2 = v461_br_str(&r, &is_null);
  CHECK(!is_null && s2 && strcmp(s2, "") == 0, "empty str");
  s3 = v461_br_str(&r, &is_null);
  CHECK(is_null && s3 == NULL, "null str");
  CHECK(!r.failed && r.pos == r.len, "exact EOF");

  /* Reading past EOF must set failed flag cleanly. */
  (void)v461_br_u8(&r);
  CHECK(r.failed, "over-read marks reader failed");

  v461_bw_free(&w);
}

static void test_disk_roundtrip_and_invalidation(void) {
  char dir[512];
  char full[640];
  const char *fname = "test_roundtrip.bin";
  const uint32_t magic = 0x54535431u;
  const uint32_t schema = 7u;
  const uint64_t fp = 0x1122334455667788ULL;
  uint8_t payload[257];
  uint8_t *loaded = NULL;
  size_t loaded_len = 0;
  size_t i;
  FILE *f;

  for (i = 0; i < sizeof(payload); ++i)
    payload[i] = (uint8_t)((i * 37u + 13u) & 0xFFu);

  make_temp_dir(dir, sizeof(dir));
  V461_BinCacheSetTestDir(dir);
  remove_file(dir, fname);

  /* Miss before save. */
  CHECK(!V461_BinCacheLoad(fname, magic, schema, fp, &loaded, &loaded_len),
        "miss when file absent");

  /* Save and hit. */
  CHECK(V461_BinCacheSave(fname, magic, schema, fp, payload, sizeof(payload)),
        "atomic save succeeds");
  CHECK(V461_BinCacheLoad(fname, magic, schema, fp, &loaded, &loaded_len),
        "verified load succeeds");
  CHECK(loaded && loaded_len == sizeof(payload) &&
            memcmp(loaded, payload, sizeof(payload)) == 0,
        "payload byte-identical");
  free(loaded);
  loaded = NULL;

  /* Wrong magic, schema, or fingerprint must fail-soft. */
  CHECK(!V461_BinCacheLoad(fname, magic ^ 1u, schema, fp, &loaded, &loaded_len),
        "magic mismatch rejected");
  CHECK(!V461_BinCacheLoad(fname, magic, schema + 1u, fp, &loaded, &loaded_len),
        "schema mismatch rejected");
  CHECK(!V461_BinCacheLoad(fname, magic, schema, fp ^ 0x100ULL, &loaded,
                           &loaded_len),
        "fingerprint mismatch rejected");

  /* Flip 1 bit in the payload on disk -> CRC32 must reject. */
  snprintf(full, sizeof(full), "%s/%s", dir, fname);
  f = fopen(full, "r+b");
  CHECK(f != NULL, "reopen cache file for corruption test");
  if (f) {
    int c;
    fseek(f, 30, SEEK_SET);
    c = fgetc(f);
    fseek(f, 30, SEEK_SET);
    fputc(c ^ 0x01, f);
    fclose(f);
  }
  CHECK(!V461_BinCacheLoad(fname, magic, schema, fp, &loaded, &loaded_len),
        "1-bit payload corruption rejected by CRC32");

  /* Truncated file must fail-soft. */
  f = fopen(full, "wb");
  if (f) {
    fwrite("short", 1, 5, f);
    fclose(f);
  }
  CHECK(!V461_BinCacheLoad(fname, magic, schema, fp, &loaded, &loaded_len),
        "truncated cache file rejected");

  /* Saving a new singleton cache must prune stale siblings with the same
   * singleton prefix while leaving per-map caches untouched. */
  {
    const char *old_tbl = "v461_tables_0000000000000001.bin";
    const char *new_tbl = "v461_tables_0000000000000002.bin";
    const char *map_ncs = "v461_ncs_mp_nuked_0000000000000001.bin";
    CHECK(V461_BinCacheSave(old_tbl, magic, schema, fp, payload, sizeof(payload)),
          "save old singleton table cache");
    CHECK(V461_BinCacheSave(map_ncs, magic, schema, fp, payload, sizeof(payload)),
          "save per-map ncs cache");
    CHECK(V461_BinCacheSave(new_tbl, magic, schema, fp, payload, sizeof(payload)),
          "save new singleton table cache");
    CHECK(!V461_BinCacheLoad(old_tbl, magic, schema, fp, &loaded, &loaded_len),
          "stale singleton table cache pruned");
    CHECK(V461_BinCacheLoad(new_tbl, magic, schema, fp, &loaded, &loaded_len),
          "new singleton table cache kept");
    free(loaded);
    loaded = NULL;
    CHECK(V461_BinCacheLoad(map_ncs, magic, schema, fp, &loaded, &loaded_len),
          "per-map ncs cache untouched by singleton pruning");
    free(loaded);
    loaded = NULL;
    remove_file(dir, new_tbl);
    remove_file(dir, map_ncs);
  }

  remove_file(dir, fname);
  V461_BinCacheSetTestDir(NULL);
#ifdef _WIN32
  RemoveDirectoryA(dir);
#else
  rmdir(dir);
#endif
}

int main(void) {
  test_writer_reader();
  test_disk_roundtrip_and_invalidation();
  if (g_failures) {
    fprintf(stderr, "test_codol_v461_cache: %d failure(s)\n", g_failures);
    return 1;
  }
  printf("test_codol_v461_cache: ALL PASS\n");
  return 0;
}
