/* CoD Online 3.19.26.22 native type-44 (NetConstStrings) loader & configstring
 * builder. SPDX-License-Identifier: AGPL-3.0-or-later */
#include "v461_ncs.h"
#include "v461_bin_cache.h"
#include "v461_mode_zones.h"
#include "codol_assets.h"
#include "codol_load_blocks.h"
#include <ctype.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#ifdef CODOL_SERVER
#include "codol_client_crypto.h"
#include "codol_iwd_crypto.h"
#include "cvar.h"
#include "qcommon_io.h"
#include "sys_main.h"
#include "v461_ifs_cache.h"
#endif

/* 3.19 EA319_NCS_LAYOUT (0xDA9808): {base, capacity, offset, name} for
 * categories 0..22 */
static const v461_ncs_layout_t g_ncs_layout[V461_NCS_CAT_COUNT] = {
    {2568u, 1024u, 1u, "mdl"},             /*  0 */
    {4872u, 1024u, 1u, "mat"},             /*  1 */
    {3592u, 32u, 1u, "veh"},               /*  2 */
    {4136u, 512u, 1u, "vfx"},              /*  3 */
    {952u, 1500u, 1u, "loc"},              /*  4 */
    {12761u, 0u, 0u, "snd"},               /*  5 */
    {3624u, 512u, 1u, "snl"},              /*  6 */
    {4792u, 16u, 1u, "shk"},               /*  7 */
    {4808u, 64u, 0u, "mnu"},               /*  8 */
    {5896u, 64u, 1u, "tag"},               /*  9 */
    {11797u, 16u, 1u, "hic"},              /* 10 */
    {11813u, 48u, 1u, "mic"},              /* 11 */
    {2564u, 4u, 1u, "sel"},                /* 12 */
    {5960u, 1700u, 1u, "wep"},             /* 13 */
    {856u, 96u, 0u, "hnt"},                /* 14 */
    {12761u, 0u, 0u, "fxt"},               /* 15 */
    {11862u, 384u, 1u, "ntk"},             /* 16 */
    {7660u, 9u, 1u, "sts"},                /* 17 */
    {7670u, 4096u, 0u, "ani"},             /* 18 */
    {11765u, 32u, 0u, "atr"},              /* 19 */
    {24u, 320u, 0u, "codinfo_dvar"},       /* 20 */
    {344u, 320u, 0u, "codinfovalue_dvar"}, /* 21 */
    {12761u, 0u, 0u, "network_dvar"}       /* 22 */
};

typedef struct {
  char **items;
  unsigned count;
  unsigned cap;
} cat_list_t;

typedef struct {
  cat_list_t cats[V461_NCS_CAT_COUNT];
  uint8_t cstypes[V461_CS_COUNT];
  int loaded;
  char zone_dir[260];
  char cat_name[32];
  char map_name[64];
  char session_map[64];
  char mod_ff[260];
} v461_ncs_state_t;

static v461_ncs_state_t g_base_state; /* cached base common zones */
static v461_ncs_state_t g_live_state; /* base + gametype + map */
static unsigned g_live_gen;

#define V461_NCS_CACHE_MAGIC 0x4E435334u /* "NCS4" */
#define V461_NCS_CACHE_SCHEMA 2u

static void free_state(v461_ncs_state_t *st);
static void rebuild_cstypes(v461_ncs_state_t *st);

static int ncs_serialize(const v461_ncs_state_t *st, v461_bw_t *w) {
  unsigned c, i;
  v461_bw_u32(w, (uint32_t)V461_NCS_CAT_COUNT);
  for (c = 0; c < V461_NCS_CAT_COUNT; ++c) {
    v461_bw_u32(w, (uint32_t)st->cats[c].count);
    for (i = 0; i < st->cats[c].count; ++i)
      v461_bw_str(w, st->cats[c].items[i]);
  }
  return !w->failed;
}

static int ncs_deserialize(v461_ncs_state_t *st, const uint8_t *buf,
                           size_t len) {
  v461_br_t r;
  uint32_t cat_cnt, c, i;

  v461_br_init(&r, buf, len);
  cat_cnt = v461_br_u32(&r);
  if (r.failed || cat_cnt != V461_NCS_CAT_COUNT)
    return 0;

  free_state(st);
  for (c = 0; c < V461_NCS_CAT_COUNT; ++c) {
    uint32_t n = v461_br_u32(&r);
    if (r.failed || n > 16384u) {
      free_state(st);
      return 0;
    }
    if (n > 0u) {
      st->cats[c].items = (char **)calloc(n, sizeof(char *));
      if (!st->cats[c].items) {
        free_state(st);
        return 0;
      }
      st->cats[c].cap = n;
      for (i = 0; i < n; ++i) {
        int is_null = 0;
        const char *s = v461_br_str(&r, &is_null);
        size_t slen;
        if (r.failed || is_null || !s) {
          free_state(st);
          return 0;
        }
        slen = strlen(s) + 1u;
        st->cats[c].items[i] = (char *)malloc(slen);
        if (!st->cats[c].items[i]) {
          free_state(st);
          return 0;
        }
        memcpy(st->cats[c].items[i], s, slen);
        st->cats[c].count++;
      }
    }
  }
  if (r.failed || r.pos != len) {
    free_state(st);
    return 0;
  }
  rebuild_cstypes(st);
  st->loaded = 1;
  return 1;
}

