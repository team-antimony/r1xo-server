/* CoD Online 3.19.26.22 native type-36/37/39/45 player anims, operators, tables
 * & class schema. SPDX-License-Identifier: AGPL-3.0-or-later */
#include "v461_tables.h"
#include "codol_assets.h"
#include "codol_load_blocks.h"
#include "v461_attach.h"
#include "v461_bin_cache.h"
#include "v461_market_internal.h"
#include "qcommon_io.h"
#include "sys_main.h"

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

/* ---- Local string pool ---- */

static char *g_tpool;
static size_t g_tpool_used, g_tpool_cap;

static const char *tpool_strdup(const char *s) {
  size_t len;
  char *dst;
  if (!s || !s[0])
    return "";
  len = strlen(s) + 1u;
  if (len > g_tpool_cap - g_tpool_used) {
    size_t ncap = len > 131072u ? len * 2u : 131072u;
    char *nb = (char *)malloc(ncap);
    if (!nb)
      return "";
    g_tpool = nb;
    g_tpool_used = 0;
    g_tpool_cap = ncap;
  }
  dst = g_tpool + g_tpool_used;
  memcpy(dst, s, len);
  g_tpool_used += len;
  return dst;
}

/* ---- Stream helpers ---- */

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
  if (ptr != V461_PTR_NULL && b)
    *out = CODOL_LoadBlockString(b, ptr);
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

/* =========================================================================
 * 1. Native Player Animations (mp/playeranim.script +
 * animtrees/multiplayer.atr)
 * ========================================================================= */

#define MAX_PLAYER_ANIMS 1024u
static const char *g_player_anims[MAX_PLAYER_ANIMS];
static unsigned g_player_anim_cnt;

typedef struct {
  char name[64];
  int keep_case; /* 1 for turretanim */
} script_anim_ref_t;

typedef struct atr_node_s {
  char name[64];
  char script_name[64];
  uint8_t is_complete;
  uint8_t is_additive;
  uint8_t in_bgs_indices;
  uint8_t tree_included;
  unsigned child_cnt;
  unsigned child_cap;
  struct atr_node_s **children;
} atr_node_t;

static void strip_c_comments(char *buf) {
  char *p = buf;
  while (*p) {
    if (p[0] == '/' && p[1] == '/') {
      while (*p && *p != '\n' && *p != '\r')
        *p++ = ' ';
    } else if (p[0] == '/' && p[1] == '*') {
      *p++ = ' ';
      *p++ = ' ';
      while (*p && !(p[0] == '*' && p[1] == '/')) {
        if (*p != '\n' && *p != '\r')
          *p = ' ';
        ++p;
      }
      if (*p) {
        *p++ = ' ';
        *p++ = ' ';
      }
    } else {
      ++p;
    }
  }
}

static unsigned parse_playeranim_script_refs(char *script_text,
                                             script_anim_ref_t *refs,
                                             unsigned max_refs) {
  unsigned cnt = 0;
  char *line = script_text;

  strip_c_comments(script_text);
  while (*line) {
    char *eol = strpbrk(line, "\r\n");
    char *p = line;
    char kw[32], anim[64], next_tok[32];
    int nread = 0;
    if (eol) {
      char ch = *eol;
      *eol = '\0';
      while (*p && isspace((unsigned char)*p))
        ++p;
      if (sscanf(p, "%31s %63s%n", kw, anim, &nread) == 2 &&
          (ci_eq(kw, "both") || ci_eq(kw, "legs") || ci_eq(kw, "torso") ||
           ci_eq(kw, "turret"))) {
        int is_turret = 0;
        const char *rest = p + nread;
        unsigned i, found = 0;
        while (*rest) {
          while (*rest && isspace((unsigned char)*rest))
            ++rest;
          if (!*rest)
            break;
          if (sscanf(rest, "%31s%n", next_tok, &nread) == 1) {
            if (ci_eq(next_tok, "turretanim"))
              is_turret = 1;
            rest += nread;
          } else {
            break;
          }
        }
        for (i = 0; i < cnt; ++i) {
          if (ci_eq(refs[i].name, anim)) {
            found = 1;
            break;
          }
        }
        if (!found && cnt < max_refs) {
          size_t k;
          if (is_turret) {
            snprintf(refs[cnt].name, sizeof(refs[cnt].name), "%s", anim);
          } else {
            for (k = 0; anim[k] && k + 1u < sizeof(refs[cnt].name); ++k)
              refs[cnt].name[k] = (char)tolower((unsigned char)anim[k]);
            refs[cnt].name[k] = '\0';
          }
          refs[cnt].keep_case = is_turret;
          ++cnt;
        }
      }
      *eol = ch;
      line = eol + 1;
      while (*line == '\r' || *line == '\n')
        ++line;
    } else {
      break;
    }
  }
  return cnt;
}

static const char *atr_next_token(const char **cur, char *tok, size_t tok_sz) {
  const char *p = *cur;
  size_t n = 0;
  while (*p && isspace((unsigned char)*p))
    ++p;
  if (!*p) {
    *cur = p;
    tok[0] = '\0';
    return NULL;
  }
  if (*p == '{' || *p == '}' || *p == ':') {
    tok[0] = *p++;
    tok[1] = '\0';
    *cur = p;
    return tok;
  }
  while (*p && !isspace((unsigned char)*p) && *p != '{' && *p != '}' &&
         *p != ':') {
    if (n + 1u < tok_sz)
      tok[n++] = *p;
    ++p;
  }
  tok[n] = '\0';
  *cur = p;
  return tok;
}

static atr_node_t *atr_alloc_node(const char *name) {
  atr_node_t *n = (atr_node_t *)calloc(1, sizeof(*n));
  if (n && name)
    snprintf(n->name, sizeof(n->name), "%s", name);
  return n;
}

static void atr_free_node(atr_node_t *n) {
  unsigned i;
  if (!n)
    return;
  for (i = 0; i < n->child_cnt; ++i)
    atr_free_node(n->children[i]);
  free(n->children);
  free(n);
}

static void atr_add_child(atr_node_t *parent, atr_node_t *child) {
  if (parent->child_cnt == parent->child_cap) {
    unsigned ncap = parent->child_cap ? parent->child_cap * 2u : 16u;
    atr_node_t **nb =
        (atr_node_t **)realloc(parent->children, (size_t)ncap * sizeof(*nb));
    if (!nb)
      return;
    parent->children = nb;
    parent->child_cap = ncap;
  }
  parent->children[parent->child_cnt++] = child;
}

