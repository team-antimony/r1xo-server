/* CoD Online 3.19.26.22 native type-44 (NetConstStrings) loader & configstring
 * builder. SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef V461_NCS_H
#define V461_NCS_H

#include "v461_types.h"

#ifdef __cplusplus
extern "C" {
#endif

enum {
  V461_CAT_MDL = 0,
  V461_CAT_MAT = 1,
  V461_CAT_VEH = 2,
  V461_CAT_VFX = 3,
  V461_CAT_LOC = 4,
  V461_CAT_SND = 5,
  V461_CAT_SNL = 6,
  V461_CAT_SHK = 7,
  V461_CAT_MNU = 8,
  V461_CAT_TAG = 9,
  V461_CAT_HIC = 10,
  V461_CAT_MIC = 11,
  V461_CAT_SEL = 12,
  V461_CAT_WEP = 13,
  V461_CAT_HNT = 14,
  V461_CAT_FXT = 15,
  V461_CAT_NTK = 16,
  V461_CAT_STS = 17,
  V461_CAT_ANI = 18,
  V461_CAT_ATR = 19,
  V461_CAT_CODINFO_DVAR = 20,
  V461_CAT_CODINFOVALUE_DVAR = 21,
  V461_CAT_NETWORK_DVAR = 22
};

typedef struct {
  char *zone_dir;      /* e.g. client_shipRetail/chinese */
  char *map_zone_dirs; /* semicolon-separated extra 3.19 map zone dirs */
  char *usermap_dirs;  /* semicolon-separated usermap roots
                          (<root>/<map>/<map>.ff) */
  char *client_exe;    /* path to client exe/key source */
  char *mod_ff;        /* optional active mod.ff path (applied after map) */
  char *session_map;   /* optional coop session zone (e.g. coop_survival_mp_terminal_cls) */
} v461_ncs_paths_t;

/* Resolve a 3.19 zone LOOSE file using usermaps -> zone_dir -> map_zone_dirs
 * precedence. Returns 1 if an existing .ff file was found and written to out, 0
 * otherwise. IIPS-only zones have no path; V461_OpenZone reads those. */
int V461_ResolveZonePath(const v461_ncs_paths_t *paths, const char *zone_name,
                         int is_map_zone, char *out, size_t out_sz);

/* 1 when these paths can supply a zone: a loose directory is configured or
 * 3.19 IIPS is. */
int V461_PathsHaveZones(const v461_ncs_paths_t *paths);

/* Open a zone with the resolver's precedence, falling back to the ff_*.ifs
 * member in memory when no loose file exists. Returns 1 and fills out (owned by
 * the caller, CODOL_CloseZone) or 0. */
struct codol_zone_s;
int V461_OpenZone(const v461_ncs_paths_t *paths, const char *zone_name,
                  int is_map_zone, struct codol_zone_s *out);

/* Populate v461_ncs_paths_t from server cvars (codol_319ZonePath,
 * codol_319MapZonePath, codol_usermapsPath, codol_clientExe / fs_basepath).
 * Returns 1 when a loose directory or IIPS is available. */
int V461_FillPathsFromCvars(v461_ncs_paths_t *out, char *exe_buf,
                            size_t exe_buf_sz);

/* Build the 3.19 NetConstStrings state for (zone_type, mapname) from 3.19 .ff
 * zones. zone_type: "mp", "zm", "coop" or "zarena" (NULL/empty -> "mp").
 * zarena reads common_gametype_zombie_arena plus the map's addon/const/load
 * zones. Returns 1 if at least the base zones loaded, 0 if no 3.19 zones were
 * available. */
int V461_NcsBuild(const v461_ncs_paths_t *paths, const char *zone_type,
                  const char *mapname);

/* Convenience build reading codol_319ZonePath / codol_319MapZonePath /
 * codol_usermapsPath / codol_clientExe. */
int V461_NcsBuildFromCvars(const char *zone_type, const char *mapname);

int V461_NcsIsLoaded(void);
unsigned V461_NcsGeneration(void);
const uint8_t *V461_NcsTypes(void); /* V461_CS_COUNT (12761) bytes */

/* Lookup within a category (returns configstring index - base, or -1 / 0 as
 * appropriate). */
int V461_NcsCategoryCount(unsigned cat);
const char *V461_NcsCategoryString(unsigned cat, unsigned pos,
                                   int *out_cs_index);
int V461_NcsFindInCategory(
    unsigned cat,
    const char *str); /* returns 1-based/0-based slot relative to base, or -1 */

/* Weapon convenience */
int V461_NcsWeaponTop(
    void); /* highest 1-based weapon id (e.g. 1223 on mp_nuked) */
const char *V461_NcsWeaponName(unsigned id);
int V461_NcsWeaponId(const char *name);
uint32_t V461_NcsWeaponChecksum(void);

const v461_ncs_layout_t *V461_NcsLayout(unsigned cat);

#ifdef __cplusplus
}
#endif

#endif /* V461_NCS_H */