static uint32_t rd_u32(const uint8_t *p) {
  uint32_t v;
  memcpy(&v, p, 4);
  return v;
}

static int ci_strcmp(const char *a, const char *b) {
  unsigned char ca, cb;
  for (;;) {
    ca = (unsigned char)tolower((unsigned char)*a++);
    cb = (unsigned char)tolower((unsigned char)*b++);
    if (ca != cb)
      return (int)ca - (int)cb;
    if (!ca)
      return 0;
  }
}

static void free_state(v461_ncs_state_t *st) {
  unsigned c, i;
  for (c = 0; c < V461_NCS_CAT_COUNT; ++c) {
    for (i = 0; i < st->cats[c].count; ++i)
      free(st->cats[c].items[i]);
    free(st->cats[c].items);
    st->cats[c].items = NULL;
    st->cats[c].count = 0;
    st->cats[c].cap = 0;
  }
  memset(st->cstypes, 255, sizeof(st->cstypes));
  st->loaded = 0;
}

static int copy_state(v461_ncs_state_t *dst, const v461_ncs_state_t *src) {
  unsigned c, i;
  free_state(dst);
  memcpy(dst->cstypes, src->cstypes, sizeof(dst->cstypes));
  snprintf(dst->zone_dir, sizeof(dst->zone_dir), "%s", src->zone_dir);
  snprintf(dst->cat_name, sizeof(dst->cat_name), "%s", src->cat_name);
  snprintf(dst->map_name, sizeof(dst->map_name), "%s", src->map_name);
  snprintf(dst->session_map, sizeof(dst->session_map), "%s", src->session_map);
  snprintf(dst->mod_ff, sizeof(dst->mod_ff), "%s", src->mod_ff);
  for (c = 0; c < V461_NCS_CAT_COUNT; ++c) {
    unsigned n = src->cats[c].count;
    if (!n)
      continue;
    dst->cats[c].items = (char **)calloc(n, sizeof(char *));
    if (!dst->cats[c].items) {
      free_state(dst);
      return 0;
    }
    dst->cats[c].cap = n;
    for (i = 0; i < n; ++i) {
      size_t len = strlen(src->cats[c].items[i]) + 1u;
      dst->cats[c].items[i] = (char *)malloc(len);
      if (!dst->cats[c].items[i]) {
        free_state(dst);
        return 0;
      }
      memcpy(dst->cats[c].items[i], src->cats[c].items[i], len);
      dst->cats[c].count++;
    }
  }
  dst->loaded = src->loaded;
  return 1;
}

static int cat_append_unique(v461_ncs_state_t *st, unsigned cat,
                             const char *str) {
  cat_list_t *list;
  unsigned i;
  if (cat >= V461_NCS_CAT_COUNT || !str)
    return 0;
  list = &st->cats[cat];
  for (i = 0; i < list->count; ++i) {
    if (ci_strcmp(list->items[i], str) == 0)
      return 1;
  }
  if (list->count == list->cap) {
    unsigned ncap = list->cap ? list->cap * 2u : 64u;
    char **nitems = (char **)realloc(list->items, ncap * sizeof(char *));
    if (!nitems)
      return 0;
    list->items = nitems;
    list->cap = ncap;
  }
  {
    size_t len = strlen(str) + 1u;
    char *copy = (char *)malloc(len);
    if (!copy)
      return 0;
    memcpy(copy, str, len);
    list->items[list->count++] = copy;
  }
  return 1;
}

static void rebuild_cstypes(v461_ncs_state_t *st) {
  unsigned c, i;
  memset(st->cstypes, 255, sizeof(st->cstypes));
  /* 3.19 sub_662A50 registers 165 constant CVAR_CODINFO dvars at 24..188 (cat
   * 20) and their values at 344..508 (cat 21) before walking zone type-44
   * assets. */
  for (i = 0; i < 165u; ++i) {
    st->cstypes[24u + i] = (uint8_t)V461_CAT_CODINFO_DVAR;
    st->cstypes[344u + i] = (uint8_t)V461_CAT_CODINFOVALUE_DVAR;
  }
  for (c = 0; c < V461_NCS_CAT_COUNT; ++c) {
    const v461_ncs_layout_t *lay = &g_ncs_layout[c];
    if (lay->base >= V461_CS_COUNT)
      continue;
    for (i = 0; i < st->cats[c].count; ++i) {
      uint32_t slot = lay->base + lay->offset + i;
      if (slot < V461_CS_COUNT)
        st->cstypes[slot] = (uint8_t)c;
    }
  }
}

