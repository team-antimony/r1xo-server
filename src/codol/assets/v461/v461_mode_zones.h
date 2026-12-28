/* SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef V461_MODE_ZONES_H
#define V461_MODE_ZONES_H

#include <stddef.h>
#include <stdio.h>
#include <string.h>

#define V461_MODE_ZONES_MAX 8
#define V461_MODE_ZONE_NAME_MAX 64

typedef struct {
    const char *mode;
    const char *zone;
    const char *subzone;
    const char *map;
    const char *second_map;
} v461_mode_zones_t;

static inline const v461_mode_zones_t *V461_ModeZones(const char *category)
{
    /* Retail 1649370 sub_49E600 selects the common zones; the shipped
     * room maps and their *_const, *_load and *_addon_* zones are in IIPS. */
    static const v461_mode_zones_t modes[] = {
        {"dmz", "dmz", NULL, "mp_battlecity", "mp_battlecity_mountains"},
        {"td", "td", NULL, "mp_battlecity_mountains_td", NULL},
        {"zhunt", "zombie_hunter", "zhunt_zombie", "mp_deathmarch_chap1", "mp_deathmarch_chap1_b"},
    };
    size_t i;
    for (i = 0; i < sizeof(modes) / sizeof(modes[0]); ++i) {
        if (strcmp(category, modes[i].mode) == 0) {
            return &modes[i];
        }
    }
    return NULL;
}

static inline int V461_ModeAllowsMap(const v461_mode_zones_t *mode,
                                    const char *map)
{
    if (!mode || !map || !map[0])
        return 0;
    if (strcmp(mode->mode, "zhunt") == 0) {
        static const char *const zhunt_maps[] = {
            "mp_deathmarch_chap1",
            "mp_deathmarch_chap1_b",
            "mp_deathmarch_chap1_c",
            "mp_deathmarch_chap1_d",
            "mp_deathmarch_chap3_a",
            "mp_deathmarch_chap3_b",
            "mp_deathmarch_chap4_a",
            "mp_deathmarch_chap4_b",
        };
        size_t i;
        for (i = 0; i < sizeof(zhunt_maps) / sizeof(zhunt_maps[0]); ++i) {
            if (strcmp(map, zhunt_maps[i]) == 0)
                return 1;
        }
        return 0;
    }
    return strcmp(map, mode->map) == 0 ||
           (mode->second_map && strcmp(map, mode->second_map) == 0);
}

static inline size_t V461_ModeZoneNames(const v461_mode_zones_t *mode,
                                      const char *map,
                                      char names[][V461_MODE_ZONE_NAME_MAX])
{
    size_t n = 0;
    const char *subzone;
    if (!V461_ModeAllowsMap(mode, map)) {
        return 0;
    }

    subzone = mode->subzone;
    /* Retail 1649370 sub_484370 (VA 0xdda6b8): mp_deathmarch_chap4_a loads
     * common_gametype_zhunt_humanoid instead of common_gametype_zhunt_zombie. */
    if (strcmp(mode->mode, "zhunt") == 0 && strcmp(map, "mp_deathmarch_chap4_a") == 0)
        subzone = "zhunt_humanoid";

    snprintf(names[n++], V461_MODE_ZONE_NAME_MAX, "common_gametype_%s", mode->zone);
    snprintf(names[n++], V461_MODE_ZONE_NAME_MAX, "localized_common_gametype_%s", mode->zone);
    if (subzone) {
        snprintf(names[n++], V461_MODE_ZONE_NAME_MAX, "common_gametype_%s", subzone);
        snprintf(names[n++], V461_MODE_ZONE_NAME_MAX, "localized_common_gametype_%s", subzone);
    }
    snprintf(names[n++], V461_MODE_ZONE_NAME_MAX, "%s_const", map);
    snprintf(names[n++], V461_MODE_ZONE_NAME_MAX, "%s_load", map);
    snprintf(names[n++], V461_MODE_ZONE_NAME_MAX, "%s", map);
    snprintf(names[n++], V461_MODE_ZONE_NAME_MAX, "%s_addon_%s", mode->mode, map);
    return n;
}

#endif