static void atr_parse_block(const char **cur, atr_node_t *parent, int is_root) {
  char tok[64];
  for (;;) {
    const char *save = *cur;
    if (!atr_next_token(cur, tok, sizeof(tok)))
      break;
    if (strcmp(tok, "}") == 0) {
      if (!is_root)
        break;
      continue;
    }
    if (strcmp(tok, "{") == 0 || strcmp(tok, ":") == 0)
      continue;
    {
      atr_node_t *child = atr_alloc_node(tok);
      if (!child)
        break;
      atr_add_child(parent, child);
      /* Peek for ':' modifiers and/or '{' children */
      for (;;) {
        save = *cur;
        if (!atr_next_token(cur, tok, sizeof(tok)))
          break;
        if (strcmp(tok, ":") == 0) {
          /* Modifiers until newline or '{' */
          for (;;) {
            const char *p = *cur;
            while (*p == ' ' || *p == '\t')
              ++p;
            if (!*p || *p == '\r' || *p == '\n' || *p == '{' || *p == '}') {
              *cur = p;
              break;
            }
            if (!atr_next_token(cur, tok, sizeof(tok)))
              break;
            if (ci_eq(tok, "complete"))
              child->is_complete = 1;
            else if (ci_eq(tok, "additive"))
              child->is_additive = 1;
          }
        } else if (strcmp(tok, "{") == 0) {
          atr_parse_block(cur, child, 0);
          break;
        } else {
          *cur = save;
          break;
        }
      }
    }
  }
  /* Scr_AnimTreeParse prepends each child to parent's linked list -> reverse
   * array */
  if (parent->child_cnt > 1u) {
    unsigned i = 0, j = parent->child_cnt - 1u;
    while (i < j) {
      atr_node_t *tmp = parent->children[i];
      parent->children[i] = parent->children[j];
      parent->children[j] = tmp;
      ++i;
      --j;
    }
  }
}

static void atr_mark_all_descendants(atr_node_t *n) {
  unsigned i;
  n->tree_included = 1;
  for (i = 0; i < n->child_cnt; ++i)
    atr_mark_all_descendants(n->children[i]);
}

static int atr_mark_references(atr_node_t *n, const script_anim_ref_t *refs,
                               unsigned ref_cnt, int is_root) {
  unsigned i;
  int any_child = 0;

  if (!is_root) {
    /* 0x404D80 BG_FindAnims explicitly looks up subtrees torso, legs, turning,
     * code */
    if (ci_eq(n->name, "torso") || ci_eq(n->name, "legs") ||
        ci_eq(n->name, "turning") || ci_eq(n->name, "code")) {
      n->tree_included = 1;
    }
    for (i = 0; i < ref_cnt; ++i) {
      if (ci_eq(n->name, refs[i].name)) {
        n->tree_included = 1;
        n->in_bgs_indices = 1;
        snprintf(n->script_name, sizeof(n->script_name), "%s", refs[i].name);
        if (n->is_complete)
          atr_mark_all_descendants(n);
        break;
      }
    }
  }

  for (i = 0; i < n->child_cnt; ++i) {
    if (atr_mark_references(n->children[i], refs, ref_cnt, 0))
      any_child = 1;
  }
  if (any_child && !is_root)
    n->tree_included = 1;
  return n->tree_included;
}

static void atr_assign_slots(const atr_node_t *parent, unsigned *next_free) {
  unsigned i, n_inc = 0, child_slot, pass;

  for (i = 0; i < parent->child_cnt; ++i) {
    if (parent->children[i]->tree_included)
      ++n_inc;
  }
  if (n_inc == 0u)
    return;

  child_slot = *next_free;
  *next_free += n_inc;

  for (pass = 0u; pass <= 1u; ++pass) {
    for (i = 0; i < parent->child_cnt; ++i) {
      const atr_node_t *c = parent->children[i];
      unsigned c_pass;
      unsigned my_slot;
      if (!c->tree_included)
        continue;
      c_pass = (c->child_cnt > 0u && c->is_additive) ? 1u : 0u;
      if (c_pass != pass)
        continue;
      my_slot = child_slot++;
      if (my_slot < MAX_PLAYER_ANIMS) {
        g_player_anims[my_slot] =
            c->in_bgs_indices ? tpool_strdup(c->script_name) : "unused";
      }
      if (c->child_cnt > 0u)
        atr_assign_slots(c, next_free);
    }
  }
}

static void build_player_anims_from_rawfiles(char *script_buf, char *atr_buf) {
  script_anim_ref_t *refs = (script_anim_ref_t *)calloc(2048u, sizeof(*refs));
  unsigned ref_cnt, next_free = 1u;
  atr_node_t *root;
  const char *cur;

  if (!refs)
    return;
  ref_cnt = parse_playeranim_script_refs(script_buf, refs, 2048u);
  strip_c_comments(atr_buf);
  root = atr_alloc_node("root");
  if (root) {
    cur = atr_buf;
    atr_parse_block(&cur, root, 1);
    atr_mark_references(root, refs, ref_cnt, 1);
    g_player_anims[0] = "root";
    atr_assign_slots(root, &next_free);
    g_player_anim_cnt =
        next_free <= MAX_PLAYER_ANIMS ? next_free : MAX_PLAYER_ANIMS;
    atr_free_node(root);
  }
  free(refs);
}

/* =========================================================================
 * 2. Operators Gender, Juggernaut Items & SplashTable
 * ========================================================================= */

typedef struct {
  const char *op_name;
  int gender; /* 0 = male, 1 = female, -1 = unknown */
} char_gender_t;

static char_gender_t g_char_genders[128];
static unsigned g_char_gender_cnt;

typedef struct {
  uint16_t id;
  uint8_t type; /* 0=fja, 1=fpa, 2=han, 3=heg */
  uint8_t prio;
} jugg_item_t;

static jugg_item_t g_jugg_items[4096];
static unsigned g_jugg_item_cnt;

static const char *g_splash_rows[2048];
static unsigned g_splash_row_cnt;

