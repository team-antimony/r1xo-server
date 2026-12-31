/* CoD Online 3.19.26.22 native type-43 (WeaponAttachment) + type-45/37 part &
 * override builder. SPDX-License-Identifier: AGPL-3.0-or-later */
#include "v461_attach.h"
#include "codol_assets.h"
#include "codol_load_blocks.h"
#include "v461_bin_cache.h"
#include "v461_market_internal.h"

#include <ctype.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint32_t rd_u32(const uint8_t *p) {
  uint32_t v;
  memcpy(&v, p, 4);
  return v;
}

static uint16_t rd_u16(const uint8_t *p) {
  uint16_t v;
  memcpy(&v, p, 2);
  return v;
}

static int ci_eq(const char *a, const char *b) {
  if (!a || !b)
    return a == b;
  while (*a && *b) {
    int ca = tolower((unsigned char)*a++);
    int cb = tolower((unsigned char)*b++);
    if (ca != cb)
      return 0;
  }
  return *a == *b;
}

static int ci_prefix(const char *s, const char *p) {
  while (*p) {
    if (!*s || tolower((unsigned char)*s++) != tolower((unsigned char)*p++))
      return 0;
  }
  return 1;
}

/* ---- Simple persistent string/u16 arena ---- */

static char *g_str_blk;
static size_t g_str_used, g_str_cap;

static const char *arena_strdup(const char *s) {
  size_t len;
  char *dst;
  if (!s)
    return "";
  if (!s[0])
    return "";
  len = strlen(s) + 1u;
  if (len > g_str_cap - g_str_used) {
    size_t ncap = len > 262144u ? len * 2u : 262144u;
    char *nb = (char *)malloc(ncap);
    if (!nb)
      return "";
    g_str_blk = nb;
    g_str_used = 0;
    g_str_cap = ncap;
  }
  dst = g_str_blk + g_str_used;
  memcpy(dst, s, len);
  g_str_used += len;
  return dst;
}

static uint16_t *arena_u16dup(const uint8_t *raw_le, uint32_t count) {
  uint16_t *out;
  uint32_t i;
  if (!count || !raw_le)
    return NULL;
  out = (uint16_t *)malloc((size_t)count * sizeof(uint16_t));
  if (!out)
    return NULL;
  for (i = 0; i < count; ++i)
    out[i] = rd_u16(raw_le + i * 2u);
  return out;
}

/* ---- Asset stream cursor helpers ---- */

static int skip_cstr(const codol_asset_t *a, size_t *pos, const char **out) {
  const void *nul;
  if (*pos >= a->size)
    return 0;
  nul = memchr(a->data + *pos, 0, a->size - *pos);
  if (!nul)
    return 0;
  if (out)
    *out = (const char *)(a->data + *pos);
  *pos = (size_t)((const uint8_t *)nul - a->data) + 1u;
  return 1;
}

static int skip_ptr_str(const codol_asset_t *a, size_t *pos, uint32_t ptr,
                        const codol_load_blocks_t *b, const char **out) {
  if (out)
    *out = NULL;
  if (ptr == V461_PTR_INLINE)
    return skip_cstr(a, pos, out);
  if (ptr != V461_PTR_NULL && b) {
    uint32_t blk = ptr >> 28;
    uint32_t off = ptr & 0x0FFFFFFFu;
    if (blk < 8u && off > 0u && b->data[blk] && off - 1u < b->written[blk]) {
      if (out)
        *out = (const char *)(b->data[blk] + off - 1u);
    }
  }
  return 1;
}

static int take_bytes(const codol_asset_t *a, size_t *pos, size_t n,
                      const uint8_t **out) {
  if (n > a->size - *pos)
    return 0;
  if (out)
    *out = a->data + *pos;
  *pos += n;
  return 1;
}

/* ---- Part hash table (0x1978640, size 0x3FFD = 16381, sub_42F4C0 /
 * sub_42F650) ---- */

static const char *g_part_hash[V461_PART_HASH_MOD];

static uint32_t part_fnv(const char *name) {
  uint32_t h = 0;
  const unsigned char *p;
  for (p = (const unsigned char *)name; *p; ++p)
    h = (h * 0x1000193u) ^ (uint32_t)*p;
  h %= V461_PART_HASH_MOD;
  return h ? h : 1u;
}

static uint16_t part_insert(const char *name) {
  uint32_t start, i;
  if (!name)
    name = "";
  start = part_fnv(name);
  for (i = start; i < V461_PART_HASH_MOD; ++i) {
    if (!g_part_hash[i]) {
      g_part_hash[i] = arena_strdup(name);
      return (uint16_t)i;
    }
    if (ci_eq(g_part_hash[i], name))
      return (uint16_t)i;
  }
  for (i = 1; i < start; ++i) {
    if (!g_part_hash[i]) {
      g_part_hash[i] = arena_strdup(name);
      return (uint16_t)i;
    }
    if (ci_eq(g_part_hash[i], name))
      return (uint16_t)i;
  }
  return 0;
}

static uint16_t part_find_exact(const char *name) {
  uint32_t start, i;
  if (!name)
    name = "";
  start = part_fnv(name);
  for (i = start; i < V461_PART_HASH_MOD; ++i) {
    if (!g_part_hash[i])
      return 0;
    if (ci_eq(g_part_hash[i], name))
      return (uint16_t)i;
  }
  for (i = 1; i < start; ++i) {
    if (!g_part_hash[i])
      return 0;
    if (ci_eq(g_part_hash[i], name))
      return (uint16_t)i;
  }
  return 0;
}

/* ---- Type 43 WeaponAttachment assets ---- */

typedef struct {
  const char *name;
  const char *alt_weapon_name; /* WeaponDef +3716 (0x0E84) szAltWeaponName override, if any */
  uint32_t count;
  uint8_t *entries; /* 12 * count bytes */
} att_asset_t;

#define MAX_ATT_ASSETS 1024u
static att_asset_t g_att_assets[MAX_ATT_ASSETS];
static unsigned g_att_asset_cnt;

static const att_asset_t *find_att_asset(const char *name) {
  unsigned i;
  if (!name || !name[0])
    return NULL;
  for (i = 0; i < g_att_asset_cnt; ++i) {
    if (ci_eq(g_att_assets[i].name, name))
      return &g_att_assets[i];
  }
  return NULL;
}

static void add_type43_asset(const codol_asset_t *a,
                             const codol_load_blocks_t *b) {
  size_t pos = sizeof(v461_attach_header_t);
  const char *nm = NULL;
  uint32_t cnt, fptr;
  const uint8_t *fields = NULL;
  att_asset_t *dst;

  if (a->type != V461_ASSET_ATTACHMENT ||
      a->size < sizeof(v461_attach_header_t))
    return;
  cnt = rd_u32(a->data + 4);
  fptr = rd_u32(a->data + 8);
  if (!skip_ptr_str(a, &pos, rd_u32(a->data + 0), b, &nm))
    return;
  if (!nm || !nm[0] || find_att_asset(nm) || g_att_asset_cnt >= MAX_ATT_ASSETS)
    return;
  if (fptr && cnt > 0 && cnt <= 512u &&
      pos + (size_t)cnt * sizeof(v461_attach_field_t) <= a->size)
    fields = a->data + pos;
  dst = &g_att_assets[g_att_asset_cnt++];
  dst->name = arena_strdup(nm);
  dst->alt_weapon_name = NULL;
  dst->count = fields ? cnt : 0;
  dst->entries = NULL;
  if (dst->count) {
    uint32_t fi;
    size_t str_pos = pos + (size_t)dst->count * sizeof(v461_attach_field_t);
    dst->entries =
        (uint8_t *)malloc((size_t)dst->count * sizeof(v461_attach_field_t));
    if (dst->entries)
      memcpy(dst->entries, fields,
             (size_t)dst->count * sizeof(v461_attach_field_t));
    else
      dst->count = 0;
    /* Capture szAltWeaponName (+3716 / 0x0E84) for underbarrel attachments (sho_*, gre_*). */
    for (fi = 0; fi < cnt; ++fi) {
      const uint8_t *fe = fields + (size_t)fi * sizeof(v461_attach_field_t);
      unsigned foff = (unsigned)fe[4] | ((unsigned)fe[5] << 8);
      uint32_t fval = rd_u32(fe + 8u);
      if (fe[0] == 0u) {
        const char *fstr = NULL;
        if (fval == V461_PTR_INLINE) {
          if (!skip_cstr(a, &str_pos, &fstr))
            break;
        } else {
          skip_ptr_str(a, &str_pos, fval, b, &fstr);
        }
        if (foff == 3716u && fstr && fstr[0]) {
          dst->alt_weapon_name = arena_strdup(fstr);
          break;
        }
      } else if (fval == V461_PTR_INLINE) {
        /* Stop walking inline strings if a non-type-0 inline payload precedes +3716. */
        if (foff == 3716u)
          break;
      }
    }
  }
}

