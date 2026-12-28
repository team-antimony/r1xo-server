/* Versioned, CRC-checked atomic binary disk cache for immutable 3.19 v461
 * tables and NetConstStrings. SPDX-License-Identifier: AGPL-3.0-or-later */
#include "v461_bin_cache.h"
#include "v461_ifs_cache.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <dirent.h>
#include <errno.h>
#include <unistd.h>
#endif

#ifdef CODOL_SERVER
#include "cvar.h"
#include "qcommon_io.h"
#include "qcommon_parsecmdline.h"
#endif

#define V461_CACHE_HDR_SIZE 24u
#define V461_CACHE_MAX_PAYLOAD (64u * 1024u * 1024u)

static char g_test_cache_dir[512];
#ifdef CODOL_SERVER
static cvar_t *g_cvar_v461_cache;
#endif

static uint32_t g_crc_tbl[256];
static int g_crc_ready;

static void crc_init(void) {
  uint32_t i;
  if (g_crc_ready)
    return;
  for (i = 0; i < 256u; ++i) {
    uint32_t c = i;
    int b;
    for (b = 0; b < 8; ++b)
      c = (c & 1u) ? ((c >> 1) ^ 0xEDB88320u) : (c >> 1);
    g_crc_tbl[i] = c;
  }
  g_crc_ready = 1;
}

uint32_t V461_BinCacheCrc32(const void *data, size_t len) {
  const uint8_t *p = (const uint8_t *)data;
  uint32_t crc = 0xFFFFFFFFu;
  size_t i;
  crc_init();
  for (i = 0; i < len; ++i)
    crc = g_crc_tbl[(crc ^ p[i]) & 0xFFu] ^ (crc >> 8);
  return ~crc;
}

uint64_t V461_BinCacheFnv64(uint64_t h, const void *data, size_t len) {
  const uint8_t *p = (const uint8_t *)data;
  size_t i;
  for (i = 0; i < len; ++i) {
    h ^= (uint64_t)p[i];
    h *= V461_CACHE_FNV64_PRIME;
  }
  return h;
}

uint64_t V461_BinCacheFnv64Str(uint64_t h, const char *s) {
  if (!s)
    s = "";
  while (*s) {
    uint8_t c = (uint8_t)tolower((unsigned char)*s++);
    h ^= (uint64_t)c;
    h *= V461_CACHE_FNV64_PRIME;
  }
  h ^= 0xFFu;
  h *= V461_CACHE_FNV64_PRIME;
  return h;
}

uint64_t V461_BinCacheFnv64U32(uint64_t h, uint32_t v) {
  uint8_t b[4];
  b[0] = (uint8_t)(v & 0xFFu);
  b[1] = (uint8_t)((v >> 8) & 0xFFu);
  b[2] = (uint8_t)((v >> 16) & 0xFFu);
  b[3] = (uint8_t)((v >> 24) & 0xFFu);
  return V461_BinCacheFnv64(h, b, sizeof(b));
}

uint64_t V461_BinCacheFnv64U64(uint64_t h, uint64_t v) {
  uint8_t b[8];
  unsigned i;
  for (i = 0; i < 8u; ++i)
    b[i] = (uint8_t)((v >> (i * 8u)) & 0xFFu);
  return V461_BinCacheFnv64(h, b, sizeof(b));
}

void V461_BinCacheRegisterCvars(void) {
#ifdef CODOL_SERVER
  Com_StartupVariable("codol_v461Cache");
  g_cvar_v461_cache = Cvar_RegisterBool(
      "codol_v461Cache", qtrue, 0,
      "1 = cache parsed 3.19 v461 tables and NetConstStrings on disk for fast "
      "boot; 0 = always re-parse from fastfiles");
#endif
}

int V461_BinCacheEnabled(void) {
#ifdef CODOL_SERVER
  const cvar_t *c =
      g_cvar_v461_cache ? g_cvar_v461_cache : Cvar_FindVar("codol_v461Cache");
  if (c && !c->boolean)
    return 0;
#endif
  return 1;
}

void V461_BinCacheSetTestDir(const char *dir) {
  if (!dir || !dir[0]) {
    g_test_cache_dir[0] = '\0';
    return;
  }
  snprintf(g_test_cache_dir, sizeof(g_test_cache_dir), "%s", dir);
}