static void parse_cocharitemscha(const codol_asset_t *a,
                                 const codol_load_blocks_t *b) {
  size_t pos = sizeof(v461_stringtable_header_t);
  const char *nm = NULL;
  int cols = (int)rd_u32(a->data + 4);
  int rows = (int)rd_u32(a->data + 8);
  const uint8_t *cells = NULL;
  int r;

  if (cols <= 26 || rows <= 0 || cols > 128 || rows > 512)
    return;
  if (!skip_ptr_str(a, &pos, rd_u32(a->data + 0), b, &nm) || !nm ||
      !ci_eq(nm, "mp/cocharitemscha.csv"))
    return;
  if (!take_bytes(a, &pos, (size_t)(cols * rows) * 8u, &cells))
    return;

  g_char_gender_cnt = 0;
  for (r = 0; r < rows; ++r) {
    const char *c0 = NULL, *c26 = NULL;
    int col;
    for (col = 0; col < cols; ++col) {
      const char *val = NULL;
      skip_ptr_str(a, &pos, rd_u32(cells + (size_t)(r * cols + col) * 8u), b,
                   &val);
      if (col == 0)
        c0 = val;
      if (col == 26)
        c26 = val;
    }
    if (c0 && c0[0] && g_char_gender_cnt < 128u) {
      int g = -1;
      if (c26 && (c26[0] == 'f' || c26[0] == 'F'))
        g = 1;
      else if (c26 && (c26[0] == 'm' || c26[0] == 'M'))
        g = 0;
      g_char_genders[g_char_gender_cnt].op_name = tpool_strdup(c0);
      g_char_genders[g_char_gender_cnt].gender = g;
      ++g_char_gender_cnt;
    }
  }
}

static void parse_splashtable(const codol_asset_t *a,
                              const codol_load_blocks_t *b) {
  size_t pos = sizeof(v461_stringtable_header_t);
  const char *nm = NULL;
  int cols = (int)rd_u32(a->data + 4);
  int rows = (int)rd_u32(a->data + 8);
  const uint8_t *cells = NULL;
  int r;

  if (cols < 1 || rows <= 0 || cols > 128 || rows > 2048)
    return;
  if (!skip_ptr_str(a, &pos, rd_u32(a->data + 0), b, &nm) || !nm ||
      !ci_eq(nm, "mp/splashtable.csv"))
    return;
  if (!take_bytes(a, &pos, (size_t)(cols * rows) * 8u, &cells))
    return;

  g_splash_row_cnt = 0;
  for (r = 0; r < rows && g_splash_row_cnt < 2048u; ++r) {
    const char *c0 = NULL;
    int col;
    for (col = 0; col < cols; ++col) {
      const char *val = NULL;
      skip_ptr_str(a, &pos, rd_u32(cells + (size_t)(r * cols + col) * 8u), b,
                   &val);
      if (col == 0)
        c0 = val;
    }
    g_splash_rows[g_splash_row_cnt++] = tpool_strdup(c0 ? c0 : "");
  }
}

static int lookup_op_gender(const char *op_name) {
  unsigned i;
  if (!op_name || !op_name[0])
    return -1;
  for (i = 0; i < g_char_gender_cnt; ++i) {
    if (ci_eq(g_char_genders[i].op_name, op_name))
      return g_char_genders[i].gender;
  }
  return -1;
}

static void build_jugg_items_from_market(void) {
  static const char *const type_pfxs[4] = {"fja_", "fpa_", "han_", "heg_"};
  static const char *const prio_sfxs[] = {"_wargodjugg1", "s11wargod1",
                                          "_mr17wargod", "mr18wargodhelmet1",
                                          "esportsbundle_wargod"};
  unsigned cnt = V461_MarketItemCount(), i;
  const v461_mkt_item_entry_t *items = V461_MarketItems();

  g_jugg_item_cnt = 0;
  for (i = 0; i < cnt && g_jugg_item_cnt < 4096u; ++i) {
    const v461_mkt_item_entry_t *e = &items[i];
    unsigned t, p;
    uint8_t prio = 0;
    size_t nlen;
    if (e->category != 3u || !e->name || !e->name[0])
      continue;
    for (t = 0; t < 4u; ++t) {
      if (ci_prefix(e->name, type_pfxs[t]))
        break;
    }
    if (t == 4u)
      continue;
    nlen = strlen(e->name);
    for (p = 0; p < sizeof(prio_sfxs) / sizeof(prio_sfxs[0]); ++p) {
      size_t slen = strlen(prio_sfxs[p]);
      if (nlen >= slen && ci_eq(e->name + nlen - slen, prio_sfxs[p])) {
        prio = (uint8_t)(p + 1u);
        break;
      }
    }
    g_jugg_items[g_jugg_item_cnt].id = e->id;
    g_jugg_items[g_jugg_item_cnt].type = (uint8_t)t;
    g_jugg_items[g_jugg_item_cnt].prio = prio;
    ++g_jugg_item_cnt;
  }
}

/* =========================================================================
 * 3. Playerdata Class Layout (mp/playerdata.def, type 39)
 * ========================================================================= */

#define MAX_CLASS_LEAVES 4096u
static v461_class_leaf_t g_class_leaves[MAX_CLASS_LEAVES];
static unsigned g_class_leaf_cnt;

typedef struct {
  const char *name;
  uint32_t kind;
  uint32_t index;
  uint32_t logical_index;
} sd_prop_t;

typedef struct {
  uint32_t count;
  uint32_t logical_count;
  sd_prop_t *props;
} sd_struct_t;

typedef struct {
  uint32_t count_or_enum;
  uint32_t elem_kind;
  uint32_t elem_index;
} sd_array_t;

static int8_t sd_kind_byte_size(uint32_t kind) {
  switch (kind) {
  case 0:
  case 8:
    return 4;
  case 1:
  case 2:
    return 1;
  case 9:
    return 2;
  default:
    return 0;
  }
}

static const sd_prop_t *sd_find_prop(const sd_struct_t *st, const char *name) {
  uint32_t i;
  for (i = 0; i < st->count; ++i) {
    if (st->props[i].name && strcmp(st->props[i].name, name) == 0)
      return &st->props[i];
  }
  return NULL;
}