static const char *v461_resolve_str_ptr(const codol_load_blocks_t *blocks,
                                        uint32_t ptr) {
  uint32_t blk, off;
  const char *s;
  if (!blocks || ptr == 0 || ptr == V461_PTR_INLINE)
    return NULL;
  blk = ptr >> 28;
  off = ptr & 0x0FFFFFFFu;
  if (blk >= 8u || off == 0u || !blocks->data[blk])
    return NULL;
  off -= 1u;
  if (off >= blocks->written[blk])
    return NULL;
  s = (const char *)(blocks->data[blk] + off);
  if (!memchr(s, 0, blocks->written[blk] - off))
    return NULL;
  return s;
}

static int parse_ncs_asset_into(v461_ncs_state_t *st,
                                const codol_asset_t *asset,
                                const codol_load_blocks_t *blocks) {
  v461_ncs_header_t hdr;
  size_t pos;
  uint32_t i;
  const uint8_t *ptrs;

  if (!asset || !asset->data || asset->size < sizeof(hdr))
    return 0;
  memcpy(&hdr, asset->data, sizeof(hdr));
  if (hdr.category >= V461_NCS_CAT_COUNT)
    return 0;
  pos = sizeof(hdr);
  if (hdr.name_ptr == V461_PTR_INLINE) {
    const void *nul = memchr(asset->data + pos, 0, asset->size - pos);
    if (!nul)
      return 0;
    pos = (size_t)((const uint8_t *)nul - asset->data) + 1u;
  }
  if (hdr.strings_ptr != V461_PTR_INLINE || hdr.count == 0)
    return 1;
  if ((size_t)hdr.count > (asset->size - pos) / 4u)
    return 0;
  ptrs = asset->data + pos;
  pos += (size_t)hdr.count * 4u;
  for (i = 0; i < hdr.count; ++i) {
    uint32_t p = rd_u32(ptrs + 4u * i);
    if (p == V461_PTR_INLINE) {
      const char *s = (const char *)(asset->data + pos);
      const void *nul = memchr(s, 0, asset->size - pos);
      if (!nul)
        return 0;
      cat_append_unique(st, hdr.category, s);
      pos = (size_t)((const uint8_t *)nul - asset->data) + 1u;
    } else if (p != 0u) {
      const char *s = v461_resolve_str_ptr(blocks, p);
      if (s)
        cat_append_unique(st, hdr.category, s);
    }
  }
  return 1;
}

static int file_exists(const char *path) {
  struct stat st;
  return path && path[0] && stat(path, &st) == 0;
}

static int resolve_in_semicolon_list(const char *list, const char *sub_fmt,
                                     const char *name, char *out,
                                     size_t out_sz) {
  const char *s = list;
  while (s && *s) {
    const char *end = strchr(s, ';');
    size_t len = end ? (size_t)(end - s) : strlen(s);
    if (len > 0) {
      int n;
      if (sub_fmt)
        n = snprintf(out, out_sz, "%.*s/%s/%s.ff", (int)len, s, name, name);
      else
        n = snprintf(out, out_sz, "%.*s/%s.ff", (int)len, s, name);
      if (n > 0 && (size_t)n < out_sz && file_exists(out))
        return 1;
    }
    s = end ? end + 1 : NULL;
  }
  return 0;
}

int V461_ResolveZonePath(const v461_ncs_paths_t *paths, const char *zone_name,
                         int is_map_zone, char *out, size_t out_sz) {
  if (!paths || !zone_name || !zone_name[0])
    return 0;
  if (is_map_zone && paths->usermap_dirs && paths->usermap_dirs[0]) {
    if (resolve_in_semicolon_list(paths->usermap_dirs, "user", zone_name, out,
                                  out_sz))
      return 1;
  }
  if (paths->zone_dir && paths->zone_dir[0]) {
    int n = snprintf(out, out_sz, "%s/%s.ff", paths->zone_dir, zone_name);
    if (n > 0 && (size_t)n < out_sz && file_exists(out))
      return 1;
  }
  if (is_map_zone && paths->map_zone_dirs && paths->map_zone_dirs[0]) {
    if (resolve_in_semicolon_list(paths->map_zone_dirs, NULL, zone_name, out,
                                  out_sz))
      return 1;
  }
  return 0;
}

int V461_PathsHaveZones(const v461_ncs_paths_t *paths) {
  if (!paths)
    return 0;
  if (paths->zone_dir && paths->zone_dir[0])
    return 1;
  return V461_IfsIsConfigured();
}