/* ---- Blocks table (0x198B8A0) ---- */

#define MAX_ATT_BLOCKS 512u
static const att_asset_t *g_blocks[MAX_ATT_BLOCKS];
static uint16_t g_next_block;
static uint16_t g_def_block;

static uint16_t get_or_add_block(const char *name) {
  uint16_t i;
  const att_asset_t *a;
  if (!name || !name[0] || strcmp(name, "none") == 0)
    return 0;
  for (i = 0; i < g_next_block; ++i) {
    if (g_blocks[i] && strcmp(g_blocks[i]->name, name) == 0)
      return i;
  }
  a = find_att_asset(name);
  if (!a || g_next_block >= MAX_ATT_BLOCKS)
    return 0;
  i = g_next_block++;
  g_blocks[i] = a;
  return i;
}

/* ---- MarketplaceData (type 45) cached state ---- */

typedef struct {
  const char *weap_name;
  uint16_t part_slot;
  const char *att_asset_name;
} mkt_weap_pair_raw_t;

static int g_mkt_loaded;
static v461_mkt_item_entry_t *g_mkt_items;
static unsigned g_mkt_item_cnt;
static uint32_t
    g_mkt_id_to_idx[65536]; /* 1-based index into g_mkt_items, 0 = none */

static v461_mkt_operator_t g_mkt_ops[128];
static unsigned g_mkt_op_cnt;

static mkt_weap_pair_raw_t *g_mkt_raw_pairs;
static unsigned g_mkt_raw_pair_cnt, g_mkt_raw_pair_cap;

static void push_raw_pair(const char *weap_name, uint16_t pslot,
                          const char *att_nm) {
  if (g_mkt_raw_pair_cnt == g_mkt_raw_pair_cap) {
    unsigned ncap = g_mkt_raw_pair_cap ? g_mkt_raw_pair_cap * 2u : 16384u;
    mkt_weap_pair_raw_t *nb = (mkt_weap_pair_raw_t *)realloc(
        g_mkt_raw_pairs, (size_t)ncap * sizeof(*nb));
    if (!nb)
      return;
    g_mkt_raw_pairs = nb;
    g_mkt_raw_pair_cap = ncap;
  }
  g_mkt_raw_pairs[g_mkt_raw_pair_cnt].weap_name = weap_name;
  g_mkt_raw_pairs[g_mkt_raw_pair_cnt].part_slot = pslot;
  g_mkt_raw_pairs[g_mkt_raw_pair_cnt].att_asset_name = att_nm;
  ++g_mkt_raw_pair_cnt;
}