static void push_class_leaf(const char *field, int klass, int index,
                            int32_t off, int8_t sz, int8_t bit) {
  if (g_class_leaf_cnt >= MAX_CLASS_LEAVES || sz == 0)
    return;
  g_class_leaves[g_class_leaf_cnt].field = field;
  g_class_leaves[g_class_leaf_cnt].klass = (int16_t)klass;
  g_class_leaves[g_class_leaf_cnt].index = (int16_t)index;
  g_class_leaves[g_class_leaf_cnt].offset = off;
  g_class_leaves[g_class_leaf_cnt].size = sz;
  g_class_leaves[g_class_leaf_cnt].bit = bit;
  ++g_class_leaf_cnt;
}

static void parse_playerdata_def(const codol_asset_t *a,
                                 const codol_load_blocks_t *b) {
  size_t pos = sizeof(v461_structdata_header_t);
  const char *nm = NULL;
  uint32_t def_cnt, i;
  const uint8_t *defs_raw = NULL;

  if (a->type != V461_ASSET_STRUCTDATA ||
      a->size < sizeof(v461_structdata_header_t))
    return;
  def_cnt = rd_u32(a->data + 4);
  if (!def_cnt || !rd_u32(a->data + 8))
    return;
  if (!skip_ptr_str(a, &pos, rd_u32(a->data + 0), b, &nm) || !nm ||
      !ci_eq(nm, "mp/playerdata.def"))
    return;
  if (!take_bytes(a, &pos, (size_t)def_cnt * sizeof(v461_structdata_def_t),
                  &defs_raw))
    return;

  for (i = 0; i < def_cnt; ++i) {
    const uint8_t *d = defs_raw + (size_t)i * sizeof(v461_structdata_def_t);
    uint32_t ec = rd_u32(d + 8), sc = rd_u32(d + 16), ic = rd_u32(d + 24),
             eac = rd_u32(d + 32);
    uint32_t root_kind = rd_u32(d + 40), root_idx = rd_u32(d + 44);
    uint32_t om_cnt = rd_u32(d + 52);
    const uint8_t *recs = NULL, *mems = NULL, *om_raw = NULL;
    sd_struct_t *structs = NULL;
    sd_array_t *iarrays = NULL;
    uint32_t j, k;

    /* Skip enums */
    if (rd_u32(d + 12)) {
      if (!take_bytes(a, &pos, (size_t)ec * 12u, &recs))
        return;
      for (j = 0; j < ec; ++j) {
        uint32_t mc = rd_u32(recs + j * 12u);
        if (rd_u32(recs + j * 12u + 8u)) {
          if (!take_bytes(a, &pos, (size_t)mc * 8u, &mems))
            return;
          for (k = 0; k < mc; ++k)
            skip_ptr_str(a, &pos, rd_u32(mems + k * 8u), b, NULL);
        }
      }
    }

    /* Read structs */
    if (rd_u32(d + 20) && sc > 0u) {
      if (!take_bytes(a, &pos, (size_t)sc * sizeof(v461_structdata_struct_t),
                      &recs))
        return;
      structs = (sd_struct_t *)calloc(sc, sizeof(*structs));
      if (!structs)
        return;
      for (j = 0; j < sc; ++j) {
        const uint8_t *sr = recs + (size_t)j * sizeof(v461_structdata_struct_t);
        uint32_t pc = rd_u32(sr + 0);
        structs[j].count = pc;
        structs[j].logical_count = rd_u32(sr + 16u);
        if (rd_u32(sr + 4u) && pc > 0u) {
          if (!take_bytes(a, &pos, (size_t)pc * sizeof(v461_structdata_prop_t),
                          &mems))
            break;
          structs[j].props = (sd_prop_t *)calloc(pc, sizeof(sd_prop_t));
          for (k = 0; k < pc; ++k) {
            const uint8_t *pr =
                mems + (size_t)k * sizeof(v461_structdata_prop_t);
            const char *pnm = NULL;
            skip_ptr_str(a, &pos, rd_u32(pr + 0), b, &pnm);
            if (structs[j].props) {
              structs[j].props[k].name = tpool_strdup(pnm ? pnm : "");
              structs[j].props[k].kind = rd_u32(pr + 4u);
              structs[j].props[k].index = rd_u32(pr + 8u);
              structs[j].props[k].logical_index = rd_u32(pr + 12u);
            }
          }
        }
      }
    }

    /* Read indexed arrays */
    if (rd_u32(d + 28) && ic > 0u) {
      if (take_bytes(a, &pos, (size_t)ic * sizeof(v461_structdata_array_t),
                     &recs)) {
        iarrays = (sd_array_t *)calloc(ic, sizeof(*iarrays));
        if (iarrays) {
          for (j = 0; j < ic; ++j) {
            const uint8_t *ar =
                recs + (size_t)j * sizeof(v461_structdata_array_t);
            iarrays[j].count_or_enum = rd_u32(ar + 0);
            iarrays[j].elem_kind = rd_u32(ar + 4u);
            iarrays[j].elem_index = rd_u32(ar + 8u);
          }
        }
      }
    }

    /* Skip enum arrays */
    if (rd_u32(d + 36) && eac > 0u)
      take_bytes(a, &pos, (size_t)eac * sizeof(v461_structdata_array_t), NULL);

    /* Read offset map */
    if (rd_u32(d + 56) && om_cnt > 0u)
      take_bytes(a, &pos, (size_t)om_cnt * 4u, &om_raw);

    /* Extract class layout from latest definition */
    if (i + 1u == def_cnt && structs && iarrays && om_raw && root_kind == 5u &&
        root_idx < sc) {
      static const char *const class_fields[] = {"deathstreak",
                                                 "killstreaks",
                                                 "lethal",
                                                 "meleeWpn",
                                                 "perks",
                                                 "primaryAttach",
                                                 "primaryBase",
                                                 "secondaryAttach",
                                                 "secondaryBase",
                                                 "special",
                                                 "tactical",
                                                 "wildcards",
                                                 "lethalDoubleAmmo",
                                                 "tacticalDoubleAmmo",
                                                 "swordWpn"};
      const sd_struct_t *root = &structs[root_idx];
      const sd_prop_t *cur_char = sd_find_prop(root, "currentCharacterIndex");
      const sd_prop_t *wclasses = sd_find_prop(root, "weaponClasses");

      g_class_leaf_cnt = 0;
      if (cur_char && cur_char->logical_index < om_cnt) {
        uint32_t off = rd_u32(om_raw + cur_char->logical_index * 4u);
        push_class_leaf("currentCharacterIndex", -1, 0, (int32_t)off,
                        sd_kind_byte_size(cur_char->kind), -1);
      }
      if (wclasses && wclasses->kind == 6u && wclasses->index < ic) {
        const sd_array_t *ca = &iarrays[wclasses->index];
        if (ca->elem_kind == 5u && ca->elem_index < sc) {
          const sd_struct_t *cst = &structs[ca->elem_index];
          uint32_t c, f_idx;
          int has_sword_prop = sd_find_prop(cst, "swordWpn") != NULL;
          for (c = 0; c < ca->count_or_enum; ++c) {
            uint32_t base_log =
                wclasses->logical_index + cst->logical_count * c;
            for (f_idx = 0;
                 f_idx < sizeof(class_fields) / sizeof(class_fields[0]);
                 ++f_idx) {
              const char *fname = class_fields[f_idx];
              const sd_prop_t *fp = sd_find_prop(cst, fname);
              if (!fp)
                continue;
              if (fp->kind == 6u && fp->index < ic) {
                const sd_array_t *fa = &iarrays[fp->index];
                int8_t esz = sd_kind_byte_size(fa->elem_kind);
                uint32_t ai;
                for (ai = 0; ai < fa->count_or_enum; ++ai) {
                  uint32_t li = base_log + fp->logical_index + ai;
                  if (li < om_cnt) {
                    uint32_t off = rd_u32(om_raw + li * 4u);
                    push_class_leaf(fname, (int)c, (int)ai, (int32_t)off, esz,
                                    -1);
                  }
                }
              } else if (fp->kind == 2u) {
                uint32_t li = base_log + fp->logical_index;
                if (li < om_cnt) {
                  uint32_t bit_addr = rd_u32(om_raw + li * 4u);
                  push_class_leaf(fname, (int)c, 0, (int32_t)(bit_addr >> 3), 1,
                                  (int8_t)(bit_addr & 7u));
                }
              } else {
                uint32_t li = base_log + fp->logical_index;
                if (li < om_cnt) {
                  uint32_t off = rd_u32(om_raw + li * 4u);
                  push_class_leaf(fname, (int)c, 0, (int32_t)off,
                                  sd_kind_byte_size(fp->kind), -1);
                }
              }
            }
          }
          if (!has_sword_prop) {
            for (c = 0; c < ca->count_or_enum; ++c)
              push_class_leaf("swordWpn", (int)c, 0, (int32_t)(15159u + 4u * c),
                              4, -1);
          }
        }
      }
    }

    if (structs) {
      for (j = 0; j < sc; ++j)
        free(structs[j].props);
      free(structs);
    }
    free(iarrays);
  }
}