int V461_OpenZone(const v461_ncs_paths_t *paths, const char *zone_name,
                  int is_map_zone, codol_zone_t *out) {
  char ff[512];
  const char *exe;
  uint8_t *image = NULL;
  size_t length = 0;
  int ok;

  if (!paths || !zone_name || !zone_name[0] || !out)
    return 0;
  exe = paths->client_exe ? paths->client_exe : "";

  /* Base/startup zones (code_post_gfx_mp, common_mp, common_marketplace_lite):
   * match CODOL_LoadStartupArchives by preferring IIPS when configured, so
   * stale or non-3.19 loose .ff files in client_shipRetail\chinese\ cannot
   * shadow the patched IIPS archives. */
  if (!is_map_zone && exe[0] && V461_IfsIsConfigured() &&
      V461_IfsReadZoneImage(zone_name, &image, &length)) {
    ok = CODOL_OpenFastFileImageOwned(out, image, length, exe);
    image = NULL;
    length = 0;
    if (ok && out->version == V461_FF_VERSION)
      return 1;
    if (ok)
      CODOL_CloseZone(out);
  }

  if (V461_ResolveZonePath(paths, zone_name, is_map_zone, ff, sizeof(ff))) {
    if (CODOL_OpenFastFile(out, ff, exe)) {
      if (out->version == V461_FF_VERSION)
        return 1;
      CODOL_CloseZone(out);
    }
    /* Loose file failed to open or is not a 3.19 (v461) fastfile; fall back
     * to IIPS instead of failing with a shadowed zone. */
  }

  if (!exe[0] || !V461_IfsReadZoneImage(zone_name, &image, &length))
    return 0;
  ok = CODOL_OpenFastFileImageOwned(out, image, length, exe);
  if (ok && out->version != V461_FF_VERSION) {
    CODOL_CloseZone(out);
    return 0;
  }
  return ok;
}

static int apply_zone_ncs(v461_ncs_state_t *st, codol_zone_t *z) {
  codol_load_blocks_t blocks;
  unsigned i, failed_asset = 0;
  int have_blocks = 0;
  int has_ncs = 0;

  memset(&blocks, 0, sizeof(blocks));

  for (i = 0; i < z->asset_count; ++i) {
    codol_asset_t a;
    if (!CODOL_ZoneAsset(z, i, &a))
      break;
    if (a.type == V461_ASSET_NETCONSTSTR) {
      has_ncs = 1;
      break;
    }
  }

  if (has_ncs) {
    if (CODOL_ReplayZone(z, &blocks, &failed_asset)) {
      have_blocks = 1;
    } else if (CODOL_BeginZoneReplay(z, &blocks)) {
      have_blocks = 1;
      for (i = 0; i < z->asset_count; ++i) {
        if (CODOL_ReplayZoneAsset(z, i, &blocks) != 1)
          break;
      }
    }
    for (i = 0; i < z->asset_count; ++i) {
      codol_asset_t a;
      if (!CODOL_ZoneAsset(z, i, &a))
        break;
      if (a.type == V461_ASSET_NETCONSTSTR)
        parse_ncs_asset_into(st, &a, have_blocks ? &blocks : NULL);
    }
  }
  if (have_blocks)
    CODOL_FreeLoadBlocks(&blocks);
  return 1; /* opening zone succeeded even if usermap omitted type 44 */
}

static int build_base_common(const v461_ncs_paths_t *paths) {
  static const char *const base_zones[] = {"code_post_gfx_default_mp",
                                           "code_post_gfx_mp",
                                           "localized_code_post_gfx_mp",
                                           "common_marketplace_lite",
                                           "common_marketplace_lite1",
                                           "localized_common_marketplace_lite",
                                           "common_mp",
                                           "localized_common_mp"};
  unsigned i;
  int any = 0;

  if (g_base_state.loaded && paths->zone_dir &&
      strcmp(g_base_state.zone_dir, paths->zone_dir) == 0) {
    return 1;
  }

  free_state(&g_base_state);
  snprintf(g_base_state.zone_dir, sizeof(g_base_state.zone_dir), "%s",
           paths->zone_dir ? paths->zone_dir : "");

  {
    uint64_t src_fp = V461_BinCacheSourceFingerprint(paths);
    char cname[64];
    uint8_t *cbuf = NULL;
    size_t clen = 0;
    snprintf(cname, sizeof(cname), "v461_ncs_base_%016" PRIx64 ".bin", src_fp);
    if (V461_BinCacheLoad(cname, V461_NCS_CACHE_MAGIC, V461_NCS_CACHE_SCHEMA,
                          src_fp, &cbuf, &clen)) {
      int ok = ncs_deserialize(&g_base_state, cbuf, clen);
      free(cbuf);
      if (ok) {
        snprintf(g_base_state.zone_dir, sizeof(g_base_state.zone_dir), "%s",
                 paths->zone_dir ? paths->zone_dir : "");
        return 1;
      }
    }
  }

  for (i = 0; i < (unsigned)(sizeof(base_zones) / sizeof(base_zones[0])); ++i) {
    codol_zone_t z;
    memset(&z, 0, sizeof(z));
    if (V461_OpenZone(paths, base_zones[i], 0, &z)) {
      if (apply_zone_ncs(&g_base_state, &z))
        any = 1;
      CODOL_CloseZone(&z);
    }
  }
  if (any) {
    v461_bw_t w;
    uint64_t src_fp = V461_BinCacheSourceFingerprint(paths);
    char cname[64];
    rebuild_cstypes(&g_base_state);
    g_base_state.loaded = 1;
    v461_bw_init(&w, 131072u);
    if (ncs_serialize(&g_base_state, &w)) {
      snprintf(cname, sizeof(cname), "v461_ncs_base_%016" PRIx64 ".bin",
               src_fp);
      (void)V461_BinCacheSave(cname, V461_NCS_CACHE_MAGIC,
                              V461_NCS_CACHE_SCHEMA, src_fp, w.data, w.len);
    }
    v461_bw_free(&w);
  }
  return any;
}