static int parse_type45_asset(const codol_asset_t *a,
                              const codol_load_blocks_t *b) {
  const uint8_t *h = NULL, *arr = NULL, *items = NULL, *slot_map = NULL;
  const uint8_t *weaps = NULL, *chars = NULL;
  const uint8_t *blk14_ptrs[14][20];
  uint32_t blk14_cnts[14][20];
  const char **item_str0 = NULL;
  const char **item_str3 = NULL;
  const uint8_t **char_lists = NULL;
  size_t pos = 0;
  uint32_t i, j, cnt, items_cnt = 0, slot_cnt = 0, weaps_cnt = 0, chars_cnt = 0;

  memset(blk14_ptrs, 0, sizeof(blk14_ptrs));
  memset(blk14_cnts, 0, sizeof(blk14_cnts));

  if (!take_bytes(a, &pos, V461_MARKET_HEADER_SIZE, &h))
    return 0;
  skip_ptr_str(a, &pos, rd_u32(h + 0), b, NULL);
  if (rd_u32(h + 0x04)) {
    cnt = rd_u32(h + 0x08);
    if (!take_bytes(a, &pos, (size_t)cnt * 8u, &arr))
      return 0;
    for (i = 0; i < cnt; ++i)
      skip_ptr_str(a, &pos, rd_u32(arr + i * 8u + 4u), b, NULL);
  }
  if (rd_u32(h + 0x0C)) {
    if (!take_bytes(a, &pos, (size_t)rd_u32(h + 0x10) * 2u, NULL))
      return 0;
  }
  if (rd_u32(h + 0x14)) {
    items_cnt = rd_u32(h + 0x18);
    if (!take_bytes(a, &pos, (size_t)items_cnt * sizeof(v461_market_item_t),
                    &items))
      return 0;
    item_str0 = (const char **)calloc(items_cnt, sizeof(char *));
    item_str3 = (const char **)calloc(items_cnt, sizeof(char *));
    if (!item_str0 || !item_str3) {
      free(item_str0);
      free(item_str3);
      return 0;
    }
    for (i = 0; i < items_cnt; ++i) {
      const uint8_t *r = items + (size_t)i * sizeof(v461_market_item_t);
      for (j = 0; j < 5u; ++j) {
        const char *s = NULL;
        skip_ptr_str(a, &pos, rd_u32(r + 8u + j * 4u), b, &s);
        if (j == 0 && s)
          item_str0[i] = arena_strdup(s);
        if (j == 3 && s)
          item_str3[i] = arena_strdup(s);
      }
      if (rd_u32(r + 0x24)) {
        if (!take_bytes(a, &pos, (size_t)rd_u16(r + 0x22) * 2u, NULL)) {
          free(item_str0);
          free(item_str3);
          return 0;
        }
      }
    }
  }
  if (rd_u32(h + 0x1C)) {
    slot_cnt = rd_u32(h + 0x20);
    if (!take_bytes(a, &pos, (size_t)slot_cnt * 2u, &slot_map)) {
      free(item_str0);
      free(item_str3);
      return 0;
    }
  }
  if (rd_u32(h + 0xA8))
    take_bytes(a, &pos, (size_t)rd_u32(h + 0xAC) * 2u, NULL);
  if (rd_u32(h + 0x27C0)) {
    cnt = rd_u32(h + 0x27C4);
    if (take_bytes(a, &pos, (size_t)cnt * 28u, &arr)) {
      for (i = 0; i < cnt; ++i) {
        const uint8_t *r = arr + i * 28u;
        if (rd_u32(r + 0x10))
          take_bytes(a, &pos, (size_t)r[0x0E] * 4u, NULL);
        if (rd_u32(r + 0x18))
          take_bytes(a, &pos, (size_t)r[0x14] * 2u, NULL);
      }
    }
  }
  if (rd_u32(h + 0x27C8)) {
    cnt = rd_u32(h + 0x27CC);
    if (take_bytes(a, &pos, (size_t)cnt * 12u, &arr)) {
      for (i = 0; i < cnt; ++i) {
        const uint8_t *r = arr + i * 12u;
        skip_ptr_str(a, &pos, rd_u32(r + 0), b, NULL);
        skip_ptr_str(a, &pos, rd_u32(r + 4), b, NULL);
        skip_ptr_str(a, &pos, rd_u32(r + 8), b, NULL);
      }
    }
  }
  if (rd_u32(h + 0x27D0))
    take_bytes(a, &pos, (size_t)rd_u32(h + 0x27D4) * 2u, NULL);
  if (rd_u32(h + 0x27D8))
    take_bytes(a, &pos, (size_t)rd_u32(h + 0x27DC) * 24u, NULL);
  if (rd_u32(h + 0x27E0))
    take_bytes(a, &pos, (size_t)rd_u32(h + 0x27E4) * 2u, NULL);
  if (rd_u32(h + 0x27E8)) {
    cnt = rd_u32(h + 0x27EC);
    if (take_bytes(a, &pos, (size_t)cnt * 12u, &arr)) {
      for (i = 0; i < cnt; ++i) {
        if (rd_u32(arr + i * 12u + 8u))
          take_bytes(a, &pos, (size_t)rd_u16(arr + i * 12u + 4u) * 2u, NULL);
      }
    }
  }
  for (i = 0; i < 14u; ++i) {
    for (j = 0; j < 20u; ++j) {
      const uint8_t *e = h + 0x27F0u + i * 0xA0u + j * 8u;
      blk14_cnts[i][j] = rd_u32(e + 0);
      if (rd_u32(e + 4))
        take_bytes(a, &pos, (size_t)blk14_cnts[i][j] * 2u, &blk14_ptrs[i][j]);
    }
  }
  for (j = 0; j < 2u; ++j) {
    if (rd_u32(h + 0x30B0u + j * 4u)) {
      cnt = rd_u32(h + 0x30B8u);
      if (take_bytes(a, &pos, (size_t)cnt * 8u, &arr)) {
        for (i = 0; i < cnt; ++i) {
          if (rd_u32(arr + i * 8u + 4u))
            take_bytes(a, &pos, (size_t)rd_u32(arr + i * 8u) * 2u, NULL);
        }
      }
    }
  }

#define MKT_ITEM_IDX(id_)                                                      \
  (((id_) > 0u && (id_) < 65535u && slot_map &&                                \
    ((uint32_t)((id_) % 1000u) + rd_u16(h + 0x24u + 2u * ((id_) / 1000u))) <   \
        slot_cnt)                                                              \
       ? (uint32_t)rd_u16(slot_map +                                           \
                          2u * ((uint32_t)((id_) % 1000u) +                    \
                                rd_u16(h + 0x24u + 2u * ((id_) / 1000u))))     \
       : 0u)

  /* Build g_mkt_items & g_mkt_id_to_idx for all valid item IDs 1..65534 */
  /* several ids can share one record, so the entry count is bounded by the id
   * space, not by items_cnt */
  g_mkt_items = (v461_mkt_item_entry_t *)calloc(65535u, sizeof(*g_mkt_items));
  g_mkt_item_cnt = 0;
  memset(g_mkt_id_to_idx, 0, sizeof(g_mkt_id_to_idx));
  if (g_mkt_items && items && slot_map) {
    uint32_t id;
    for (id = 1; id < 65535u; ++id) {
      uint32_t iidx = MKT_ITEM_IDX(id);
      if (iidx > 0 && iidx < items_cnt) {
        const uint8_t *r = items + (size_t)iidx * sizeof(v461_market_item_t);
        v461_mkt_item_entry_t *dst = &g_mkt_items[g_mkt_item_cnt++];
        dst->id = (uint16_t)id;
        dst->sub_index = rd_u16(r + 2u);
        dst->b4 = r[4];
        dst->category = r[5];
        dst->flags = rd_u16(r + 0x20u);
        dst->name = item_str0[iidx] ? item_str0[iidx] : "";
        dst->icon = item_str3[iidx] ? item_str3[iidx] : "";
        g_mkt_id_to_idx[id] = g_mkt_item_cnt; /* 1-based */
      }
    }
  }

  /* Stage 1: +0x30BC weapon records -> insert active parts into g_part_hash &
   * record raw pairs */
  if (rd_u32(h + 0x30BC)) {
    weaps_cnt = rd_u32(h + 0x30C0);
    if (take_bytes(a, &pos, (size_t)weaps_cnt * 144u, &weaps)) {
      for (i = 0; i < weaps_cnt; ++i) {
        const uint8_t *r = weaps + (size_t)i * 144u;
        uint16_t w_item_id = rd_u16(r + 0);
        uint32_t w_iidx = MKT_ITEM_IDX(w_item_id);
        const char *w_name =
            (i >= 1u && w_iidx > 0u && w_iidx < items_cnt && item_str0[w_iidx])
                ? item_str0[w_iidx]
                : NULL;
        for (j = 0; j < 7u; ++j)
          skip_ptr_str(a, &pos, rd_u32(r + 8u + 4u * j), b, NULL);
        if (rd_u32(r + 0x48)) {
          uint32_t ac = rd_u16(r + 0x44), k;
          const uint8_t *aa = NULL;
          if (take_bytes(a, &pos,
                         (size_t)ac * sizeof(v461_market_weap_attach_t), &aa)) {
            for (k = 0; k < ac; ++k) {
              uint16_t pid = rd_u16(aa + k * 16u);
              const char *att_nm = NULL;
              skip_ptr_str(a, &pos, rd_u32(aa + k * 16u + 4u), b, &att_nm);
              if (w_name && w_name[0] && pid > 0u && pid < 0xFFFFu) {
                uint32_t pidx = MKT_ITEM_IDX(pid);
                if (pidx > 0u && pidx < items_cnt &&
                    (items[pidx * 40u + 0x20u] & 1u)) {
                  const char *pnm = item_str0[pidx] ? item_str0[pidx] : "";
                  uint16_t pslot = part_insert(pnm);
                  uint16_t pslot2 = part_find_exact(pnm);
                  (void)pslot;
                  if (pslot2)
                    push_raw_pair(w_name, pslot2,
                                  arena_strdup(att_nm ? att_nm : ""));
                }
              }
            }
          }
        }
      }
    }
  }

  /* Stage 2: blk14[1][14..15] universal active parts */
  for (j = 14u; j <= 15u; ++j) {
    const uint8_t *parr = blk14_ptrs[1][j];
    uint32_t pcnt = blk14_cnts[1][j], k;
    if (!parr)
      continue;
    for (k = 0; k < pcnt; ++k) {
      uint16_t pid = rd_u16(parr + k * 2u);
      uint32_t pidx = MKT_ITEM_IDX(pid);
      if (pid > 0u && pid < 0xFFFFu && pidx > 0u && pidx < items_cnt &&
          (items[pidx * 40u + 0x20u] & 1u)) {
        const char *pnm = item_str0[pidx] ? item_str0[pidx] : "";
        part_insert(pnm);
      }
    }
  }

  /* Advance to +0x30D4 character customization lists */
  if (rd_u32(h + 0x30C4))
    take_bytes(a, &pos, (size_t)rd_u32(h + 0x30C8) * 6u, NULL);
  if (rd_u32(h + 0x30CC)) {
    cnt = rd_u32(h + 0x30D0);
    if (take_bytes(a, &pos, (size_t)cnt * 16u, &arr)) {
      for (i = 0; i < cnt; ++i) {
        const uint8_t *r = arr + i * 16u;
        skip_ptr_str(a, &pos, rd_u32(r + 4u), b, NULL);
        if (rd_u32(r + 8u)) {
          uint32_t sc = rd_u16(r + 0x0Cu), k;
          const uint8_t *sa = NULL;
          if (take_bytes(a, &pos, (size_t)sc * 4u, &sa)) {
            for (k = 0; k < sc; ++k)
              skip_ptr_str(a, &pos, rd_u32(sa + k * 4u), b, NULL);
          }
        }
      }
    }
  }
  if (rd_u32(h + 0x30D4)) {
    chars_cnt = rd_u32(h + 0x30D8);
    if (take_bytes(a, &pos, (size_t)chars_cnt * sizeof(v461_market_char_t),
                   &chars)) {
      char_lists = (const uint8_t **)calloc(chars_cnt ? chars_cnt : 1u,
                                            sizeof(uint8_t *));
      for (i = 0; i < chars_cnt; ++i) {
        const uint8_t *r = chars + (size_t)i * sizeof(v461_market_char_t);
        if (rd_u32(r + 0x28u))
          take_bytes(a, &pos, (size_t)rd_u32(r + 0x24u) * 2u,
                     char_lists ? &char_lists[i] : NULL);
        if (rd_u32(r + 0x30u))
          take_bytes(a, &pos, (size_t)rd_u32(r + 0x2Cu) * 2u, NULL);
      }
      g_mkt_op_cnt = 0;
      for (i = 1u; i < 65535u && g_mkt_op_cnt < 128u; ++i) {
        uint32_t iidx = MKT_ITEM_IDX(i);
        if (iidx > 0u && iidx < items_cnt && items[iidx * 40u + 5u] == 2u) {
          uint16_t cidx = rd_u16(items + iidx * 40u + 2u);
          if (cidx < chars_cnt) {
            const uint8_t *cr =
                chars + (size_t)cidx * sizeof(v461_market_char_t);
            uint32_t lcnt = rd_u32(cr + 36u);
            v461_mkt_operator_t *op = &g_mkt_ops[g_mkt_op_cnt++];
            unsigned d;
            op->id = (uint16_t)i;
            op->name = item_str0[iidx] ? item_str0[iidx] : "";
            op->item_count = lcnt;
            op->items = (char_lists && char_lists[cidx])
                            ? arena_u16dup(char_lists[cidx], lcnt)
                            : NULL;
            for (d = 0; d < 11u; ++d)
              op->defaults[d] = rd_u16(cr + 14u + d * 2u);
          }
        }
      }
      free(char_lists);
    }
  }

#undef MKT_ITEM_IDX
  free(item_str0);
  free(item_str3);
  return 1;
}

/* ---- StringTable metadata (coAltWeaponAttachmentTable, coWeapItemsWEA,
 * coWeapItems/<cat>) ---- */