int V461_BinCacheGetDir(char *out, size_t out_sz) {
  const char *env;
  if (!out || out_sz < 16u)
    return 0;
  if (g_test_cache_dir[0]) {
    if (snprintf(out, out_sz, "%s", g_test_cache_dir) >= (int)out_sz)
      return 0;
    return 1;
  }
  env = getenv("CODOL_V461_CACHE_DIR");
  if (env && env[0]) {
    if (snprintf(out, out_sz, "%s", env) >= (int)out_sz)
      return 0;
    return 1;
  }
#ifdef CODOL_SERVER
  {
    const cvar_t *c = Cvar_FindVar("codol_319CachePath");
    if (c && c->string[0]) {
      if (snprintf(out, out_sz, "%s/v461_bin", c->string) >= (int)out_sz)
        return 0;
      return 1;
    }
    c = Cvar_FindVar("fs_homepath");
    if (c && c->string[0]) {
      if (snprintf(out, out_sz, "%s/cache/v461_bin", c->string) >= (int)out_sz)
        return 0;
      return 1;
    }
  }
#endif
  return 0;
}

static void cache_mkdir_p(const char *dir) {
  char buf[512];
  size_t i, n;
  if (!dir || !dir[0])
    return;
  n = strlen(dir);
  if (n >= sizeof(buf))
    return;
  memcpy(buf, dir, n + 1u);
#ifdef _WIN32
  for (i = 0; i < n; ++i) {
    if (buf[i] == '/')
      buf[i] = '\\';
  }
  for (i = 1; i < n; ++i) {
    if (buf[i] == '\\') {
      if (i == 2 && buf[1] == ':')
        continue;
      buf[i] = '\0';
      CreateDirectoryA(buf, NULL);
      buf[i] = '\\';
    }
  }
  CreateDirectoryA(buf, NULL);
#else
  for (i = 1; i < n; ++i) {
    if (buf[i] == '/') {
      buf[i] = '\0';
      (void)mkdir(buf, 0755);
      buf[i] = '/';
    }
  }
  (void)mkdir(buf, 0755);
#endif
}

uint64_t V461_BinCacheFileFingerprint(const char *path) {
  struct stat st;
  uint64_t h;
  if (!path || !path[0] || stat(path, &st) != 0)
    return 0;
  h = V461_CACHE_FNV64_OFFSET;
  h = V461_BinCacheFnv64Str(h, path);
  h = V461_BinCacheFnv64U64(h, (uint64_t)st.st_size);
  h = V461_BinCacheFnv64U64(h, (uint64_t)st.st_mtime);
  return h;
}

uint64_t V461_BinCacheSourceFingerprint(const v461_ncs_paths_t *paths) {
  static const char *const base_zones[] = {
      "code_post_gfx_default_mp", "code_post_gfx_mp",
      "localized_code_post_gfx_mp", "common_marketplace_lite",
      "common_marketplace_lite1", "common_mp", "localized_common_mp"};
  uint64_t h = V461_CACHE_FNV64_OFFSET;
  uint64_t ifs_fp;
  unsigned i;

  h = V461_BinCacheFnv64Str(h, "v461_src_fp_v1");
  ifs_fp = V461_IfsArchiveFingerprint();
  h = V461_BinCacheFnv64U64(h, ifs_fp);
  if (paths) {
    h = V461_BinCacheFnv64Str(h, paths->zone_dir ? paths->zone_dir : "");
    h = V461_BinCacheFnv64Str(h, paths->map_zone_dirs ? paths->map_zone_dirs
                                                      : "");
    h = V461_BinCacheFnv64Str(h,
                              paths->usermap_dirs ? paths->usermap_dirs : "");
    for (i = 0; i < (unsigned)(sizeof(base_zones) / sizeof(base_zones[0]));
         ++i) {
      char ff[512];
      if (V461_ResolveZonePath(paths, base_zones[i], 0, ff, sizeof(ff))) {
        h = V461_BinCacheFnv64U64(h, V461_BinCacheFileFingerprint(ff));
      } else {
        h = V461_BinCacheFnv64U32(h, 0u);
      }
    }
  }
  return h ? h : 1ULL;
}