int V461_NcsBuild(const v461_ncs_paths_t *paths, const char *zone_type,
                  const char *mapname) {
  const char *cat = (zone_type && zone_type[0]) ? zone_type : "mp";
  const char *map = (mapname && mapname[0]) ? mapname : "";
  const char *session =
      (paths && paths->session_map && paths->session_map[0]) ? paths->session_map : "";
  const char *mod_ff = (paths && paths->mod_ff && paths->mod_ff[0]) ? paths->mod_ff : "";
  /* Retail 3.19 sub_49E600 loads common_gametype_survival (not _coop) and the
   * coop_survival_<map> session zone ahead of <map> for survival sessions. */
  int survival = !strcmp(cat, "coop") && !strncmp(session, "coop_survival", 13);
  /* zarena's gametype fastfile is common_gametype_zombie_arena; the category
   * token itself names the map family (za_*), not the zone. */
  const char *cat_zone = !strcmp(cat, "zarena") ? "zombie_arena"
                         : survival             ? "survival"
                                                : cat;
  int zarena = !strcmp(cat, "zarena");
  const v461_mode_zones_t *mode = V461_ModeZones(cat);
  char zname[128];

  if (!paths || !V461_PathsHaveZones(paths))
    return 0;

  if (g_live_state.loaded &&
      strcmp(g_live_state.zone_dir, paths->zone_dir) == 0 &&
      strcmp(g_live_state.cat_name, cat) == 0 &&
      strcmp(g_live_state.map_name, map) == 0 &&
      strcmp(g_live_state.session_map, session) == 0 &&
      strcmp(g_live_state.mod_ff, mod_ff) == 0) {
    return 1;
  }

  /* Fast path: full (source_fp, cat, map, session, mod_ff) binary cache hit. */
  {
    uint64_t live_fp = V461_BinCacheSourceFingerprint(paths);
    char cname[64];
    uint8_t *cbuf = NULL;
    size_t clen = 0;
    live_fp = V461_BinCacheFnv64Str(live_fp, cat);
    live_fp = V461_BinCacheFnv64Str(live_fp, map);
    live_fp = V461_BinCacheFnv64Str(live_fp, session);
    if (map[0]) {
      char mff[512];
      if (V461_ResolveZonePath(paths, map, 1, mff, sizeof(mff)))
        live_fp =
            V461_BinCacheFnv64U64(live_fp, V461_BinCacheFileFingerprint(mff));
    }
    if (mod_ff[0])
      live_fp =
          V461_BinCacheFnv64U64(live_fp, V461_BinCacheFileFingerprint(mod_ff));
    snprintf(cname, sizeof(cname), "v461_ncs_%016" PRIx64 ".bin", live_fp);
    if (V461_BinCacheLoad(cname, V461_NCS_CACHE_MAGIC, V461_NCS_CACHE_SCHEMA,
                          live_fp, &cbuf, &clen)) {
      int ok = ncs_deserialize(&g_live_state, cbuf, clen);
      free(cbuf);
      if (ok) {
        snprintf(g_live_state.zone_dir, sizeof(g_live_state.zone_dir), "%s",
                 paths->zone_dir ? paths->zone_dir : "");
        snprintf(g_live_state.cat_name, sizeof(g_live_state.cat_name), "%s",
                 cat);
        snprintf(g_live_state.map_name, sizeof(g_live_state.map_name), "%s",
                 map);
        snprintf(g_live_state.session_map, sizeof(g_live_state.session_map),
                 "%s", session);
        snprintf(g_live_state.mod_ff, sizeof(g_live_state.mod_ff), "%s",
                 mod_ff);
        ++g_live_gen;
        return 1;
      }
    }
  }

  if (!build_base_common(paths))
    return 0;

  if (!copy_state(&g_live_state, &g_base_state))
    return 0;
  snprintf(g_live_state.cat_name, sizeof(g_live_state.cat_name), "%s", cat);
  snprintf(g_live_state.map_name, sizeof(g_live_state.map_name), "%s", map);
  snprintf(g_live_state.session_map, sizeof(g_live_state.session_map), "%s", session);
  snprintf(g_live_state.mod_ff, sizeof(g_live_state.mod_ff), "%s", mod_ff);

  if (mode) {
    char names[V461_MODE_ZONES_MAX][V461_MODE_ZONE_NAME_MAX];
    size_t count = V461_ModeZoneNames(mode, map, names);
    size_t i;
    if (!count)
      return 0;
    for (i = 0; i < count; ++i) {
      codol_zone_t z = {0};
      if (!V461_OpenZone(paths, names[i], 1, &z))
        return 0;
      apply_zone_ncs(&g_live_state, &z);
      CODOL_CloseZone(&z);
    }
  } else {
    codol_zone_t z;
    int gt_loaded = 0;
    /* Retail 3.19 loads common_gametype_<cat> before localized_common_gametype_<cat>
     * (matching base_zones[] and r1-mod_ncs319.tsv: hnt 857..859 from common_gametype_mp,
     * 860..863 from localized_common_gametype_mp). */
    snprintf(zname, sizeof(zname), "common_gametype_%s", cat_zone);
    memset(&z, 0, sizeof(z));
    if (V461_OpenZone(paths, zname, 1, &z)) {
      apply_zone_ncs(&g_live_state, &z);
      CODOL_CloseZone(&z);
      gt_loaded = 1;
    } else if (!strcmp(cat, "coop") && strcmp(cat_zone, "survival") != 0) {
      /* Fallback to common_gametype_survival if common_gametype_coop is absent in IIPS. */
      memset(&z, 0, sizeof(z));
      if (V461_OpenZone(paths, "common_gametype_survival", 1, &z)) {
        apply_zone_ncs(&g_live_state, &z);
        CODOL_CloseZone(&z);
        gt_loaded = 1;
      }
    }
    if (!gt_loaded &&
        (!strcmp(cat_zone, "mp") || !strcmp(cat_zone, "survival") ||
         !strcmp(cat_zone, "zm") || !strcmp(cat_zone, "zombie_arena") ||
         !strcmp(cat_zone, "dmz") || !strcmp(cat_zone, "td") ||
         !strcmp(cat_zone, "zombie_hunter"))) {
#ifdef CODOL_SERVER
      Com_PrintWarning(CON_CHANNEL_SERVER,
                       "V461_NcsBuild: required zone '%s' could not be opened; refusing to cache incomplete NCS\n",
                       zname);
#endif
      return 0;
    }
    snprintf(zname, sizeof(zname), "localized_common_gametype_%s", cat_zone);
    memset(&z, 0, sizeof(z));
    if (V461_OpenZone(paths, zname, 1, &z)) {
      apply_zone_ncs(&g_live_state, &z);
      CODOL_CloseZone(&z);
    }

    /* Retail 3.19 sub_49E600 queues <session>_const and <session> ahead of the
     * base <map> zone for coop_survival_* matches. */
    if (survival && session[0]) {
      snprintf(zname, sizeof(zname), "%s_const", session);
      memset(&z, 0, sizeof(z));
      if (V461_OpenZone(paths, zname, 1, &z)) {
        apply_zone_ncs(&g_live_state, &z);
        CODOL_CloseZone(&z);
      }
      memset(&z, 0, sizeof(z));
      if (V461_OpenZone(paths, session, 1, &z)) {
        apply_zone_ncs(&g_live_state, &z);
        CODOL_CloseZone(&z);
      } else {
#ifdef CODOL_SERVER
        Com_PrintWarning(CON_CHANNEL_SERVER,
                         "V461_NcsBuild: required zone '%s' could not be opened; refusing to cache incomplete NCS\n",
                         session);
#endif
        return 0;
      }
    }

    if (map[0]) {
      snprintf(zname, sizeof(zname), "localized_%s", map);
      memset(&z, 0, sizeof(z));
      if (V461_OpenZone(paths, zname, 1, &z)) {
        apply_zone_ncs(&g_live_state, &z);
        CODOL_CloseZone(&z);
      }
      /* The zarena map's content and baseline zones are part of the client's
       * load list, so their net-const entries must be in the same numbering. */
      if (zarena) {
        static const char *const suffix[] = {"zarena_addon_", "const", "load"};
        unsigned i;
        for (i = 0; i < 3; ++i) {
          if (i == 0)
            snprintf(zname, sizeof(zname), "zarena_addon_%s", map);
          else
            snprintf(zname, sizeof(zname), "%s_%s", map, suffix[i]);
          memset(&z, 0, sizeof(z));
          if (V461_OpenZone(paths, zname, 1, &z)) {
            apply_zone_ncs(&g_live_state, &z);
            CODOL_CloseZone(&z);
          }
        }
      }
      memset(&z, 0, sizeof(z));
      if (V461_OpenZone(paths, map, 1, &z)) {
        apply_zone_ncs(&g_live_state, &z);
        CODOL_CloseZone(&z);
      } else {
#ifdef CODOL_SERVER
        Com_PrintWarning(CON_CHANNEL_SERVER,
                         "V461_NcsBuild: required zone '%s' could not be opened; refusing to cache incomplete NCS\n",
                         map);
#endif
        return 0;
      }
    }
  }

  if (mod_ff[0]) {
    codol_zone_t z;
    memset(&z, 0, sizeof(z));
    if (CODOL_OpenFastFile(&z, mod_ff,
                           paths->client_exe ? paths->client_exe : "")) {
      apply_zone_ncs(&g_live_state, &z);
      CODOL_CloseZone(&z);
    }
  }

  rebuild_cstypes(&g_live_state);
  g_live_state.loaded = 1;
  ++g_live_gen;

  {
    v461_bw_t w;
    uint64_t live_fp = V461_BinCacheSourceFingerprint(paths);
    char cname[64];
    live_fp = V461_BinCacheFnv64Str(live_fp, cat);
    live_fp = V461_BinCacheFnv64Str(live_fp, map);
    live_fp = V461_BinCacheFnv64Str(live_fp, session);
    if (map[0]) {
      char mff[512];
      if (V461_ResolveZonePath(paths, map, 1, mff, sizeof(mff)))
        live_fp =
            V461_BinCacheFnv64U64(live_fp, V461_BinCacheFileFingerprint(mff));
    }
    if (mod_ff[0])
      live_fp =
          V461_BinCacheFnv64U64(live_fp, V461_BinCacheFileFingerprint(mod_ff));
    v461_bw_init(&w, 131072u);
    if (ncs_serialize(&g_live_state, &w)) {
      snprintf(cname, sizeof(cname), "v461_ncs_%016" PRIx64 ".bin", live_fp);
      (void)V461_BinCacheSave(cname, V461_NCS_CACHE_MAGIC,
                              V461_NCS_CACHE_SCHEMA, live_fp, w.data, w.len);
    }
    v461_bw_free(&w);
  }
  return 1;
}