typedef struct {
  const char *c0;
  const char *c1;
  const char *c2;
} alt_row_t;

static alt_row_t g_alt_rows[64];
static int g_alt_row_cnt;

typedef struct {
  const char *weapon;
  const char *camo_item;
  uint16_t def_start;
  uint8_t def_count;
} weap_default_row_t;

static weap_default_row_t g_weap_defs[2048];
static unsigned g_weap_def_cnt;
static const char *g_weap_def_items[16384];
static unsigned g_weap_def_item_cnt;

typedef struct {
  const char *item;
  unsigned index;
} camo_row_t;

static camo_row_t g_camo_rows[4096];
static unsigned g_camo_cnt;

typedef struct {
  const char *weapon;
  const char *item;
  const char *tag;
} weap_part_tag_t;

static weap_part_tag_t *g_part_tags;
static unsigned g_part_tag_cnt, g_part_tag_cap;

static void push_part_tag(const char *weapon, const char *item,
                          const char *tag) {
  if (!weapon || !weapon[0] || !item || !item[0] || !tag || !tag[0])
    return;
  if (g_part_tag_cnt == g_part_tag_cap) {
    unsigned ncap = g_part_tag_cap ? g_part_tag_cap * 2u : 16384u;
    weap_part_tag_t *nb =
        (weap_part_tag_t *)realloc(g_part_tags, (size_t)ncap * sizeof(*nb));
    if (!nb)
      return;
    g_part_tags = nb;
    g_part_tag_cap = ncap;
  }
  g_part_tags[g_part_tag_cnt].weapon = arena_strdup(weapon);
  g_part_tags[g_part_tag_cnt].item = arena_strdup(item);
  g_part_tags[g_part_tag_cnt].tag = arena_strdup(tag);
  ++g_part_tag_cnt;
}

static void parse_type37_table(const codol_asset_t *a,
                               const codol_load_blocks_t *b) {
  size_t pos = sizeof(v461_stringtable_header_t);
  const char *nm = NULL;
  int cols, rows, total, c;
  const uint8_t *cells = NULL;

  if (a->type != V461_ASSET_STRINGTABLE ||
      a->size < sizeof(v461_stringtable_header_t))
    return;
  cols = (int)rd_u32(a->data + 4);
  rows = (int)rd_u32(a->data + 8);
  if (cols <= 0 || rows <= 0 || cols > 256 || rows > 65536)
    return;
  if (!skip_ptr_str(a, &pos, rd_u32(a->data + 0), b, &nm) || !nm)
    return;

  if (!ci_eq(nm, "mp/coAltWeaponAttachmentTable.csv") &&
      !ci_eq(nm, "mp/coWeapItemsWEA.csv") && !ci_prefix(nm, "mp/coWeapItems/"))
    return;

  total = cols * rows;
  if (!take_bytes(a, &pos, (size_t)total * 8u, &cells))
    return;

  if (ci_eq(nm, "mp/coAltWeaponAttachmentTable.csv") && cols >= 3 &&
      g_alt_row_cnt == 0) {
    for (c = 0; c < total; ++c) {
      const char *val = NULL;
      int r = c / cols, col = c % cols;
      skip_ptr_str(a, &pos, rd_u32(cells + (size_t)c * 8u), b, &val);
      if (r < 64) {
        if (col == 0)
          g_alt_rows[r].c0 = arena_strdup(val ? val : "");
        if (col == 1)
          g_alt_rows[r].c1 = arena_strdup(val ? val : "");
        if (col == 2)
          g_alt_rows[r].c2 = arena_strdup(val ? val : "");
      }
    }
    g_alt_row_cnt = rows < 64 ? rows : 64;
  } else if (ci_eq(nm, "mp/coWeapItemsWEA.csv") && g_weap_def_cnt == 0) {
    const char *row_cells[128];
    int r;
    for (r = 0; r < rows; ++r) {
      int col;
      for (col = 0; col < cols; ++col) {
        const char *val = NULL;
        skip_ptr_str(a, &pos, rd_u32(cells + (size_t)(r * cols + col) * 8u), b,
                     &val);
        if (col < 128)
          row_cells[col] = val ? val : "";
      }
      if (row_cells[0][0] && g_weap_def_cnt < 2048u) {
        weap_default_row_t *wr = &g_weap_defs[g_weap_def_cnt++];
        int limit = cols < 55 ? cols : 55;
        int k;
        wr->weapon = arena_strdup(row_cells[0]);
        wr->camo_item = "";
        wr->def_start = (uint16_t)g_weap_def_item_cnt;
        wr->def_count = 0;
        /* Columns 10..54 are (category, default_item, flag) triples; columns 55+
         * carry non-part metadata (item id, base weapon, special_threeattachments,
         * leg_pveclip, etc.) and must never be emitted as composed part slots.
         * Within 10..54, any non-empty non-camo item is a visual default part
         * regardless of whether the UI flag is "y", "n" (Destroyer scarss_mp
         * mag_default/sco_default/muz_default/bip_default, Justice ak47ss_mp
         * muz_default, AS50 bip_default), or empty (Type 95/97 iro_default). */
        for (k = 10; k + 2 < limit; k += 3) {
          const char *cat = row_cells[k];
          const char *item = row_cells[k + 1];
          if (ci_eq(cat, "cam") && item[0])
            wr->camo_item = arena_strdup(item);
          if (item[0] && strlen(item) < 48u && !ci_eq(cat, "cam") &&
              g_weap_def_item_cnt < 16384u && wr->def_count < 32u) {
            g_weap_def_items[g_weap_def_item_cnt++] = arena_strdup(item);
            ++wr->def_count;
          }
        }
      }
    }
  } else if (ci_eq(nm, "mp/coWeapItems/cam.csv") && cols >= 4 &&
             g_camo_cnt == 0) {
    int r;
    for (r = 0; r < rows; ++r) {
      const char *c1 = NULL, *c3 = NULL;
      int col;
      for (col = 0; col < cols; ++col) {
        const char *val = NULL;
        skip_ptr_str(a, &pos, rd_u32(cells + (size_t)(r * cols + col) * 8u), b,
                     &val);
        if (col == 1)
          c1 = val;
        if (col == 3)
          c3 = val;
      }
      if (c1 && c1[0] && c3 && c3[0] && g_camo_cnt < 4096u) {
        int idx = atoi(c3);
        if (idx > 0 && idx <= 255) {
          g_camo_rows[g_camo_cnt].item = arena_strdup(c1);
          g_camo_rows[g_camo_cnt].index = (unsigned)idx;
          ++g_camo_cnt;
        }
      }
    }
  } else if (ci_prefix(nm, "mp/coWeapItems/") &&
             !ci_eq(nm, "mp/coWeapItems/cam.csv") && cols >= 7) {
    int r;
    for (r = 0; r < rows; ++r) {
      const char *c1 = NULL, *c2 = NULL, *c6 = NULL;
      int col;
      for (col = 0; col < cols; ++col) {
        const char *val = NULL;
        skip_ptr_str(a, &pos, rd_u32(cells + (size_t)(r * cols + col) * 8u), b,
                     &val);
        if (col == 1)
          c1 = val;
        if (col == 2)
          c2 = val;
        if (col == 6)
          c6 = val;
      }
      if (c1 && c1[0] && c2 && c2[0] && c6 && c6[0])
        push_part_tag(c2, c1, c6);
    }
  }
}

/* ---- Weapon +0x0C base-mode string map (for Stage 3 alt-weapon propagation)
 * ---- */

typedef struct {
  const char *weapon;
  const char *str3;
} weap_str3_entry_t;

static weap_str3_entry_t g_weap_str3_list[2048];
static unsigned g_weap_str3_cnt;

static const char *find_weap_str3(const char *wname) {
  unsigned i;
  if (!wname || !wname[0])
    return NULL;
  for (i = 0; i < g_weap_str3_cnt; ++i) {
    if (ci_eq(g_weap_str3_list[i].weapon, wname))
      return g_weap_str3_list[i].str3;
  }
  return NULL;
}

