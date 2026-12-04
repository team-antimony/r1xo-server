/* CoD Online 3.19.26.22 native type-36/37/39/45 player anims, operators, tables & class schema.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef V461_TABLES_H
#define V461_TABLES_H

#include "v461_types.h"
#include "v461_ncs.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    const char *field;  /* e.g. "currentCharacterIndex", "primaryBase", "swordWpn", ... */
    int16_t     klass;  /* -1 for root fields, 0..59 for weaponClasses[klass] */
    int16_t     index;  /* array index (0 for scalars) */
    int32_t     offset; /* byte offset in playerdata record */
    int8_t      size;   /* 1, 2, or 4 */
    int8_t      bit;    /* -1 for byte/short/int, 0..7 for bool bitfield */
} v461_class_leaf_t;

/* Build / refresh player animations, operators, splash table, and playerdata class layout
 * from mounted 3.19 zones (using server cvars). Returns 1 if loaded, 0 otherwise. */
int V461_TablesBuild(void);

/* Standalone zone-path builder (for unit tests). */
int V461_TablesBuildFromPaths(const v461_ncs_paths_t *paths);

int V461_TablesIsLoaded(void);

/* ---- Player animations (mp/playeranim.script + animtrees/multiplayer.atr, type 36) ---- */
unsigned V461_TablesPlayerAnimCount(void);
const char *V461_TablesPlayerAnimName(unsigned idx);
unsigned V461_TablesPlayerAnimByName(const char *name);

/* ---- Operators & customization lists (type 45 + mp/coCharItemsCha.csv type 37) ---- */
unsigned V461_TablesOperatorCount(void);
int V461_TablesOperatorAt(unsigned idx, unsigned *out_id, const char **out_name,
                          const uint16_t **out_items, unsigned *out_count, int *out_gender);

/* Lookup 3.19 character marketplace item ID by operator name (e.g. "cha_ghost"), fallback 545 (cha_INFbaseA). */
unsigned V461_TablesCharacterItemByName(const char *op_name);

/* ---- Juggernaut wargod customization items (fja/fpa/han/heg from type 45) ---- */
unsigned V461_TablesJuggItemCount(void);
int V461_TablesJuggItemAt(unsigned idx, uint16_t *out_id, uint8_t *out_type, uint8_t *out_prio);

/* ---- Marketplace items for loadout translation (type 45) ---- */
unsigned V461_TablesMarketItemCount(void);
int V461_TablesMarketItemAt(unsigned idx, int *out_id, const char **out_name,
                            uint8_t *out_cat, char out_group[8]);

/* ---- SplashTable lookup (mp/splashTable.csv, type 37 in code_post_gfx_mp.ff) ---- */
int V461_TablesSplashRow(const char *name);

/* ---- Playerdata class layout leaves (mp/playerdata.def, type 39 in code_post_gfx_mp.ff) ---- */
unsigned V461_TablesClassLeafCount(void);
const v461_class_leaf_t *V461_TablesClassLeafAt(unsigned idx);

/* ---- Native 3.19 rawfiles cached from common_mp.ff (mp/playeranim*, animtrees/multiplayer.atr) ---- */
const char *V461_TablesRawFile(const char *name, size_t *out_len);

#ifdef __cplusplus
}
#endif

#endif /* V461_TABLES_H */