/* =========================================================================
 * 4. Orchestration & Public API
 * ========================================================================= */

static int g_tables_loaded;

static char *g_raw_playeranim_script;
static size_t g_raw_playeranim_script_len;
static char *g_raw_playeranim_defines;
static size_t g_raw_playeranim_defines_len;
static char *g_raw_playeranim_types;
static size_t g_raw_playeranim_types_len;
static char *g_raw_multiplayer_atr;
static size_t g_raw_multiplayer_atr_len;

static void store_raw_copy(char **dst, size_t *dst_len, const uint8_t *src,
                           size_t len) {
  char *buf;
  if (!src || !len)
    return;
  buf = (char *)malloc(len + 1);
  if (!buf)
    return;
  memcpy(buf, src, len);
  buf[len] = '\0';
  free(*dst);
  *dst = buf;
  *dst_len = len;
}

#define V461_TABLES_CACHE_MAGIC 0x54424C34u /* "TBL4" */
#define V461_TABLES_CACHE_SCHEMA 1u

static int tables_serialize(v461_bw_t *w) {
  unsigned i;
  v461_bw_u32(w, g_player_anim_cnt);
  for (i = 0; i < g_player_anim_cnt; ++i)
    v461_bw_str(w, g_player_anims[i]);

  v461_bw_u32(w, g_char_gender_cnt);
  for (i = 0; i < g_char_gender_cnt; ++i) {
    v461_bw_str(w, g_char_genders[i].op_name);
    v461_bw_i32(w, (int32_t)g_char_genders[i].gender);
  }

  v461_bw_u32(w, g_splash_row_cnt);
  for (i = 0; i < g_splash_row_cnt; ++i)
    v461_bw_str(w, g_splash_rows[i]);

  v461_bw_u32(w, g_class_leaf_cnt);
  for (i = 0; i < g_class_leaf_cnt; ++i) {
    v461_bw_str(w, g_class_leaves[i].field);
    v461_bw_i16(w, g_class_leaves[i].klass);
    v461_bw_i16(w, g_class_leaves[i].index);
    v461_bw_i32(w, g_class_leaves[i].offset);
    v461_bw_u8(w, (uint8_t)g_class_leaves[i].size);
    v461_bw_u8(w, (uint8_t)g_class_leaves[i].bit);
  }

  v461_bw_u32(w, (uint32_t)g_raw_playeranim_script_len);
  if (g_raw_playeranim_script_len && g_raw_playeranim_script)
    v461_bw_bytes(w, g_raw_playeranim_script, g_raw_playeranim_script_len);

  v461_bw_u32(w, (uint32_t)g_raw_playeranim_defines_len);
  if (g_raw_playeranim_defines_len && g_raw_playeranim_defines)
    v461_bw_bytes(w, g_raw_playeranim_defines, g_raw_playeranim_defines_len);

  v461_bw_u32(w, (uint32_t)g_raw_playeranim_types_len);
  if (g_raw_playeranim_types_len && g_raw_playeranim_types)
    v461_bw_bytes(w, g_raw_playeranim_types, g_raw_playeranim_types_len);

  v461_bw_u32(w, (uint32_t)g_raw_multiplayer_atr_len);
  if (g_raw_multiplayer_atr_len && g_raw_multiplayer_atr)
    v461_bw_bytes(w, g_raw_multiplayer_atr, g_raw_multiplayer_atr_len);

  return !w->failed;
}