static void scan_zone_for_attach_and_tables(const v461_ncs_paths_t *paths,
                                            const char *zone_name,
                                            int is_map_zone, int want_type45) {
  codol_zone_t z;
  codol_load_blocks_t b;
  unsigned idx, fail = 0;
  int ok;

  memset(&z, 0, sizeof(z));
  memset(&b, 0, sizeof(b));
  if (is_map_zone == 2) {
    if (!CODOL_OpenFastFile(&z, zone_name,
                            (paths && paths->client_exe) ? paths->client_exe : ""))
      return;
  } else if (!V461_OpenZone(paths, zone_name, is_map_zone, &z)) {
    return;
  }
  if (z.version != V461_FF_VERSION) {
    CODOL_CloseZone(&z);
    return;
  }

  if (want_type45) {
    /* Incremental replay up to type 45 so block strings before type 45 resolve
     * cleanly */
    if (!CODOL_BeginZoneReplay(&z, &b)) {
      CODOL_CloseZone(&z);
      return;
    }
    for (idx = 0; idx < z.asset_count; ++idx) {
      codol_asset_t a;
      if (!CODOL_ZoneAsset(&z, idx, &a))
        break;
      if (a.type == V461_ASSET_ATTACHMENT)
        add_type43_asset(&a, &b);
      else if (a.type == V461_ASSET_STRINGTABLE)
        parse_type37_table(&a, &b);
      else if (a.type == V461_ASSET_MARKETPLACE && !g_mkt_loaded) {
        if (parse_type45_asset(&a, &b))
          g_mkt_loaded = 1;
        continue;
      }
      (void)CODOL_ReplayZoneAsset(&z, idx, &b);
    }
    CODOL_FreeLoadBlocks(&b);
    CODOL_CloseZone(&z);
    return;
  }

  ok = CODOL_ReplayZone(&z, &b, &fail);
  if (!ok && CODOL_BeginZoneReplay(&z, &b)) {
    ok = 1;
    for (idx = 0; idx < z.asset_count; ++idx) {
      if (CODOL_ReplayZoneAsset(&z, idx, &b) != 1)
        break;
    }
  }

  for (idx = 0; idx < z.asset_count; ++idx) {
    codol_asset_t a;
    if (!CODOL_ZoneAsset(&z, idx, &a))
      continue;
    if (a.type == V461_ASSET_ATTACHMENT) {
      add_type43_asset(&a, ok ? &b : NULL);
    } else if (a.type == V461_ASSET_STRINGTABLE) {
      parse_type37_table(&a, ok ? &b : NULL);
    } else if (a.type == V461_ASSET_WEAPON && a.size >= 4124u) {
      size_t pos = 4124u;
      const char *s0 = NULL, *s3 = NULL;
      unsigned k;
      for (k = 0; k < 4u; ++k) {
        const char *s = NULL;
        skip_ptr_str(&a, &pos, rd_u32(a.data + 4u * k), ok ? &b : NULL, &s);
        if (k == 0)
          s0 = s;
        if (k == 3)
          s3 = s;
      }
      if (s0 && s0[0] && s3 && s3[0] && !find_weap_str3(s0) &&
          g_weap_str3_cnt < 2048u) {
        g_weap_str3_list[g_weap_str3_cnt].weapon = arena_strdup(s0);
        g_weap_str3_list[g_weap_str3_cnt].str3 = arena_strdup(s3);
        ++g_weap_str3_cnt;
      }
    }
  }

  if (ok)
    CODOL_FreeLoadBlocks(&b);
  CODOL_CloseZone(&z);
}

/* ---- Per-NCS-generation weapon override pairs (0x198C0A0) ---- */

static uint8_t g_wcnt[V461_ATTACH_MAX_WEAPS];
static uint16_t g_wpairs[V461_ATTACH_MAX_WEAPS][V461_ATTACH_MAX_SLOTS]
                        [2]; /* [slot, block_idx] */
static unsigned g_total_pairs;
static unsigned g_built_ncs_gen;
static char g_scanned_gt[64];
static char g_scanned_map[64];

#define V461_ATTACH_CACHE_MAGIC 0x41545434u /* "ATT4" */
#define V461_ATTACH_CACHE_SCHEMA 1u

static int attach_serialize_base(v461_bw_t *w) {
  unsigned i, part_cnt = 0;

  for (i = 0; i < V461_PART_HASH_MOD; ++i) {
    if (g_part_hash[i])
      ++part_cnt;
  }
  v461_bw_u32(w, part_cnt);
  for (i = 0; i < V461_PART_HASH_MOD; ++i) {
    if (g_part_hash[i]) {
      v461_bw_u16(w, (uint16_t)i);
      v461_bw_str(w, g_part_hash[i]);
    }
  }

  v461_bw_u32(w, g_att_asset_cnt);
  for (i = 0; i < g_att_asset_cnt; ++i) {
    v461_bw_str(w, g_att_assets[i].name);
    v461_bw_str(w, g_att_assets[i].alt_weapon_name);
    v461_bw_u32(w, g_att_assets[i].count);
    if (g_att_assets[i].count && g_att_assets[i].entries)
      v461_bw_bytes(w, g_att_assets[i].entries,
                    (size_t)g_att_assets[i].count * sizeof(v461_attach_field_t));
  }

  v461_bw_u32(w, g_mkt_item_cnt);
  for (i = 0; i < g_mkt_item_cnt; ++i) {
    v461_bw_u16(w, g_mkt_items[i].id);
    v461_bw_u16(w, g_mkt_items[i].sub_index);
    v461_bw_u8(w, g_mkt_items[i].b4);
    v461_bw_u8(w, g_mkt_items[i].category);
    v461_bw_u16(w, g_mkt_items[i].flags);
    v461_bw_str(w, g_mkt_items[i].name);
    v461_bw_str(w, g_mkt_items[i].icon);
  }

  v461_bw_u32(w, g_mkt_op_cnt);
  for (i = 0; i < g_mkt_op_cnt; ++i) {
    unsigned j;
    v461_bw_u16(w, g_mkt_ops[i].id);
    v461_bw_str(w, g_mkt_ops[i].name);
    v461_bw_u32(w, g_mkt_ops[i].item_count);
    for (j = 0; j < g_mkt_ops[i].item_count; ++j)
      v461_bw_u16(w, g_mkt_ops[i].items ? g_mkt_ops[i].items[j] : 0u);
    for (j = 0; j < 11u; ++j)
      v461_bw_u16(w, g_mkt_ops[i].defaults[j]);
  }

  v461_bw_u32(w, g_mkt_raw_pair_cnt);
  for (i = 0; i < g_mkt_raw_pair_cnt; ++i) {
    v461_bw_str(w, g_mkt_raw_pairs[i].weap_name);
    v461_bw_u16(w, g_mkt_raw_pairs[i].part_slot);
    v461_bw_str(w, g_mkt_raw_pairs[i].att_asset_name);
  }

  v461_bw_u32(w, (uint32_t)(g_alt_row_cnt > 0 ? g_alt_row_cnt : 0));
  for (i = 0; i < (unsigned)(g_alt_row_cnt > 0 ? g_alt_row_cnt : 0); ++i) {
    v461_bw_str(w, g_alt_rows[i].c0);
    v461_bw_str(w, g_alt_rows[i].c1);
    v461_bw_str(w, g_alt_rows[i].c2);
  }

  v461_bw_u32(w, g_weap_def_cnt);
  for (i = 0; i < g_weap_def_cnt; ++i) {
    v461_bw_str(w, g_weap_defs[i].weapon);
    v461_bw_str(w, g_weap_defs[i].camo_item);
    v461_bw_u16(w, g_weap_defs[i].def_start);
    v461_bw_u8(w, g_weap_defs[i].def_count);
  }

  v461_bw_u32(w, g_weap_def_item_cnt);
  for (i = 0; i < g_weap_def_item_cnt; ++i)
    v461_bw_str(w, g_weap_def_items[i]);

  v461_bw_u32(w, g_camo_cnt);
  for (i = 0; i < g_camo_cnt; ++i) {
    v461_bw_str(w, g_camo_rows[i].item);
    v461_bw_u32(w, g_camo_rows[i].index);
  }

  v461_bw_u32(w, g_part_tag_cnt);
  for (i = 0; i < g_part_tag_cnt; ++i) {
    v461_bw_str(w, g_part_tags[i].weapon);
    v461_bw_str(w, g_part_tags[i].item);
    v461_bw_str(w, g_part_tags[i].tag);
  }

  v461_bw_u32(w, g_weap_str3_cnt);
  for (i = 0; i < g_weap_str3_cnt; ++i) {
    v461_bw_str(w, g_weap_str3_list[i].weapon);
    v461_bw_str(w, g_weap_str3_list[i].str3);
  }

  v461_bw_str(w, g_scanned_gt);
  return !w->failed;
}