static void put_u32(uint8_t *p, uint32_t v) {
  p[0] = (uint8_t)(v & 0xFFu);
  p[1] = (uint8_t)((v >> 8) & 0xFFu);
  p[2] = (uint8_t)((v >> 16) & 0xFFu);
  p[3] = (uint8_t)((v >> 24) & 0xFFu);
}

static void put_u64(uint8_t *p, uint64_t v) {
  put_u32(p, (uint32_t)(v & 0xFFFFFFFFu));
  put_u32(p + 4, (uint32_t)((v >> 32) & 0xFFFFFFFFu));
}

static uint32_t get_u32(const uint8_t *p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
         ((uint32_t)p[3] << 24);
}

static uint64_t get_u64(const uint8_t *p) {
  return (uint64_t)get_u32(p) | ((uint64_t)get_u32(p + 4) << 32);
}

int V461_BinCacheLoad(const char *filename, uint32_t magic, uint32_t schema,
                      uint64_t fingerprint, uint8_t **out_buf,
                      size_t *out_len) {
  char dir[512], path[640];
  uint8_t hdr[V461_CACHE_HDR_SIZE];
  uint32_t f_magic, f_schema, f_len, f_crc;
  uint64_t f_fp;
  FILE *f;
  uint8_t *buf;

  if (!out_buf || !out_len)
    return 0;
  *out_buf = NULL;
  *out_len = 0;

  if (!V461_BinCacheEnabled() || !filename || !filename[0])
    return 0;
  if (!V461_BinCacheGetDir(dir, sizeof(dir)))
    return 0;
  if (snprintf(path, sizeof(path), "%s/%s", dir, filename) >= (int)sizeof(path))
    return 0;

  f = fopen(path, "rb");
  if (!f)
    return 0;
  if (fread(hdr, 1, sizeof(hdr), f) != sizeof(hdr)) {
    fclose(f);
    return 0;
  }

  f_magic = get_u32(hdr + 0);
  f_schema = get_u32(hdr + 4);
  f_fp = get_u64(hdr + 8);
  f_len = get_u32(hdr + 16);
  f_crc = get_u32(hdr + 20);

  if (f_magic != magic || f_schema != schema || f_fp != fingerprint ||
      f_len == 0u || f_len > V461_CACHE_MAX_PAYLOAD) {
    fclose(f);
    return 0;
  }

  buf = (uint8_t *)malloc((size_t)f_len);
  if (!buf) {
    fclose(f);
    return 0;
  }
  if (fread(buf, 1, (size_t)f_len, f) != (size_t)f_len) {
    free(buf);
    fclose(f);
    return 0;
  }
  /* Reject trailing garbage beyond declared payload length. */
  if (fgetc(f) != EOF) {
    free(buf);
    fclose(f);
    return 0;
  }
  fclose(f);

  if (V461_BinCacheCrc32(buf, (size_t)f_len) != f_crc) {
    free(buf);
    return 0;
  }

  *out_buf = buf;
  *out_len = (size_t)f_len;
  return 1;
}

static void prune_stale_singleton_caches(const char *dir,
                                         const char *keep_filename) {
  static const char *const prefixes[] = {"v461_attach_", "v461_tables_",
                                         "v461_ncs_base_"};
  const char *matched_prefix = NULL;
  size_t prefix_len = 0, i;
  char full[640];

  if (!dir || !dir[0] || !keep_filename || !keep_filename[0])
    return;
  for (i = 0; i < sizeof(prefixes) / sizeof(prefixes[0]); ++i) {
    size_t plen = strlen(prefixes[i]);
    if (strncmp(keep_filename, prefixes[i], plen) == 0) {
      matched_prefix = prefixes[i];
      prefix_len = plen;
      break;
    }
  }
  if (!matched_prefix)
    return;

#ifdef _WIN32
  {
    char pattern[640];
    WIN32_FIND_DATAA fd;
    HANDLE h;
    (void)prefix_len;
    if (snprintf(pattern, sizeof(pattern), "%s\\%s*.bin", dir,
                 matched_prefix) >= (int)sizeof(pattern))
      return;
    h = FindFirstFileA(pattern, &fd);
    if (h == INVALID_HANDLE_VALUE)
      return;
    do {
      if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)
        continue;
      if (_stricmp(fd.cFileName, keep_filename) == 0)
        continue;
      if (snprintf(full, sizeof(full), "%s\\%s", dir, fd.cFileName) <
          (int)sizeof(full)) {
        DeleteFileA(full);
      }
    } while (FindNextFileA(h, &fd));
    FindClose(h);
  }