static int tables_deserialize(const uint8_t *buf, size_t len) {
  v461_br_t r;
  uint32_t cnt, i;

  v461_br_init(&r, buf, len);
  g_player_anim_cnt = 0;
  g_char_gender_cnt = 0;
  g_splash_row_cnt = 0;
  g_class_leaf_cnt = 0;

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > MAX_PLAYER_ANIMS)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int is_null = 0;
    const char *s = v461_br_str(&r, &is_null);
    if (r.failed)
      return 0;
    g_player_anims[i] = (!is_null && s) ? tpool_strdup(s) : "unused";
  }
  g_player_anim_cnt = cnt;

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > 128u)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int is_null = 0;
    const char *s = v461_br_str(&r, &is_null);
    int32_t g = v461_br_i32(&r);
    if (r.failed)
      return 0;
    g_char_genders[i].op_name = (!is_null && s) ? tpool_strdup(s) : "";
    g_char_genders[i].gender = (int)g;
  }
  g_char_gender_cnt = cnt;

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > 2048u)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int is_null = 0;
    const char *s = v461_br_str(&r, &is_null);
    if (r.failed)
      return 0;
    g_splash_rows[i] = (!is_null && s) ? tpool_strdup(s) : "";
  }
  g_splash_row_cnt = cnt;

  cnt = v461_br_u32(&r);
  if (r.failed || cnt > MAX_CLASS_LEAVES)
    return 0;
  for (i = 0; i < cnt; ++i) {
    int is_null = 0;
    const char *s = v461_br_str(&r, &is_null);
    g_class_leaves[i].field = (!is_null && s) ? tpool_strdup(s) : "";
    g_class_leaves[i].klass = v461_br_i16(&r);
    g_class_leaves[i].index = v461_br_i16(&r);
    g_class_leaves[i].offset = v461_br_i32(&r);
    g_class_leaves[i].size = (int8_t)v461_br_u8(&r);
    g_class_leaves[i].bit = (int8_t)v461_br_u8(&r);
    if (r.failed)
      return 0;
  }
  g_class_leaf_cnt = cnt;

  {
    uint32_t rlen;
    const uint8_t *rb;

    rlen = v461_br_u32(&r);
    rb = rlen ? v461_br_bytes(&r, rlen) : NULL;
    if (r.failed)
      return 0;
    if (rlen && rb)
      store_raw_copy(&g_raw_playeranim_script, &g_raw_playeranim_script_len, rb,
                     rlen);

    rlen = v461_br_u32(&r);
    rb = rlen ? v461_br_bytes(&r, rlen) : NULL;
    if (r.failed)
      return 0;
    if (rlen && rb)
      store_raw_copy(&g_raw_playeranim_defines, &g_raw_playeranim_defines_len,
                     rb, rlen);

    rlen = v461_br_u32(&r);
    rb = rlen ? v461_br_bytes(&r, rlen) : NULL;
    if (r.failed)
      return 0;
    if (rlen && rb)
      store_raw_copy(&g_raw_playeranim_types, &g_raw_playeranim_types_len, rb,
                     rlen);

    rlen = v461_br_u32(&r);
    rb = rlen ? v461_br_bytes(&r, rlen) : NULL;
    if (r.failed || r.pos != len)
      return 0;
    if (rlen && rb)
      store_raw_copy(&g_raw_multiplayer_atr, &g_raw_multiplayer_atr_len, rb,
                     rlen);
  }

  return (g_player_anim_cnt > 0u) ? 1 : 0;
}