static int attach_deserialize_base(const uint8_t *buf, size_t len) {
  v461_br_t r;
  uint32_t cnt, i;

  v461_br_init(&r, buf, len);
  memset(g_part_hash, 0, sizeof(g_part_hash));
  memset(g_blocks, 0, sizeof(g_blocks));
  g_next_block = 0;
  g_def_block = 0;
  g_att_asset_cnt = 0;
  g_mkt_item_cnt = 0;
  memset(g_mkt_id_to_idx, 0, sizeof(g_mkt_id_to_idx));
  g_mkt_op_cnt = 0;
  g_mkt_raw_pair_cnt = 0;
  g_alt_row_cnt = 0;
  g_weap_def_cnt = 0;
  g_weap_def_item_cnt = 0;
  g_camo_cnt = 0;
  g_part_tag_cnt = 0;
  g_weap_str3_cnt = 0;

  cnt = v461_br_u32(&r);
  if (r.failed || cnt >= V461_PART_HASH_MOD)
    return 0;
  for (i = 0; i < cnt; ++i) {
    uint16_t slot = v461_br_u16(&r);
    int is_null = 0;
    const char *s = v461_br_str(&r, &is_null);
    if (r.failed || slot >= V461_PART_HASH_MOD || is_null || !s)
      return 0;
    g_part_hash[slot] = arena_strdup(s);
  }

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > MAX_ATT_ASSETS)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int is_null = 0;
    const char *nm = v461_br_str(&r, &is_null);
    int alt_null = 0;
    const char *alt = v461_br_str(&r, &alt_null);
    uint32_t ecnt = v461_br_u32(&r);
    att_asset_t *dst = &g_att_assets[i];
    if (r.failed || is_null || !nm || ecnt > 512u)
      return 0;
    dst->name = arena_strdup(nm);
    dst->alt_weapon_name = (!alt_null && alt && alt[0]) ? arena_strdup(alt) : NULL;
    dst->count = ecnt;
    dst->entries = NULL;
    if (ecnt > 0u) {
      size_t bsz = (size_t)ecnt * sizeof(v461_attach_field_t);
      const uint8_t *eb = v461_br_bytes(&r, bsz);
      if (r.failed || !eb)
        return 0;
      dst->entries = (uint8_t *)malloc(bsz);
      if (!dst->entries)
        return 0;
      memcpy(dst->entries, eb, bsz);
    }
    g_att_asset_cnt = i + 1u;
  }

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > 65535u)
    return 0;
  free(g_mkt_items);
  g_mkt_items = (v461_mkt_item_entry_t *)calloc(cnt ? cnt : 1u,
                                                sizeof(*g_mkt_items));
  if (!g_mkt_items)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int n1 = 0, n2 = 0;
    v461_mkt_item_entry_t *dst = &g_mkt_items[i];
    const char *nm, *ic;
    dst->id = v461_br_u16(&r);
    dst->sub_index = v461_br_u16(&r);
    dst->b4 = v461_br_u8(&r);
    dst->category = v461_br_u8(&r);
    dst->flags = v461_br_u16(&r);
    nm = v461_br_str(&r, &n1);
    ic = v461_br_str(&r, &n2);
    if (r.failed)
      return 0;
    dst->name = (!n1 && nm) ? arena_strdup(nm) : "";
    dst->icon = (!n2 && ic) ? arena_strdup(ic) : "";
    g_mkt_id_to_idx[dst->id] = i + 1u;
  }
  g_mkt_item_cnt = cnt;

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > 128u)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int n1 = 0;
    const char *nm;
    uint32_t icnt, j;
    v461_mkt_operator_t *op = &g_mkt_ops[i];
    op->id = v461_br_u16(&r);
    nm = v461_br_str(&r, &n1);
    icnt = v461_br_u32(&r);
    if (r.failed || icnt > 65536u)
      return 0;
    op->name = (!n1 && nm) ? arena_strdup(nm) : "";
    op->item_count = icnt;
    if (icnt > 0u) {
      uint16_t *arr = (uint16_t *)malloc((size_t)icnt * sizeof(uint16_t));
      if (!arr)
        return 0;
      for (j = 0; j < icnt; ++j)
        arr[j] = v461_br_u16(&r);
      op->items = arr;
    } else {
      op->items = NULL;
    }
    for (j = 0; j < 11u; ++j)
      op->defaults[j] = v461_br_u16(&r);
    if (r.failed)
      return 0;
  }
  g_mkt_op_cnt = cnt;

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > 500000u)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int n1 = 0, n2 = 0;
    const char *wn = v461_br_str(&r, &n1);
    uint16_t pslot = v461_br_u16(&r);
    const char *an = v461_br_str(&r, &n2);
    if (r.failed)
      return 0;
    push_raw_pair((!n1 && wn) ? arena_strdup(wn) : "", pslot,
                  (!n2 && an) ? arena_strdup(an) : "");
  }

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > 64u)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int n0 = 0, n1 = 0, n2 = 0;
    const char *c0 = v461_br_str(&r, &n0);
    const char *c1 = v461_br_str(&r, &n1);
    const char *c2 = v461_br_str(&r, &n2);
    if (r.failed)
      return 0;
    g_alt_rows[i].c0 = (!n0 && c0) ? arena_strdup(c0) : "";
    g_alt_rows[i].c1 = (!n1 && c1) ? arena_strdup(c1) : "";
    g_alt_rows[i].c2 = (!n2 && c2) ? arena_strdup(c2) : "";
  }
  g_alt_row_cnt = (int)cnt;

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > 2048u)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int n0 = 0, n1 = 0;
    const char *wn = v461_br_str(&r, &n0);
    const char *ci = v461_br_str(&r, &n1);
    g_weap_defs[i].weapon = (!n0 && wn) ? arena_strdup(wn) : "";
    g_weap_defs[i].camo_item = (!n1 && ci) ? arena_strdup(ci) : "";
    g_weap_defs[i].def_start = v461_br_u16(&r);
    g_weap_defs[i].def_count = v461_br_u8(&r);
    if (r.failed)
      return 0;
  }
  g_weap_def_cnt = cnt;

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > 16384u)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int n0 = 0;
    const char *it = v461_br_str(&r, &n0);
    if (r.failed)
      return 0;
    g_weap_def_items[i] = (!n0 && it) ? arena_strdup(it) : "";
  }
  g_weap_def_item_cnt = cnt;

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > 4096u)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int n0 = 0;
    const char *it = v461_br_str(&r, &n0);
    uint32_t idx = v461_br_u32(&r);
    if (r.failed)
      return 0;
    g_camo_rows[i].item = (!n0 && it) ? arena_strdup(it) : "";
    g_camo_rows[i].index = idx;
  }
  g_camo_cnt = cnt;

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > 500000u)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int n0 = 0, n1 = 0, n2 = 0;
    const char *wn = v461_br_str(&r, &n0);
    const char *it = v461_br_str(&r, &n1);
    const char *tg = v461_br_str(&r, &n2);
    if (r.failed)
      return 0;
    push_part_tag((!n0 && wn) ? wn : "", (!n1 && it) ? it : "",
                  (!n2 && tg) ? tg : "");
  }

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > 2048u)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int n0 = 0, n1 = 0;
    const char *wn = v461_br_str(&r, &n0);
    const char *s3 = v461_br_str(&r, &n1);
    if (r.failed)
      return 0;
    g_weap_str3_list[i].weapon = (!n0 && wn) ? arena_strdup(wn) : "";
    g_weap_str3_list[i].str3 = (!n1 && s3) ? arena_strdup(s3) : "";
  }
  g_weap_str3_cnt = cnt;

  {
    int ngt = 0;
    const char *gt = v461_br_str(&r, &ngt);
    if (r.failed || r.pos != len)
      return 0;
    snprintf(g_scanned_gt, sizeof(g_scanned_gt), "%s", (!ngt && gt) ? gt : "");
  }
  g_mkt_loaded = (g_mkt_item_cnt > 0u) ? 1 : 0;
  return g_mkt_loaded;
}