int V461_FillPathsFromCvars(v461_ncs_paths_t *out, char *exe_buf,
                            size_t exe_buf_sz) {
#ifdef CODOL_SERVER
  static char mod_ff_buf[512];
  const cvar_t *zdir = Cvar_FindVar("codol_319ZonePath");
  const cvar_t *mdir = Cvar_FindVar("codol_319MapZonePath");
  const cvar_t *udir = Cvar_FindVar("codol_usermapsPath");
  const cvar_t *cexe = Cvar_FindVar("codol_clientExe");
  const cvar_t *base = Cvar_FindVar("fs_basepath");

  if (!out || ((!zdir || !zdir->string[0]) && !V461_IfsIsConfigured()))
    return 0;
  memset(out, 0, sizeof(*out));
  out->zone_dir = (zdir && zdir->string[0]) ? zdir->string : "";
  out->map_zone_dirs = mdir ? mdir->string : "";
  out->usermap_dirs = udir ? udir->string : "";
  mod_ff_buf[0] = 0;
  if (CODOL_ResolveModFastFile(mod_ff_buf, sizeof(mod_ff_buf)))
    out->mod_ff = mod_ff_buf;
  else
    out->mod_ff = "";
  {
    const char *session = CODOL_SessionMapName();
    const cvar_t *scvar = Cvar_FindVar("codol_sessionMap");
    if ((!session || !session[0]) && scvar && scvar->string[0])
      session = scvar->string;
    out->session_map = (session && session[0]) ? (char *)session : "";
  }
  if (CODOL_ResolveKeySource(cexe && cexe->string[0] ? cexe->string : "",
                             base && base->string[0] ? base->string : "",
                             exe_buf, exe_buf_sz)) {
    out->client_exe = exe_buf;
  } else if (cexe && cexe->string[0]) {
    out->client_exe = cexe->string;
  } else if (base && base->string[0] && exe_buf && exe_buf_sz &&
             CODOL_DefaultClientKeyPath(base->string, exe_buf, exe_buf_sz)) {
    out->client_exe = exe_buf;
  } else {
    const cvar_t *iips = Cvar_FindVar("codol_319IipsPath");
    char cand[512];
    out->client_exe = "";
    if (iips && iips->string[0] && exe_buf && exe_buf_sz) {
      if (snprintf(cand, sizeof(cand), "%s\\codoMP_client_shipRetail.exe",
                   iips->string) < (int)sizeof(cand) &&
          CODOL_ResolveKeySource(cand, "", exe_buf, exe_buf_sz)) {
        out->client_exe = exe_buf;
      } else if (snprintf(cand, sizeof(cand),
                          "%s\\..\\client_shipRetail\\codoMP_client_shipRetail.exe",
                          iips->string) < (int)sizeof(cand) &&
                 CODOL_ResolveKeySource(cand, "", exe_buf, exe_buf_sz)) {
        out->client_exe = exe_buf;
      }
    }
  }
  return 1;
#else
  (void)out;
  (void)exe_buf;
  (void)exe_buf_sz;
  return 0;
#endif
}

