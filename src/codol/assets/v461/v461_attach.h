/* CoD Online 3.19.26.22 native type-43 (WeaponAttachment) + type-45/37 part & override builder.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef V461_ATTACH_H
#define V461_ATTACH_H

#include "v461_types.h"
#include "v461_ncs.h"

#ifdef __cplusplus
extern "C" {
#endif

#define V461_PART_HASH_MOD    0x3FFDu  /* 16381-slot part hash table (dword_1978640, sub_42F4C0) */
#define V461_ATTACH_MAX_WEAPS 2048u
#define V461_ATTACH_MAX_SLOTS 64u

/* Build / refresh attachment override tables, part hash slots, and weapon part metadata
 * from mounted 3.19 zones (using server cvars). Returns 1 if loaded, 0 otherwise. */
int V461_AttachBuild(void);

/* Standalone zone-path builder (for unit tests without full engine archive registry). */
int V461_AttachBuildFromPaths(const v461_ncs_paths_t *paths, const char *zone_type, const char *mapname);

int V461_AttachIsLoaded(void);

/* Look up 3.19 part hash slot (1..16380) in 0x1978640 (matching sub_42F650 / sub_42F4C0).
 * Falls back to collision-free FNV-1a mod 0x3FFD if name is not in the loaded part table. */
int V461_AttachPartIndex(const char *name);

/* Reverse lookup: part name at slot (1..16380), or NULL if empty. */
const char *V461_AttachPartName(unsigned slot);

/* Default ("nop") 12-byte override entries applied when a (weapon, slot) pair has no explicit override. */
const uint8_t *V461_AttachDefaultEntries(uint32_t *out_count);

/* Explicit 12-byte override entries for (weapon_id, part_slot), or NULL if not overridden. */
const uint8_t *V461_AttachWeaponSlotEntries(unsigned weapon_id, unsigned part_slot, uint32_t *out_count);

/* Alt weapon name (WeaponDef +3716 / 0x0E84) set by (weapon_id, part_slot), e.g. "gl_m4_mp" or "shotgun_m4_mp",
 * or NULL if this attachment does not define an underbarrel/alt weapon. */
const char *V461_AttachSlotAltWeaponName(unsigned weapon_id, unsigned part_slot);

/* Total explicit (weapon_id, part_slot) override pairs across all weapons. */
unsigned V461_AttachTotalPairs(void);

/* Enumerate explicit override pairs on weapon_id: idx in 0..count-1. Returns 1 if valid, 0 at end. */
unsigned V461_AttachWeaponPairCount(unsigned weapon_id);
int V461_AttachWeaponPairAt(unsigned weapon_id, unsigned idx,
                            uint16_t *out_slot, const uint8_t **out_entries, uint32_t *out_count);

/* Find first part slot on weapon_id that overrides WeaponDef byte offset `offset` (e.g. 3820 for akimbo), or 0. */
int V461_AttachSlotSetting(unsigned weapon_id, unsigned offset);

/* Default "y"-flagged part item names for `gun_name` from 3.19 mp/coWeapItemsWEA.csv (col 10+ triples).
 * Returns count >= 0 if gun has a row in coWeapItemsWEA, or -1 if gun has no row. */
int V461_AttachWeaponDefaults(const char *gun_name, char items[][48], int max_items);

/* Default camo index (1..255) declared on `gun_name` in 3.19 mp/coWeapItemsWEA.csv + mp/coWeapItems/cam.csv, or 0. */
unsigned V461_AttachWeaponDefaultCamo(const char *gun_name);

/* 3.19 camo index (1..255) for camo item `cam_item` (from mp/coWeapItems/cam.csv), or 0. */
unsigned V461_AttachCamoIndex(const char *cam_item);

/* Attachment bone tag for (`weapon_name`, `part_item`) from 3.19 mp/coWeapItems/<cat>.csv, or NULL. */
const char *V461_AttachPartTag(const char *weapon_name, const char *part_item);

/* Enumerate all (`item`, `tag`) rows for `weapon_name` in 3.19 mp/coWeapItems/<cat>.csv. */
unsigned V461_AttachWeaponPartRowCount(void);
int V461_AttachWeaponPartRowAt(unsigned idx, const char **out_weapon, const char **out_item, const char **out_tag);

#ifdef __cplusplus
}
#endif

#endif /* V461_ATTACH_H */