#else
  {
    DIR *dp = opendir(dir);
    struct dirent *de;
    if (!dp)
      return;
    while ((de = readdir(dp)) != NULL) {
      size_t nlen = strlen(de->d_name);
      if (nlen < prefix_len + 4u)
        continue;
      if (strncmp(de->d_name, matched_prefix, prefix_len) != 0)
        continue;
      if (strcmp(de->d_name + nlen - 4u, ".bin") != 0)
        continue;
      if (strcmp(de->d_name, keep_filename) == 0)
        continue;
      if (snprintf(full, sizeof(full), "%s/%s", dir, de->d_name) <
          (int)sizeof(full)) {
        remove(full);
      }
    }
    closedir(dp);
  }
#endif
}

int V461_BinCacheSave(const char *filename, uint32_t magic, uint32_t schema,
                      uint64_t fingerprint, const void *buf, size_t len) {
  char dir[512], path[640], tmp[704];
  uint8_t hdr[V461_CACHE_HDR_SIZE];
  FILE *f;
  unsigned long uniq1, uniq2;

  if (!V461_BinCacheEnabled() || !filename || !filename[0] || !buf ||
      len == 0u || len > V461_CACHE_MAX_PAYLOAD)
    return 0;
  if (!V461_BinCacheGetDir(dir, sizeof(dir)))
    return 0;
  cache_mkdir_p(dir);

  if (snprintf(path, sizeof(path), "%s/%s", dir, filename) >= (int)sizeof(path))
    return 0;

#ifdef _WIN32
  uniq1 = (unsigned long)GetCurrentProcessId();
  uniq2 = (unsigned long)GetTickCount();
#else
  uniq1 = (unsigned long)getpid();
  uniq2 = (unsigned long)len;
#endif
  if (snprintf(tmp, sizeof(tmp), "%s.%lu.%lu.tmp", path, uniq1, uniq2) >=
      (int)sizeof(tmp))
    return 0;

  put_u32(hdr + 0, magic);
  put_u32(hdr + 4, schema);
  put_u64(hdr + 8, fingerprint);
  put_u32(hdr + 16, (uint32_t)len);
  put_u32(hdr + 20, V461_BinCacheCrc32(buf, len));

  f = fopen(tmp, "wb");
  if (!f)
    return 0;
  if (fwrite(hdr, 1, sizeof(hdr), f) != sizeof(hdr) ||
      fwrite(buf, 1, len, f) != len) {
    fclose(f);
    remove(tmp);
    return 0;
  }
  if (fclose(f) != 0) {
    remove(tmp);
    return 0;
  }

#ifdef _WIN32
  if (!MoveFileExA(tmp, path, MOVEFILE_REPLACE_EXISTING)) {
    DeleteFileA(tmp);
    return 0;
  }
#else
  if (rename(tmp, path) != 0) {
    remove(tmp);
    return 0;
  }
#endif
  prune_stale_singleton_caches(dir, filename);
  return 1;
}

/* ---- Writer / Reader ---- */

void v461_bw_init(v461_bw_t *w, size_t initial_cap) {
  memset(w, 0, sizeof(*w));
  if (initial_cap) {
    w->data = (uint8_t *)malloc(initial_cap);
    if (w->data)
      w->cap = initial_cap;
    else
      w->failed = 1;
  }
}

void v461_bw_free(v461_bw_t *w) {
  free(w->data);
  memset(w, 0, sizeof(*w));
}