int V461_NcsBuildFromCvars(const char *zone_type, const char *mapname) {
  char exe_buf[512];
  v461_ncs_paths_t p;
  if (!V461_FillPathsFromCvars(&p, exe_buf, sizeof(exe_buf)))
    return 0;
  {
    int t_start = Sys_Milliseconds();
    int ok = V461_NcsBuild(&p, zone_type, mapname);
    Com_Printf(CON_CHANNEL_SERVER, "CoDOL boot timing: ncs.build %d ms (ok %d)\n", Sys_Milliseconds() - t_start, ok);
    return ok;
  }
}

int V461_NcsIsLoaded(void) { return g_live_state.loaded; }
unsigned V461_NcsGeneration(void) { return g_live_gen; }
const uint8_t *V461_NcsTypes(void) {
  return g_live_state.loaded ? g_live_state.cstypes : NULL;
}

int V461_NcsCategoryCount(unsigned cat) {
  if (!g_live_state.loaded || cat >= V461_NCS_CAT_COUNT)
    return 0;
  return (int)g_live_state.cats[cat].count;
}

const char *V461_NcsCategoryString(unsigned cat, unsigned pos,
                                   int *out_cs_index) {
  const v461_ncs_layout_t *lay;
  if (!g_live_state.loaded || cat >= V461_NCS_CAT_COUNT ||
      pos >= g_live_state.cats[cat].count)
    return NULL;
  lay = &g_ncs_layout[cat];
  if (out_cs_index)
    *out_cs_index = (lay->base >= V461_CS_COUNT)
                        ? -1
                        : (int)(lay->base + lay->offset + pos);
  return g_live_state.cats[cat].items[pos];
}

