/* Versioned, CRC-checked atomic binary disk cache for immutable 3.19 v461
 * tables and NetConstStrings. SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef V461_BIN_CACHE_H
#define V461_BIN_CACHE_H

#include "v461_ncs.h"
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define V461_CACHE_FNV64_OFFSET 14695981039346656037ULL
#define V461_CACHE_FNV64_PRIME 1099511628211ULL

/* Register codol_v461Cache cvar (default 1). */
void V461_BinCacheRegisterCvars(void);

/* 1 when binary caching is enabled, 0 when disabled (codol_v461Cache 0). */
int V461_BinCacheEnabled(void);

/* Override cache directory for standalone unit tests (NULL clears override). */
void V461_BinCacheSetTestDir(const char *dir);

/* Resolve writable binary cache directory. Returns 1 on success, 0 if none. */
int V461_BinCacheGetDir(char *out, size_t out_sz);

/* Deterministic IEEE 802.3 CRC-32 and 64-bit FNV-1a helpers. */
uint32_t V461_BinCacheCrc32(const void *data, size_t len);
uint64_t V461_BinCacheFnv64(uint64_t h, const void *data, size_t len);
uint64_t V461_BinCacheFnv64Str(uint64_t h, const char *s);
uint64_t V461_BinCacheFnv64U32(uint64_t h, uint32_t v);
uint64_t V461_BinCacheFnv64U64(uint64_t h, uint64_t v);

/* Fingerprint of the mounted 3.19 IIPS archives and/or loose base fastfiles. */
uint64_t V461_BinCacheSourceFingerprint(const v461_ncs_paths_t *paths);

/* Fingerprint one loose file (path + size + mtime), or 0 when absent. */
uint64_t V461_BinCacheFileFingerprint(const char *path);

/* Load and verify a binary cache file. Caller frees *out_buf with free().
 * Returns 1 on verified hit, 0 on miss or mismatch (fail-soft). */
int V461_BinCacheLoad(const char *filename, uint32_t magic, uint32_t schema,
                      uint64_t fingerprint, uint8_t **out_buf, size_t *out_len);

/* Atomically write a binary cache file. Returns 1 on success, 0 on failure. */
int V461_BinCacheSave(const char *filename, uint32_t magic, uint32_t schema,
                      uint64_t fingerprint, const void *buf, size_t len);

/* ---- Growable little-endian binary writer ---- */

typedef struct {
  uint8_t *data;
  size_t len;
  size_t cap;
  int failed;
} v461_bw_t;

void v461_bw_init(v461_bw_t *w, size_t initial_cap);
void v461_bw_free(v461_bw_t *w);
void v461_bw_u8(v461_bw_t *w, uint8_t v);
void v461_bw_u16(v461_bw_t *w, uint16_t v);
void v461_bw_i16(v461_bw_t *w, int16_t v);
void v461_bw_u32(v461_bw_t *w, uint32_t v);
void v461_bw_i32(v461_bw_t *w, int32_t v);
void v461_bw_bytes(v461_bw_t *w, const void *src, size_t n);
void v461_bw_str(v461_bw_t *w, const char *s);

/* ---- Bounds-checked little-endian binary reader ---- */

typedef struct {
  const uint8_t *data;
  size_t len;
  size_t pos;
  int failed;
} v461_br_t;

void v461_br_init(v461_br_t *r, const uint8_t *data, size_t len);
uint8_t v461_br_u8(v461_br_t *r);
uint16_t v461_br_u16(v461_br_t *r);
int16_t v461_br_i16(v461_br_t *r);
uint32_t v461_br_u32(v461_br_t *r);
int32_t v461_br_i32(v461_br_t *r);
const uint8_t *v461_br_bytes(v461_br_t *r, size_t n);
/* Reads length-prefixed NUL-terminated string in place; returns NULL if absent
 * or failed. */
const char *v461_br_str(v461_br_t *r, int *is_null);

#ifdef __cplusplus
}
#endif

#endif /* V461_BIN_CACHE_H */