static void rebuild_weapon_pairs_for_ncs(void) {
  unsigned i;
  int wtop, wid;

  memset(g_wcnt, 0, sizeof(g_wcnt));
  memset(g_wpairs, 0, sizeof(g_wpairs));
  g_total_pairs = 0;

  if (!g_blocks[0]) {
    g_blocks[0] = find_att_asset("none");
    g_blocks[1] = find_att_asset("nop");
    g_def_block = 1;
    g_next_block = 2;
  }

  /* Stage 1: direct weapon pairs from type 45 */
  for (i = 0; i < g_mkt_raw_pair_cnt; ++i) {
    int w = V461_NcsWeaponId(g_mkt_raw_pairs[i].weap_name);
    uint16_t pslot = g_mkt_raw_pairs[i].part_slot;
    uint16_t bidx = get_or_add_block(g_mkt_raw_pairs[i].att_asset_name);
    if (w > 0 && w < (int)V461_ATTACH_MAX_WEAPS && pslot > 0u &&
        g_wcnt[w] < V461_ATTACH_MAX_SLOTS && bidx != g_def_block) {
      uint8_t c = g_wcnt[w]++;
      g_wpairs[w][c][0] = pslot;
      g_wpairs[w][c][1] = bidx;
      ++g_total_pairs;
    }
  }

  /* Stage 3: sub_42FA00 alt-weapon propagation */
  wtop = V461_NcsWeaponTop();
  for (wid = 1; wid <= wtop && wid < (int)V461_ATTACH_MAX_WEAPS; ++wid) {
    const char *wn = V461_NcsWeaponName((unsigned)wid);
    const char *s3;
    int base_wid;
    uint8_t bc, k;
    if (!wn || !wn[0] || wn[0] == '*')
      continue;
    s3 = find_weap_str3(wn);
    if (!s3 || !s3[0])
      continue;
    base_wid = V461_NcsWeaponId(s3);
    if (base_wid <= 0 || base_wid >= (int)V461_ATTACH_MAX_WEAPS ||
        g_wcnt[base_wid] == 0)
      continue;
    bc = g_wcnt[base_wid];
    for (k = 0; k < bc; ++k) {
      uint16_t pslot = g_wpairs[base_wid][k][0];
      uint16_t bidx = g_wpairs[base_wid][k][1];
      uint8_t m, exists = 0;
      const char *pnm;
      int r, hit = -1;
      for (m = 0; m < g_wcnt[wid]; ++m) {
        if (g_wpairs[wid][m][0] == pslot) {
          exists = 1;
          break;
        }
      }
      if (exists)
        continue;
      pnm = (pslot < V461_PART_HASH_MOD) ? g_part_hash[pslot] : NULL;
      if (pnm) {
        for (r = 0; r < g_alt_row_cnt; ++r) {
          if (ci_eq(g_alt_rows[r].c1, pnm)) {
            hit = r;
            break;
          }
        }
      }
      if (hit >= 0) {
        const char *rep = g_alt_rows[hit].c2;
        uint16_t nb = get_or_add_block(rep);
        if (nb != 0u || !rep[0])
          bidx = nb;
      }
      if (g_wcnt[wid] < V461_ATTACH_MAX_SLOTS && bidx != g_def_block) {
        uint8_t c = g_wcnt[wid]++;
        g_wpairs[wid][c][0] = pslot;
        g_wpairs[wid][c][1] = bidx;
        ++g_total_pairs;
      }
    }
  }

  g_built_ncs_gen = V461_NcsGeneration();
}

static int ensure_base_loaded(const v461_ncs_paths_t *paths,
                              const char *zone_type, const char *mapname) {
  const char *zt = (zone_type && zone_type[0]) ? zone_type : "mp";
  const char *mp = mapname ? mapname : "";
  char gt_zone[64];

  if (!paths || !V461_PathsHaveZones(paths))
    return 0;

  if (!g_mkt_loaded) {
    uint64_t src_fp = V461_BinCacheSourceFingerprint(paths);
    char cname[64];
    uint8_t *cbuf = NULL;
    size_t clen = 0;
    snprintf(cname, sizeof(cname), "v461_attach_%016" PRIx64 ".bin", src_fp);
    if (V461_BinCacheLoad(cname, V461_ATTACH_CACHE_MAGIC,
                          V461_ATTACH_CACHE_SCHEMA, src_fp, &cbuf, &clen)) {
      int ok = attach_deserialize_base(cbuf, clen);
      free(cbuf);
      if (!ok) {
        g_mkt_loaded = 0;
        g_scanned_gt[0] = '\0';
      }
    }
    if (!g_mkt_loaded) {
      /* 1. Load type 43 + type 37 from common zones in client load order first
       * so all attachment assets exist */
      static const char *const base_zones[] = {
          "code_post_gfx_mp", "common_marketplace_lite",
          "common_marketplace_lite1", "common_mp"};
      unsigned i;
      for (i = 0; i < sizeof(base_zones) / sizeof(base_zones[0]); ++i)
        scan_zone_for_attach_and_tables(paths, base_zones[i], 0,
                                        i == 0 ? 1 : 0);
      scan_zone_for_attach_and_tables(paths, "common_gametype_mp", 0, 0);
      snprintf(g_scanned_gt, sizeof(g_scanned_gt), "common_gametype_mp");
      if (g_mkt_loaded) {
        v461_bw_t w;
        v461_bw_init(&w, 524288u);
        if (attach_serialize_base(&w))
          (void)V461_BinCacheSave(cname, V461_ATTACH_CACHE_MAGIC,
                                  V461_ATTACH_CACHE_SCHEMA, src_fp, w.data,
                                  w.len);
        v461_bw_free(&w);
      }
    }
  }

  snprintf(gt_zone, sizeof(gt_zone), "common_gametype_%s", zt);
  if (strcmp(g_scanned_gt, gt_zone) != 0) {
    scan_zone_for_attach_and_tables(paths, gt_zone, 0, 0);
    snprintf(g_scanned_gt, sizeof(g_scanned_gt), "%s", gt_zone);
  }

  if (mp[0] && strcmp(g_scanned_map, mp) != 0) {
    scan_zone_for_attach_and_tables(paths, mp, 1, 0);
    snprintf(g_scanned_map, sizeof(g_scanned_map), "%s", mp);
  }

  /* Scan active mod.ff for attachment/table overrides. */
  {
    static char g_scanned_mod_ff[260];
    const char *mff = (paths->mod_ff && paths->mod_ff[0]) ? paths->mod_ff : "";
    if (mff[0] && strcmp(g_scanned_mod_ff, mff) != 0) {
      scan_zone_for_attach_and_tables(paths, mff, 2, 0);
      snprintf(g_scanned_mod_ff, sizeof(g_scanned_mod_ff), "%s", mff);
    }
  }

  if (!g_mkt_loaded)
    return 0;

  if (g_built_ncs_gen != V461_NcsGeneration() || g_built_ncs_gen == 0u)
    rebuild_weapon_pairs_for_ncs();

  return 1;
}

/* ---- Internal Marketplace API (shared with v461_tables.c) ---- */

int V461_MarketEnsureLoaded(const v461_ncs_paths_t *paths) {
  if (g_mkt_loaded)
    return 1;
  return ensure_base_loaded(paths, "mp", "");
}

unsigned V461_MarketItemCount(void) { return g_mkt_item_cnt; }

const v461_mkt_item_entry_t *V461_MarketItems(void) { return g_mkt_items; }

const v461_mkt_item_entry_t *V461_MarketFindItemById(uint16_t id) {
  uint32_t idx = g_mkt_id_to_idx[id];
  return (idx > 0u && idx <= g_mkt_item_cnt) ? &g_mkt_items[idx - 1u] : NULL;
}

unsigned V461_MarketOperatorCount(void) { return g_mkt_op_cnt; }

const v461_mkt_operator_t *V461_MarketOperators(void) { return g_mkt_ops; }

/* ---- Public Attachment API ---- */

int V461_AttachBuildFromPaths(const v461_ncs_paths_t *paths,
                              const char *zone_type, const char *mapname) {
  if (!paths)
    return 0;
  if (!V461_NcsIsLoaded())
    V461_NcsBuild(paths, zone_type, mapname);
  return ensure_base_loaded(paths, zone_type, mapname);
}

int V461_AttachBuild(void) {
  v461_ncs_paths_t paths;
  char exe_buf[512];
  if (!V461_FillPathsFromCvars(&paths, exe_buf, sizeof(exe_buf)))
    return g_mkt_loaded ? 1 : 0;
  if (!V461_NcsIsLoaded())
    V461_NcsBuild(&paths, "mp", "");
  return ensure_base_loaded(&paths, "mp", "");
}

int V461_AttachIsLoaded(void) { return g_mkt_loaded; }

int V461_AttachPartIndex(const char *name) {
  uint16_t slot;
  if (!name || !name[0])
    return 0;
  if (!g_mkt_loaded)
    V461_AttachBuild();
  if (g_mkt_loaded) {
    slot = part_find_exact(name);
    if (slot)
      return (int)slot;
  }
  return (int)part_fnv(name);
}

const char *V461_AttachPartName(unsigned slot) {
  if (!g_mkt_loaded)
    V461_AttachBuild();
  return (slot > 0u && slot < V461_PART_HASH_MOD) ? g_part_hash[slot] : NULL;
}