int V461_NcsFindInCategory(unsigned cat, const char *str) {
  const v461_ncs_layout_t *lay;
  unsigned i;
  if (!g_live_state.loaded || cat >= V461_NCS_CAT_COUNT || !str || !str[0])
    return -1;
  lay = &g_ncs_layout[cat];
  for (i = 0; i < g_live_state.cats[cat].count; ++i) {
    if (strcmp(g_live_state.cats[cat].items[i], str) == 0)
      return (int)(lay->offset + i);
  }
  return -1;
}

int V461_NcsWeaponTop(void) {
  if (!g_live_state.loaded)
    return 0;
  return (int)g_live_state.cats[V461_CAT_WEP].count;
}

const char *V461_NcsWeaponName(unsigned id) {
  unsigned idx;
  if (!g_live_state.loaded || id == 0)
    return NULL;
  idx = id - g_ncs_layout[V461_CAT_WEP].offset;
  if (idx >= g_live_state.cats[V461_CAT_WEP].count)
    return NULL;
  return g_live_state.cats[V461_CAT_WEP].items[idx];
}

int V461_NcsWeaponId(const char *name) {
  int slot = V461_NcsFindInCategory(V461_CAT_WEP, name);
  return slot > 0 ? slot : 0;
}

uint32_t V461_NcsWeaponChecksum(void) {
  uint32_t h = 2166136261u;
  unsigned i;
  if (!g_live_state.loaded || g_live_state.cats[V461_CAT_WEP].count == 0)
    return 0;
  for (i = 0; i < g_live_state.cats[V461_CAT_WEP].count; ++i) {
    const unsigned char *s =
        (const unsigned char *)g_live_state.cats[V461_CAT_WEP].items[i];
    if (i > 0)
      h = (h ^ '\n') * 16777619u;
    for (; *s; ++s)
      h = (h ^ *s) * 16777619u;
  }
  return h ? h : 1u;
}

const v461_ncs_layout_t *V461_NcsLayout(unsigned cat) {
  return cat < V461_NCS_CAT_COUNT ? &g_ncs_layout[cat] : NULL;
}