int V461_TablesBuildFromPaths(const v461_ncs_paths_t *paths) {
  uint64_t src_fp;
  char cname[64];

  if (g_tables_loaded)
    return 1;
  if (!paths || !V461_PathsHaveZones(paths))
    return 0;

  {
    int t_start = Sys_Milliseconds();
    int ok_market;

    /* Ensure MarketplaceData (type 45) is loaded via v461_attach */
    ok_market = V461_MarketEnsureLoaded(paths);
    Com_Printf(CON_CHANNEL_SERVER, "CoDOL boot timing: tables.marketplace %d ms\n", Sys_Milliseconds() - t_start);
    if (!ok_market)
      return 0;
  }
  build_jugg_items_from_market();

  src_fp = V461_BinCacheSourceFingerprint(paths);
  if (paths->mod_ff && paths->mod_ff[0])
    src_fp = V461_BinCacheFnv64U64(src_fp, V461_BinCacheFileFingerprint(paths->mod_ff));
  snprintf(cname, sizeof(cname), "v461_tables_%016" PRIx64 ".bin", src_fp);
  {
    uint8_t *cbuf = NULL;
    size_t clen = 0;
    if (V461_BinCacheLoad(cname, V461_TABLES_CACHE_MAGIC,
                          V461_TABLES_CACHE_SCHEMA, src_fp, &cbuf, &clen)) {
      int ok = tables_deserialize(cbuf, clen);
      free(cbuf);
      if (ok && V461_MarketOperatorCount() > 0u) {
        g_tables_loaded = 1;
        return 1;
      }
    }
  }

  /* 0. Active mod.ff overrides (first-wins for splashtable, playerdata,
   * cocharitemscha, and playeranim rawfiles before stock IIPS zones). */
  if (paths->mod_ff && paths->mod_ff[0]) {
    codol_zone_t z;
    codol_load_blocks_t b;
    unsigned idx, fail = 0;
    int ok;
    memset(&z, 0, sizeof(z));
    memset(&b, 0, sizeof(b));
    if (CODOL_OpenFastFile(&z, paths->mod_ff,
                           paths->client_exe ? paths->client_exe : "")) {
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
          break;
        if (a.type == V461_ASSET_STRINGTABLE) {
          if (g_splash_row_cnt == 0u)
            parse_splashtable(&a, ok ? &b : NULL);
          if (g_char_gender_cnt == 0u)
            parse_cocharitemscha(&a, ok ? &b : NULL);
        } else if (a.type == V461_ASSET_STRUCTDATA && g_class_leaf_cnt == 0u) {
          parse_playerdata_def(&a, ok ? &b : NULL);
        }
      }
      if (ok)
        CODOL_FreeLoadBlocks(&b);
      CODOL_CloseZone(&z);
    }
  }

  /* 1. code_post_gfx_mp.ff -> mp/playerdata.def (type 39) & mp/splashtable.csv
   * (type 37) */
  {
    codol_zone_t z;
    codol_load_blocks_t b;
    unsigned idx;
    memset(&z, 0, sizeof(z));
    memset(&b, 0, sizeof(b));
    if (V461_OpenZone(paths, "code_post_gfx_mp", 0, &z)) {
      if (CODOL_BeginZoneReplay(&z, &b)) {
        for (idx = 0; idx < z.asset_count; ++idx) {
          codol_asset_t a;
          if (!CODOL_ZoneAsset(&z, idx, &a))
            break;
          if (a.type == V461_ASSET_STRINGTABLE && g_splash_row_cnt == 0u)
            parse_splashtable(&a, &b);
          else if (a.type == V461_ASSET_STRUCTDATA && g_class_leaf_cnt == 0u)
            parse_playerdata_def(&a, &b);
          if (a.type == V461_ASSET_MARKETPLACE)
            break; /* both type 37 splashtable & type 39 playerdata precede type
                      45 */
          (void)CODOL_ReplayZoneAsset(&z, idx, &b);
        }
        CODOL_FreeLoadBlocks(&b);
      }
      CODOL_CloseZone(&z);
    }
  }

  /* 2. common_marketplace_lite.ff -> mp/cocharitemscha.csv (type 37) */
  {
    codol_zone_t z;
    codol_load_blocks_t b;
    unsigned idx, fail = 0;
    int ok;
    memset(&z, 0, sizeof(z));
    memset(&b, 0, sizeof(b));
    if (V461_OpenZone(paths, "common_marketplace_lite", 0, &z)) {
      ok = CODOL_ReplayZone(&z, &b, &fail);
      if (!ok && CODOL_BeginZoneReplay(&z, &b)) {
        ok = 1;
        for (idx = 0; idx < z.asset_count; ++idx) {
          if (CODOL_ReplayZoneAsset(&z, idx, &b) != 1)
            break;
        }
      }
      for (idx = 0; idx < z.asset_count && g_char_gender_cnt == 0u; ++idx) {
        codol_asset_t a;
        if (CODOL_ZoneAsset(&z, idx, &a) && a.type == V461_ASSET_STRINGTABLE)
          parse_cocharitemscha(&a, ok ? &b : NULL);
      }
      if (ok)
        CODOL_FreeLoadBlocks(&b);
      CODOL_CloseZone(&z);
    }
  }

  /* 3. common_mp.ff -> mp/playeranim*.{script,txt} & animtrees/multiplayer.atr
   * (type 36) */
  {
    codol_zone_t z;
    codol_load_blocks_t b;
    unsigned idx, fail = 0;
    int ok;
    uint8_t *script_bytes = NULL, *defines_bytes = NULL, *types_bytes = NULL,
            *atr_bytes = NULL;
    size_t script_sz = 0, defines_sz = 0, types_sz = 0, atr_sz = 0;
    memset(&z, 0, sizeof(z));
    memset(&b, 0, sizeof(b));
    if (V461_OpenZone(paths, "common_mp", 0, &z)) {
      ok = CODOL_ReplayZone(&z, &b, &fail);
      if (!ok && CODOL_BeginZoneReplay(&z, &b)) {
        ok = 1;
        for (idx = 0; idx < z.asset_count; ++idx) {
          if (CODOL_ReplayZoneAsset(&z, idx, &b) != 1)
            break;
        }
      }
      for (idx = 0; idx < z.asset_count && (!script_bytes || !defines_bytes ||
                                            !types_bytes || !atr_bytes);
           ++idx) {
        codol_asset_t a;
        size_t pos = sizeof(v461_rawfile_header_t);
        const char *nm = NULL;
        if (!CODOL_ZoneAsset(&z, idx, &a) || a.type != V461_ASSET_RAWFILE ||
            a.size < sizeof(v461_rawfile_header_t))
          continue;
        if (!skip_ptr_str(&a, &pos, rd_u32(a.data + 0), ok ? &b : NULL, &nm) ||
            !nm)
          continue;
        if (!script_bytes && ci_eq(nm, "mp/playeranim.script"))
          (void)CODOL_ReadRawFile(&a, &script_bytes, &script_sz);
        else if (!defines_bytes && ci_eq(nm, "mp/playeranim_defines.script"))
          (void)CODOL_ReadRawFile(&a, &defines_bytes, &defines_sz);
        else if (!types_bytes && ci_eq(nm, "mp/playeranimtypes.txt"))
          (void)CODOL_ReadRawFile(&a, &types_bytes, &types_sz);
        else if (!atr_bytes && ci_eq(nm, "animtrees/multiplayer.atr"))
          (void)CODOL_ReadRawFile(&a, &atr_bytes, &atr_sz);
      }
      store_raw_copy(&g_raw_playeranim_script, &g_raw_playeranim_script_len,
                     script_bytes, script_sz);
      store_raw_copy(&g_raw_playeranim_defines, &g_raw_playeranim_defines_len,
                     defines_bytes, defines_sz);
      store_raw_copy(&g_raw_playeranim_types, &g_raw_playeranim_types_len,
                     types_bytes, types_sz);
      store_raw_copy(&g_raw_multiplayer_atr, &g_raw_multiplayer_atr_len,
                     atr_bytes, atr_sz);
      if (script_bytes && atr_bytes)
        build_player_anims_from_rawfiles((char *)script_bytes,
                                         (char *)atr_bytes);
      free(script_bytes);
      free(defines_bytes);
      free(types_bytes);
      free(atr_bytes);
      if (ok)
        CODOL_FreeLoadBlocks(&b);
      CODOL_CloseZone(&z);
    }
  }

  g_tables_loaded =
      (g_player_anim_cnt > 0u && V461_MarketOperatorCount() > 0u) ? 1 : 0;
  if (g_tables_loaded) {
    v461_bw_t w;
    v461_bw_init(&w, 262144u);
    if (tables_serialize(&w))
      (void)V461_BinCacheSave(cname, V461_TABLES_CACHE_MAGIC,
                              V461_TABLES_CACHE_SCHEMA, src_fp, w.data, w.len);
    v461_bw_free(&w);
  }
  return g_tables_loaded;
}


int V461_TablesBuild(void) {
  v461_ncs_paths_t paths;
  char exe_buf[512];
  if (g_tables_loaded)
    return 1;
  if (!V461_FillPathsFromCvars(&paths, exe_buf, sizeof(exe_buf)))
    return 0;
  {
    int t_start = Sys_Milliseconds();
    int ok = V461_TablesBuildFromPaths(&paths);
    Com_Printf(CON_CHANNEL_SERVER, "CoDOL boot timing: tables.total %d ms (ok %d)\n", Sys_Milliseconds() - t_start, ok);
    return ok;
  }
}