static int bw_reserve(v461_bw_t *w, size_t extra) {
  size_t need, ncap;
  uint8_t *nb;
  if (w->failed)
    return 0;
  if (extra > SIZE_MAX - w->len) {
    w->failed = 1;
    return 0;
  }
  need = w->len + extra;
  if (need <= w->cap)
    return 1;
  ncap = w->cap ? w->cap : 4096u;
  while (ncap < need) {
    if (ncap > SIZE_MAX / 2u) {
      ncap = need;
      break;
    }
    ncap *= 2u;
  }
  nb = (uint8_t *)realloc(w->data, ncap);
  if (!nb) {
    w->failed = 1;
    return 0;
  }
  w->data = nb;
  w->cap = ncap;
  return 1;
}

void v461_bw_u8(v461_bw_t *w, uint8_t v) {
  if (!bw_reserve(w, 1u))
    return;
  w->data[w->len++] = v;
}

void v461_bw_u16(v461_bw_t *w, uint16_t v) {
  if (!bw_reserve(w, 2u))
    return;
  w->data[w->len++] = (uint8_t)(v & 0xFFu);
  w->data[w->len++] = (uint8_t)((v >> 8) & 0xFFu);
}

void v461_bw_i16(v461_bw_t *w, int16_t v) { v461_bw_u16(w, (uint16_t)v); }

void v461_bw_u32(v461_bw_t *w, uint32_t v) {
  if (!bw_reserve(w, 4u))
    return;
  put_u32(w->data + w->len, v);
  w->len += 4u;
}

void v461_bw_i32(v461_bw_t *w, int32_t v) { v461_bw_u32(w, (uint32_t)v); }

void v461_bw_bytes(v461_bw_t *w, const void *src, size_t n) {
  if (!n)
    return;
  if (!bw_reserve(w, n))
    return;
  memcpy(w->data + w->len, src, n);
  w->len += n;
}

void v461_bw_str(v461_bw_t *w, const char *s) {
  size_t n;
  if (!s) {
    v461_bw_u32(w, 0xFFFFFFFFu);
    return;
  }
  n = strlen(s);
  if (n > 0x7FFFFFFEu) {
    w->failed = 1;
    return;
  }
  v461_bw_u32(w, (uint32_t)n);
  if (n > 0u)
    v461_bw_bytes(w, s, n);
  v461_bw_u8(w, 0u);
}

void v461_br_init(v461_br_t *r, const uint8_t *data, size_t len) {
  r->data = data;
  r->len = len;
  r->pos = 0;
  r->failed = 0;
}

uint8_t v461_br_u8(v461_br_t *r) {
  if (r->failed || r->pos + 1u > r->len) {
    r->failed = 1;
    return 0;
  }
  return r->data[r->pos++];
}

uint16_t v461_br_u16(v461_br_t *r) {
  uint16_t v;
  if (r->failed || r->pos + 2u > r->len) {
    r->failed = 1;
    return 0;
  }
  v = (uint16_t)r->data[r->pos] | ((uint16_t)r->data[r->pos + 1] << 8);
  r->pos += 2u;
  return v;
}

int16_t v461_br_i16(v461_br_t *r) { return (int16_t)v461_br_u16(r); }

uint32_t v461_br_u32(v461_br_t *r) {
  uint32_t v;
  if (r->failed || r->pos + 4u > r->len) {
    r->failed = 1;
    return 0;
  }
  v = get_u32(r->data + r->pos);
  r->pos += 4u;
  return v;
}

int32_t v461_br_i32(v461_br_t *r) { return (int32_t)v461_br_u32(r); }

const uint8_t *v461_br_bytes(v461_br_t *r, size_t n) {
  const uint8_t *p;
  if (r->failed || n > r->len - r->pos) {
    r->failed = 1;
    return NULL;
  }
  p = r->data + r->pos;
  r->pos += n;
  return p;
}

const char *v461_br_str(v461_br_t *r, int *is_null) {
  uint32_t n;
  const uint8_t *p;
  if (is_null)
    *is_null = 0;
  n = v461_br_u32(r);
  if (r->failed)
    return NULL;
  if (n == 0xFFFFFFFFu) {
    if (is_null)
      *is_null = 1;
    return NULL;
  }
  if ((size_t)n + 1u > r->len - r->pos) {
    r->failed = 1;
    return NULL;
  }
  p = r->data + r->pos;
  r->pos += (size_t)n + 1u;
  if (p[n] != 0u) {
    r->failed = 1;
    return NULL;
  }
  return (const char *)p;
}