const uint8_t *V461_AttachDefaultEntries(uint32_t *out_count) {
  const att_asset_t *def;
  if (!g_mkt_loaded)
    V461_AttachBuild();
  if (g_mkt_loaded && g_built_ncs_gen != V461_NcsGeneration())
    rebuild_weapon_pairs_for_ncs();
  def = (g_def_block < MAX_ATT_BLOCKS) ? g_blocks[g_def_block] : NULL;
  if (out_count)
    *out_count = def ? def->count : 0u;
  return def ? def->entries : NULL;
}

const uint8_t *V461_AttachWeaponSlotEntries(unsigned weapon_id,
                                            unsigned part_slot,
                                            uint32_t *out_count) {
  uint8_t k;
  if (out_count)
    *out_count = 0u;
  if (!g_mkt_loaded)
    V461_AttachBuild();
  if (!g_mkt_loaded)
    return NULL;
  if (g_built_ncs_gen != V461_NcsGeneration())
    rebuild_weapon_pairs_for_ncs();
  if (weapon_id == 0u || weapon_id >= V461_ATTACH_MAX_WEAPS || part_slot == 0u)
    return NULL;
  for (k = 0; k < g_wcnt[weapon_id]; ++k) {
    if (g_wpairs[weapon_id][k][0] == part_slot) {
      uint16_t bidx = g_wpairs[weapon_id][k][1];
      const att_asset_t *a = (bidx < MAX_ATT_BLOCKS) ? g_blocks[bidx] : NULL;
      if (!a)
        return NULL;
      if (out_count)
        *out_count = a->count;
      return a->entries ? a->entries : (const uint8_t *)"";
    }
  }
  return NULL;
}

const char *V461_AttachSlotAltWeaponName(unsigned weapon_id,
                                         unsigned part_slot) {
  uint8_t k;
  if (!g_mkt_loaded)
    V461_AttachBuild();
  if (!g_mkt_loaded)
    return NULL;
  if (g_built_ncs_gen != V461_NcsGeneration())
    rebuild_weapon_pairs_for_ncs();
  if (weapon_id == 0u || weapon_id >= V461_ATTACH_MAX_WEAPS)
    return NULL;
  for (k = 0; k < g_wcnt[weapon_id]; ++k) {
    if (g_wpairs[weapon_id][k][0] == (uint16_t)part_slot) {
      uint16_t bidx = g_wpairs[weapon_id][k][1];
      const att_asset_t *a = (bidx < MAX_ATT_BLOCKS) ? g_blocks[bidx] : NULL;
      return (a && a->alt_weapon_name && a->alt_weapon_name[0])
                 ? a->alt_weapon_name
                 : NULL;
    }
  }
  return NULL;
}

unsigned V461_AttachTotalPairs(void) {
  if (!g_mkt_loaded)
    V461_AttachBuild();
  if (g_mkt_loaded && g_built_ncs_gen != V461_NcsGeneration())
    rebuild_weapon_pairs_for_ncs();
  return g_total_pairs;
}

unsigned V461_AttachWeaponPairCount(unsigned weapon_id) {
  if (!g_mkt_loaded)
    V461_AttachBuild();
  if (g_mkt_loaded && g_built_ncs_gen != V461_NcsGeneration())
    rebuild_weapon_pairs_for_ncs();
  return (weapon_id > 0u && weapon_id < V461_ATTACH_MAX_WEAPS)
             ? g_wcnt[weapon_id]
             : 0u;
}

int V461_AttachWeaponPairAt(unsigned weapon_id, unsigned idx,
                            uint16_t *out_slot, const uint8_t **out_entries,
                            uint32_t *out_count) {
  uint16_t bidx;
  const att_asset_t *a;
  if (!g_mkt_loaded)
    V461_AttachBuild();
  if (g_mkt_loaded && g_built_ncs_gen != V461_NcsGeneration())
    rebuild_weapon_pairs_for_ncs();
  if (weapon_id == 0u || weapon_id >= V461_ATTACH_MAX_WEAPS ||
      idx >= g_wcnt[weapon_id])
    return 0;
  if (out_slot)
    *out_slot = g_wpairs[weapon_id][idx][0];
  bidx = g_wpairs[weapon_id][idx][1];
  a = (bidx < MAX_ATT_BLOCKS) ? g_blocks[bidx] : NULL;
  if (out_entries)
    *out_entries = a ? a->entries : NULL;
  if (out_count)
    *out_count = a ? a->count : 0u;
  return 1;
}

int V461_AttachSlotSetting(unsigned weapon_id, unsigned offset) {
  uint8_t k;
  if (!g_mkt_loaded)
    V461_AttachBuild();
  if (!g_mkt_loaded)
    return 0;
  if (g_built_ncs_gen != V461_NcsGeneration())
    rebuild_weapon_pairs_for_ncs();
  if (weapon_id == 0u || weapon_id >= V461_ATTACH_MAX_WEAPS)
    return 0;
  for (k = 0; k < g_wcnt[weapon_id]; ++k) {
    uint16_t bidx = g_wpairs[weapon_id][k][1];
    const att_asset_t *a = (bidx < MAX_ATT_BLOCKS) ? g_blocks[bidx] : NULL;
    uint32_t e;
    if (!a || !a->entries)
      continue;
    for (e = 0; e < a->count; ++e) {
      unsigned off = (unsigned)a->entries[12u * e + 4u] |
                     ((unsigned)a->entries[12u * e + 5u] << 8);
      if (off == offset)
        return (int)g_wpairs[weapon_id][k][0];
    }
  }
  return 0;
}

int V461_AttachWeaponDefaults(const char *gun_name, char items[][48],
                              int max_items) {
  unsigned i, k;
  if (!gun_name || !gun_name[0])
    return -1;
  if (!g_mkt_loaded)
    V461_AttachBuild();
  for (i = 0; i < g_weap_def_cnt; ++i) {
    if (strcmp(g_weap_defs[i].weapon, gun_name) == 0 ||
        ci_eq(g_weap_defs[i].weapon, gun_name)) {
      int n = 0;
      for (k = 0; k < g_weap_defs[i].def_count && n < max_items; ++k) {
        snprintf(items[n], 48u, "%s",
                 g_weap_def_items[g_weap_defs[i].def_start + k]);
        ++n;
      }
      return n;
    }
  }
  return -1;
}

unsigned V461_AttachCamoIndex(const char *cam_item) {
  unsigned i;
  if (!cam_item || !ci_prefix(cam_item, "cam_"))
    return 0;
  if (!g_mkt_loaded)
    V461_AttachBuild();
  for (i = 0; i < g_camo_cnt; ++i) {
    if (ci_eq(g_camo_rows[i].item, cam_item))
      return g_camo_rows[i].index;
  }
  return 0;
}

unsigned V461_AttachWeaponDefaultCamo(const char *gun_name) {
  unsigned i;
  if (!gun_name || !gun_name[0])
    return 0;
  if (!g_mkt_loaded)
    V461_AttachBuild();
  for (i = 0; i < g_weap_def_cnt; ++i) {
    if (ci_eq(g_weap_defs[i].weapon, gun_name)) {
      if (g_weap_defs[i].camo_item && g_weap_defs[i].camo_item[0])
        return V461_AttachCamoIndex(g_weap_defs[i].camo_item);
      return 0;
    }
  }
  return 0;
}

const char *V461_AttachPartTag(const char *weapon_name, const char *part_item) {
  unsigned i;
  if (!weapon_name || !part_item)
    return NULL;
  if (!g_mkt_loaded)
    V461_AttachBuild();
  for (i = 0; i < g_part_tag_cnt; ++i) {
    if (ci_eq(g_part_tags[i].weapon, weapon_name) &&
        ci_eq(g_part_tags[i].item, part_item))
      return g_part_tags[i].tag;
  }
  return NULL;
}

unsigned V461_AttachWeaponPartRowCount(void) {
  if (!g_mkt_loaded)
    V461_AttachBuild();
  return g_part_tag_cnt;
}

int V461_AttachWeaponPartRowAt(unsigned idx, const char **out_weapon,
                               const char **out_item, const char **out_tag) {
  if (!g_mkt_loaded)
    V461_AttachBuild();
  if (idx >= g_part_tag_cnt)
    return 0;
  if (out_weapon)
    *out_weapon = g_part_tags[idx].weapon;
  if (out_item)
    *out_item = g_part_tags[idx].item;
  if (out_tag)
    *out_tag = g_part_tags[idx].tag;
  return 1;
}