int V461_TablesIsLoaded(void) { return g_tables_loaded; }

unsigned V461_TablesPlayerAnimCount(void) {
  if (!g_tables_loaded)
    V461_TablesBuild();
  return g_player_anim_cnt;
}

const char *V461_TablesPlayerAnimName(unsigned idx) {
  if (!g_tables_loaded)
    V461_TablesBuild();
  return (idx < g_player_anim_cnt && g_player_anims[idx]) ? g_player_anims[idx]
                                                          : NULL;
}

unsigned V461_TablesPlayerAnimByName(const char *name) {
  unsigned i;
  if (!name || !name[0])
    return 0;
  if (!g_tables_loaded)
    V461_TablesBuild();
  for (i = 1u; i < g_player_anim_cnt; ++i) {
    if (g_player_anims[i] && ci_eq(g_player_anims[i], name))
      return i;
  }
  return 0;
}

unsigned V461_TablesOperatorCount(void) {
  if (!g_tables_loaded)
    V461_TablesBuild();
  return V461_MarketOperatorCount();
}

int V461_TablesOperatorAt(unsigned idx, unsigned *out_id, const char **out_name,
                          const uint16_t **out_items, unsigned *out_count,
                          int *out_gender) {
  const v461_mkt_operator_t *ops;
  if (!g_tables_loaded)
    V461_TablesBuild();
  if (idx >= V461_MarketOperatorCount())
    return 0;
  ops = V461_MarketOperators();
  if (out_id)
    *out_id = ops[idx].id;
  if (out_name)
    *out_name = ops[idx].name;
  if (out_items)
    *out_items = ops[idx].items;
  if (out_count)
    *out_count = ops[idx].item_count;
  if (out_gender)
    *out_gender = lookup_op_gender(ops[idx].name);
  return 1;
}

unsigned V461_TablesCharacterItemByName(const char *op_name) {
  unsigned cnt, i, fallback = 545u;
  const v461_mkt_operator_t *ops;
  if (!g_tables_loaded)
    V461_TablesBuild();
  cnt = V461_MarketOperatorCount();
  ops = V461_MarketOperators();
  for (i = 0; i < cnt; ++i) {
    if (ci_eq(ops[i].name, "cha_INFbaseA"))
      fallback = ops[i].id;
    if (op_name && op_name[0] && ci_eq(ops[i].name, op_name))
      return ops[i].id;
  }
  return fallback;
}

unsigned V461_TablesJuggItemCount(void) {
  if (!g_tables_loaded)
    V461_TablesBuild();
  return g_jugg_item_cnt;
}

int V461_TablesJuggItemAt(unsigned idx, uint16_t *out_id, uint8_t *out_type,
                          uint8_t *out_prio) {
  if (!g_tables_loaded)
    V461_TablesBuild();
  if (idx >= g_jugg_item_cnt)
    return 0;
  if (out_id)
    *out_id = g_jugg_items[idx].id;
  if (out_type)
    *out_type = g_jugg_items[idx].type;
  if (out_prio)
    *out_prio = g_jugg_items[idx].prio;
  return 1;
}

unsigned V461_TablesMarketItemCount(void) {
  if (!g_tables_loaded)
    V461_TablesBuild();
  return V461_MarketItemCount();
}

int V461_TablesMarketItemAt(unsigned idx, int *out_id, const char **out_name,
                            uint8_t *out_cat, char out_group[8]) {
  const v461_mkt_item_entry_t *items;
  const char *nm;
  if (!g_tables_loaded)
    V461_TablesBuild();
  if (idx >= V461_MarketItemCount())
    return 0;
  items = V461_MarketItems();
  nm = items[idx].name ? items[idx].name : "";
  if (out_id)
    *out_id = (int)items[idx].id;
  if (out_name)
    *out_name = nm;
  if (out_cat)
    *out_cat = items[idx].category;
  if (out_group) {
    out_group[0] = '\0';
    if (items[idx].category == 3u && strlen(nm) >= 4u && nm[3] == '_') {
      out_group[0] = (char)tolower((unsigned char)nm[0]);
      out_group[1] = (char)tolower((unsigned char)nm[1]);
      out_group[2] = (char)tolower((unsigned char)nm[2]);
      out_group[3] = '\0';
    }
  }
  return 1;
}

int V461_TablesSplashRow(const char *name) {
  int r;
  if (!name || !name[0])
    return -1;
  if (!g_tables_loaded)
    V461_TablesBuild();
  for (r = (int)g_splash_row_cnt - 1; r >= 0; --r) {
    if (g_splash_rows[r] && ci_eq(g_splash_rows[r], name))
      return r;
  }
  return -1;
}

unsigned V461_TablesClassLeafCount(void) {
  if (!g_tables_loaded)
    V461_TablesBuild();
  return g_class_leaf_cnt;
}

const v461_class_leaf_t *V461_TablesClassLeafAt(unsigned idx) {
  if (!g_tables_loaded)
    V461_TablesBuild();
  return idx < g_class_leaf_cnt ? &g_class_leaves[idx] : NULL;
}

const char *V461_TablesRawFile(const char *name, size_t *out_len) {
  if (!name || !name[0])
    return NULL;
  if (!g_tables_loaded)
    V461_TablesBuild();
  if (ci_eq(name, "mp/playeranim.script")) {
    if (out_len)
      *out_len = g_raw_playeranim_script_len;
    return g_raw_playeranim_script;
  }
  if (ci_eq(name, "mp/playeranim_defines.script")) {
    if (out_len)
      *out_len = g_raw_playeranim_defines_len;
    return g_raw_playeranim_defines;
  }
  if (ci_eq(name, "mp/playeranimtypes.txt")) {
    if (out_len)
      *out_len = g_raw_playeranim_types_len;
    return g_raw_playeranim_types;
  }
  if (ci_eq(name, "animtrees/multiplayer.atr")) {
    if (out_len)
      *out_len = g_raw_multiplayer_atr_len;
    return g_raw_multiplayer_atr;
  }
  return NULL;
}
