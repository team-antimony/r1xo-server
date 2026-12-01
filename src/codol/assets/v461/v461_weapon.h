/* CoD Online 3.19.26.22 native type-28 (WeaponDef) anim & ammo/clip key builder.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef V461_WEAPON_H
#define V461_WEAPON_H

#include "v461_types.h"
#include "v461_ncs.h"

#ifdef __cplusplus
extern "C" {
#endif

#define V461_WEAPDEF_SIZE       4124u
#define V461_QA_WEAPDEF_SIZE    3624u
#define V461_WEAP_OFF_ANIMS     124u   /* szXAnimsRightHanded[62] */
#define V461_WEAP_ANIM_SLOTS    62u
#define V461_WEAP_OFF_AMMO_NAME 2024u  /* 0x7E8 szAmmoName */
#define V461_WEAP_OFF_CLIP_NAME 2032u  /* 0x7F0 szClipName */

/* Build / refresh weapon anims and ammo/clip keys from mounted 3.19 zones
 * (using V461_NcsWeaponTop / V461_NcsWeaponName + CODOL_319ZoneWeaponRecord).
 * Returns 1 if at least one zone weapon was indexed, 0 otherwise. */
int V461_WeaponBuild(void);

/* Standalone zone-path builder (for unit tests without full engine archive registry). */
int V461_WeaponBuildFromPaths(const v461_ncs_paths_t *paths, const char *zone_type, const char *mapname);

int V461_WeaponIsLoaded(void);

/* Lowest slot (1..61) in weapon's right-handed anim table matching clip, or -1. */
int V461_WeaponAnimSlot(const char *weapon, const char *clip);

/* Lowest weapon ID sharing ammoName / clipName (-1 if empty).
 * Returns 1 if id is indexed, 0 if unknown. */
int V461_WeaponKeys(unsigned id, int *ammo_key, int *clip_key);

/* Project a 4,124-byte 3.19 zone WeaponDef into QA's 3,624-byte layout (pointers zeroed).
 * Returns pointer to cached QA-projected record, or NULL if unknown. */
const uint8_t *V461_WeaponQaProjection(const char *name);

/* Raw 4,124-byte 3.19 zone WeaponDef header for weapon id (NULL if unknown). */
const uint8_t *V461_WeaponRawHeader(unsigned id);

#ifdef __cplusplus
}
#endif

#endif /* V461_WEAPON_H */
