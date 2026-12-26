/* CoD Online 3.19.26.22 configstring numbering; see codol_319_csmap.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_csmap.h"
#include "v461_ncs.h"
#include "v461_weapon.h"
#include "v461_attach.h"
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef _WIN32
#include <strings.h>
#define _stricmp strcasecmp
#define _strnicmp strncasecmp
#endif
#ifdef CODOL_SERVER
#include "cvar.h"
#include "qcommon_io.h"
#include "codol_319_pmweapon.h"
#endif

/* 3.19 CL_ConfigstringModified / sub_514880 treat a slot as a net-const when its category is below 23 and not 21
 * (codinfovalue_dvar); 255 = free. */
#ifdef CODOL_SERVER
#include <time.h>
#include <sys/stat.h>

/* bg_weaponDefPath is the engine-style name; codol_319TypesPath stays as a
 * hidden one-release alias. A value set through the old name is migrated once,
 * so an existing server.cfg keeps working. */
struct cvar_s *CODOL_319TypesPathCvar(void)
{
    static struct cvar_s *now, *old;
    if (!now) {
        now = Cvar_FindVar("bg_weaponDefPath");
        old = Cvar_FindVar("codol_319TypesPath");
    }
    if (now && old && old->string[0] && !now->string[0])
        Cvar_SetString(now, old->string);
    return now ? now : old;
}

/* A table file's change check, at most once every 5 s per caller. These lookups run for every weapon of every
 * player on every command; a stat() of the file on each call cost ~1.5 ms a command and held a 20 Hz server at
 * ~8 frames a second with one 3.19 player (live 2026-11-17). */
static int reload_check_due(time_t *last)
{
    time_t now = time(NULL);
    if (*last && now - *last < 5) return 0;
    *last = now;
    return 1;
}
static unsigned char types[CODOL_319_MAX_CONFIGSTRINGS];
static int types_state; /* 0 not tried, 1 loaded, -1 unavailable (tried again after a few seconds: r1-mod writes
                         * the file when a 3.19 client first parses a gamestate, so it can appear mid-run) */
static time_t types_tried;
static time_t types_mtime; /* the loaded file's; r1-mod rewrites it whenever the client builds its tables */
static char types_path[260];
static char mp_types[260];
static int mp_types_saved;
#endif

int CODOL_319ResolveDataFile(const char *dir, const char *filename, char *out, size_t out_sz)
{
    if (!out || !out_sz || !filename || !filename[0]) return 0;
#ifdef CODOL_SERVER
    {
        struct stat st;
        size_t dlen = dir ? strlen(dir) : 0;
        const char *sep = (dlen && dir[dlen - 1] != '\\' && dir[dlen - 1] != '/') ? (strchr(dir, '\\') ? "\\" : "/") : "";
        snprintf(out, out_sz, "%s%s%s", dir ? dir : "", sep, filename);
        if (!stat(out, &st)) return 1;
        if (mp_types[0]) {
            const char *slash = strrchr(mp_types, '\\');
            if (!slash) slash = strrchr(mp_types, '/');
            if (slash) {
                char fb[260];
                snprintf(fb, sizeof(fb), "%.*s%s", (int)(slash - mp_types + 1), mp_types, filename);
                if (!stat(fb, &st)) {
                    snprintf(out, out_sz, "%s", fb);
                    return 1;
                }
            }
        }
    }
#else
    snprintf(out, out_sz, "%s%s", dir ? dir : "", filename);
#endif
    return 0;
}

static int sync_from_v461_ncs(void);

static const unsigned char *load_types(void)
{
#ifdef CODOL_SERVER
    if (sync_from_v461_ncs())
        return V461_NcsTypes();
    const cvar_t *path = CODOL_319TypesPathCvar();
    const char *want = path ? path->string : "";
    if (strcmp(want, types_path)) {
        strncpy(types_path, want, sizeof(types_path) - 1);
        types_path[sizeof(types_path) - 1] = 0;
        types_state = 0;
        /* another file is another zone set (codoMP_319 zm: CODOL_319SelectCategoryTables): start from it alone, so
         * the mp gametype's weapon slots (7119..7183) do not stay "net-const" where zm publishes its own guns */
        types_mtime = 0;
    }
    if (types_state > 0 && time(NULL) - types_tried >= 5) {
        struct stat st;
        types_tried = time(NULL);
        if (!stat(want, &st) && st.st_mtime != types_mtime) types_state = 0;
    }
    if (types_state == 0 || (types_state < 0 && want[0] && time(NULL) - types_tried >= 5)) {
        /* The client builds the table at every join from the net-const assets it has loaded then, and the result
         * moves from join to join (5577..5621 strings and four checksums in four joins on one map, 2026-11-16).
         * A reloaded file is merged into the slots already held: a slot that was a net-const in any build stays
         * one, so a slot is sent only when no build so far has claimed it. */
        static unsigned char fresh[CODOL_319_MAX_CONFIGSTRINGS];
        struct stat st;
        FILE *file = want[0] ? fopen(want, "rb") : NULL;
        size_t n = file ? fread(fresh, 1, sizeof(fresh), file) : 0, k;
        int first = types_state == 0, had = types_mtime != 0;
        if (file) fclose(file);
        types_tried = time(NULL);
        if (n == sizeof(fresh))
            for (k = 0; k < sizeof(types); ++k)
                if (!had || !(types[k] < 23 && types[k] != 21)) types[k] = fresh[k];
        types_state = n == sizeof(types) || had ? 1 : -1;
        if (n == sizeof(fresh)) types_mtime = !stat(want, &st) ? st.st_mtime : 1;
        if (types_state < 0 && first)
            Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 configstrings: no codol_319TypesPath types (%s); every mapped "
                "slot is sent, and a slot 3.19 holds as a net-const ends the client's join\n",
                want[0] ? want : "not set");
        else if (types_state > 0)
            Com_Printf(CON_CHANNEL_SERVER, "3.19 configstrings: net-const types loaded from %s\n", want);
    }
    return types_state > 0 ? types : NULL;
#else
    return NULL;
#endif
}

/* 3.19's menus are net-consts: the client's own list at 4808.. (r1-mod_ncs319.tsv rows "<index>\tmnu\t<name>\t
 * <asset>", e.g. 4808 ac130timer .. 4843 vip_vote_info). Its q/u/v menu commands take n for slot 4808 + n
 * (cgame 'v' sub_610FE0: n <= 63, CL_GetConfigString(4808 + n)), where QA reads its own dynamic slot 4291 + n, so a
 * QA menu number names some other 3.19 menu (it closed sdp_purchase, whose Scaleform movie is not loaded, and the
 * client crashed at 0x6F7E3D). Menus are looked up by name in the file next to codol_319TypesPath. */
#define CODOL_319_MENU_BASE 4808
#define CODOL_319_MENUS 64
/* Weapons likewise: 3.19's weapon n is configstring 5960 + n (cgame sub_612640, sub_59B560; QA 5443 + n), all of
 * them net-consts (5961 defaultweapon_mp .. 7183 on mp_killhouse_sh), so a QA weapon number is some other 3.19
 * weapon: the player was given a smoke-grenade projectile and dropped with "1073 tag_weapon
 * projectile_us_smoke_grenade". Weapons are named both ways by name. */
#define CODOL_319_WEAPON_BASE 5960
#define CODOL_319_WEAPONS 2048
#define CODOL_319_MODEL_BASE 2568
#define CODOL_319_MODELS 1024
/* vehicle definitions: 3.19's definition n is configstring 3592 + n (net-consts 3593 defaultvehicle, cobra_minigun_mp,
 * cobra_mp, disposal_robot_mp, harrier_mp, littlebird_mp, pavelow_mp, rc_car_medium_mp on the mp zones) */
#define CODOL_319_VEHICLE_BASE 3592
#define CODOL_319_VEHICLES 32
/* 3.19 HUD materials: QA 4355 + 517, net-consts 4873..5300 (damage_feedback 5010, the _headshot markers beside it) */
#define CODOL_319_MATERIAL_BASE 4872
#define CODOL_319_MATERIALS 1024
/* effects: 3.19's effect n is configstring 4136 + n (QA 3619 + n); net-consts 4137 .. 4362 on mp_killhouse_sh */
#define CODOL_319_EFFECT_BASE 4136
#define CODOL_319_EFFECTS 512
#ifdef CODOL_SERVER
static char effect_names[CODOL_319_EFFECTS][64];
static char menu_names[CODOL_319_MENUS][64];
static char weapon_names[CODOL_319_WEAPONS][48];
static int weapon_top;   /* the highest net-const weapon number in the loaded table (1223 with mp zones) */
static char model_names[CODOL_319_MODELS][64];
static char vehicle_names[CODOL_319_VEHICLES][40];
static char material_names[CODOL_319_MATERIALS][64];
/* tags: 3.19's tag n is configstring 5896 + n (net-consts j_head 5901, tag_origin 5916 ...), 6 bits in an actor record */
#define CODOL_319_TAG_BASE 5896
#define CODOL_319_TAGS 64
static char tag_names[CODOL_319_TAGS][40];
/* animations: the client's animation net-consts, listed from 7670 ("void" is 0), the 12-bit id of an animation command (0..4094) */
#define CODOL_319_ANIM_BASE 7670
#define CODOL_319_ANIMS 4096
static char anim_names[CODOL_319_ANIMS][64];
/* hintstrings: 3.19's hintstring n is configstring 856 + n (0-based; 856 = SCRIPT_PLATFORM_BREACH_ACTIVATE, 858 = PLATFORM_HOLD_TO_USE) */
#define CODOL_319_HNT_BASE 856
#define CODOL_319_HNTS 96
static char hint_names[CODOL_319_HNTS][64];
static int sync_from_v461_ncs(void)
{
    static unsigned synced_gen;
    unsigned gen;
    int i, n;
    if (!V461_NcsIsLoaded()) {
        const cvar_t *map = Cvar_FindVar("mapname");
        V461_NcsBuildFromCvars("mp", map ? map->string : "");
    }
    if (!V461_NcsIsLoaded())
        return 0;
    gen = V461_NcsGeneration();
    if (gen == synced_gen && gen != 0)
        return 1;
    memset(menu_names, 0, sizeof(menu_names));
    memset(weapon_names, 0, sizeof(weapon_names));
    weapon_top = 0;
    memset(model_names, 0, sizeof(model_names));
    memset(vehicle_names, 0, sizeof(vehicle_names));
    memset(material_names, 0, sizeof(material_names));
    memset(effect_names, 0, sizeof(effect_names));
    memset(tag_names, 0, sizeof(tag_names));
    memset(anim_names, 0, sizeof(anim_names));
    memset(hint_names, 0, sizeof(hint_names));

    n = V461_NcsCategoryCount(V461_CAT_MNU);
    if (n > CODOL_319_MENUS)
        Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 native NCS: %d menus exceed table cap %d (truncating)\n", n, CODOL_319_MENUS);
    for (i = 0; i < n && i < CODOL_319_MENUS; ++i)
        snprintf(menu_names[i], sizeof(menu_names[0]), "%s", V461_NcsCategoryString(V461_CAT_MNU, (unsigned)i, NULL));

    n = V461_NcsCategoryCount(V461_CAT_WEP);
    if (n >= CODOL_319_WEAPONS)
        Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 native NCS: %d weapons exceed table cap %d (truncating)\n", n, CODOL_319_WEAPONS - 1);
    for (i = 0; i < n && i + 1 < CODOL_319_WEAPONS; ++i) {
        snprintf(weapon_names[i + 1], sizeof(weapon_names[0]), "%s", V461_NcsCategoryString(V461_CAT_WEP, (unsigned)i, NULL));
        weapon_top = i + 1;
    }

    n = V461_NcsCategoryCount(V461_CAT_VEH);
    if (n >= CODOL_319_VEHICLES)
        Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 native NCS: %d vehicles exceed table cap %d (truncating)\n", n, CODOL_319_VEHICLES - 1);
    for (i = 0; i < n && i + 1 < CODOL_319_VEHICLES; ++i)
        snprintf(vehicle_names[i + 1], sizeof(vehicle_names[0]), "%s", V461_NcsCategoryString(V461_CAT_VEH, (unsigned)i, NULL));

    n = V461_NcsCategoryCount(V461_CAT_MDL);
    if (n >= CODOL_319_MODELS)
        Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 native NCS: %d models exceed table cap %d (truncating)\n", n, CODOL_319_MODELS - 1);
    for (i = 0; i < n && i + 1 < CODOL_319_MODELS; ++i)
        snprintf(model_names[i + 1], sizeof(model_names[0]), "%s", V461_NcsCategoryString(V461_CAT_MDL, (unsigned)i, NULL));

    n = V461_NcsCategoryCount(V461_CAT_MAT);
    if (n >= CODOL_319_MATERIALS)
        Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 native NCS: %d materials exceed table cap %d (truncating)\n", n, CODOL_319_MATERIALS - 1);
    for (i = 0; i < n && i + 1 < CODOL_319_MATERIALS; ++i)
        snprintf(material_names[i + 1], sizeof(material_names[0]), "%s", V461_NcsCategoryString(V461_CAT_MAT, (unsigned)i, NULL));

    n = V461_NcsCategoryCount(V461_CAT_TAG);
    if (n >= CODOL_319_TAGS)
        Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 native NCS: %d tags exceed table cap %d (truncating)\n", n, CODOL_319_TAGS - 1);
    for (i = 0; i < n && i + 1 < CODOL_319_TAGS; ++i)
        snprintf(tag_names[i + 1], sizeof(tag_names[0]), "%s", V461_NcsCategoryString(V461_CAT_TAG, (unsigned)i, NULL));

    n = V461_NcsCategoryCount(V461_CAT_ANI);
    if (n > CODOL_319_ANIMS)
        Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 native NCS: %d anims exceed table cap %d (truncating)\n", n, CODOL_319_ANIMS);
    for (i = 0; i < n && i < CODOL_319_ANIMS; ++i)
        snprintf(anim_names[i], sizeof(anim_names[0]), "%s", V461_NcsCategoryString(V461_CAT_ANI, (unsigned)i, NULL));

    n = V461_NcsCategoryCount(V461_CAT_VFX);
    if (n >= CODOL_319_EFFECTS)
        Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 native NCS: %d effects exceed table cap %d (truncating)\n", n, CODOL_319_EFFECTS - 1);
    for (i = 0; i < n && i + 1 < CODOL_319_EFFECTS; ++i)
        snprintf(effect_names[i + 1], sizeof(effect_names[0]), "%s", V461_NcsCategoryString(V461_CAT_VFX, (unsigned)i, NULL));

    n = V461_NcsCategoryCount(V461_CAT_HNT);
    if (n > CODOL_319_HNTS)
        Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 native NCS: %d hintstrings exceed table cap %d (truncating)\n", n, CODOL_319_HNTS);
    for (i = 0; i < n && i < CODOL_319_HNTS; ++i)
        snprintf(hint_names[i], sizeof(hint_names[0]), "%s", V461_NcsCategoryString(V461_CAT_HNT, (unsigned)i, NULL));

    synced_gen = gen;
    Com_Printf(CON_CHANNEL_SERVER, "3.19 native NCS: %d weapons (first composed %d), %d models, %d anims\n",
               weapon_top, weapon_top + 1, V461_NcsCategoryCount(V461_CAT_MDL), V461_NcsCategoryCount(V461_CAT_ANI));
    return 1;
}

static void ncs_load(void)
{
    static time_t loaded_mtime;
    static char loaded_path[260];
    if (sync_from_v461_ncs())
        return;
    const cvar_t *path = CODOL_319TypesPathCvar();
    char tsv[260], line[512];
    const char *slash;
    struct stat st;
    if (!path || !path->string[0]) return;
    slash = strrchr(path->string, '\\');
    if (!slash) slash = strrchr(path->string, '/');
    static time_t checked_ncs;
    if (!reload_check_due(&checked_ncs)) return;
    snprintf(tsv, sizeof(tsv), "%.*sr1-mod_ncs319.tsv", slash ? (int)(slash - path->string + 1) : 0, path->string);
    {
        /* The client's table is the last map it joined, and where composed guns start depends on the map (a level
         * weapon such as mp_mogadishu_sh's turret_minigun_mp moves it): r1-mod keeps r1-mod_ncs319_<map>.tsv per map,
         * and this match's own wins over the shared one (live 2026-11-21: "181 *a ... 1233 1234"). */
        const cvar_t *map = Cvar_FindVar("mapname");
        char per_map[260];
        if (map && map->string[0] && strlen(map->string) < 64 && !strpbrk(map->string, "\\/.:")) {
            snprintf(per_map, sizeof(per_map), "%.*sr1-mod_ncs319_%s.tsv",
                     slash ? (int)(slash - path->string + 1) : 0, path->string, map->string);
            if (!stat(per_map, &st)) snprintf(tsv, sizeof(tsv), "%s", per_map);
        }
    }
    if (!stat(tsv, &st) && (st.st_mtime != loaded_mtime || strcmp(tsv, loaded_path))) {
        FILE *file = fopen(tsv, "rb");
        if (file) {
            memset(menu_names, 0, sizeof(menu_names));
            memset(weapon_names, 0, sizeof(weapon_names));
            weapon_top = 0;
            memset(model_names, 0, sizeof(model_names));
            memset(vehicle_names, 0, sizeof(vehicle_names));
            memset(material_names, 0, sizeof(material_names));
            memset(effect_names, 0, sizeof(effect_names));
            memset(tag_names, 0, sizeof(tag_names));
            memset(anim_names, 0, sizeof(anim_names));
            while (fgets(line, sizeof(line), file)) {
                char *cat, *str, *end;
                long index = strtol(line, &cat, 10);
                int menu, weapon, model, effect, material, tag, anim, vehicle;
                if (*cat != '\t') continue;
                menu = !strncmp(cat + 1, "mnu\t", 4);
                weapon = !strncmp(cat + 1, "wep\t", 4);
                model = !strncmp(cat + 1, "mdl\t", 4);
                effect = !strncmp(cat + 1, "vfx\t", 4);
                material = !strncmp(cat + 1, "mat\t", 4);
                tag = !strncmp(cat + 1, "tag\t", 4);
                anim = !strncmp(cat + 1, "ani\t", 4);
                vehicle = !strncmp(cat + 1, "veh\t", 4);
                if (!menu && !weapon && !model && !effect && !material && !tag && !anim && !vehicle) continue;
                str = cat + 5;
                end = strchr(str, '\t');
                if (end) *end = 0;
                end = strpbrk(str, "\r\n");
                if (end) *end = 0;
                if (menu && index >= CODOL_319_MENU_BASE && index < CODOL_319_MENU_BASE + CODOL_319_MENUS)
                    snprintf(menu_names[index - CODOL_319_MENU_BASE], sizeof(menu_names[0]), "%s", str);
                if (weapon && index > CODOL_319_WEAPON_BASE && index < CODOL_319_WEAPON_BASE + CODOL_319_WEAPONS) {
                    snprintf(weapon_names[index - CODOL_319_WEAPON_BASE], sizeof(weapon_names[0]), "%s", str);
                    if ((int)(index - CODOL_319_WEAPON_BASE) > weapon_top) weapon_top = (int)(index - CODOL_319_WEAPON_BASE);
                }
                if (vehicle && index > CODOL_319_VEHICLE_BASE && index < CODOL_319_VEHICLE_BASE + CODOL_319_VEHICLES)
                    snprintf(vehicle_names[index - CODOL_319_VEHICLE_BASE], sizeof(vehicle_names[0]), "%s", str);
                if (model && index > CODOL_319_MODEL_BASE && index < CODOL_319_MODEL_BASE + CODOL_319_MODELS)
                    snprintf(model_names[index - CODOL_319_MODEL_BASE], sizeof(model_names[0]), "%s", str);
                if (material && index > CODOL_319_MATERIAL_BASE && index < CODOL_319_MATERIAL_BASE + CODOL_319_MATERIALS)
                    snprintf(material_names[index - CODOL_319_MATERIAL_BASE], sizeof(material_names[0]), "%s", str);
                if (tag && index > CODOL_319_TAG_BASE && index < CODOL_319_TAG_BASE + CODOL_319_TAGS)
                    snprintf(tag_names[index - CODOL_319_TAG_BASE], sizeof(tag_names[0]), "%s", str);
                if (anim && index >= CODOL_319_ANIM_BASE && index < CODOL_319_ANIM_BASE + CODOL_319_ANIMS)
                    snprintf(anim_names[index - CODOL_319_ANIM_BASE], sizeof(anim_names[0]), "%s", str);
                if (effect && index > CODOL_319_EFFECT_BASE && index < CODOL_319_EFFECT_BASE + CODOL_319_EFFECTS)
                    snprintf(effect_names[index - CODOL_319_EFFECT_BASE], sizeof(effect_names[0]), "%s", str);
            }
            fclose(file);
            loaded_mtime = st.st_mtime;
            snprintf(loaded_path, sizeof(loaded_path), "%s", tsv);
        }
    }
}
#endif

int CODOL_319MenuSlot(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return -1;
    ncs_load();
    for (i = 0; i < CODOL_319_MENUS; ++i)
        if (menu_names[i][0] && !strcmp(menu_names[i], name)) return i;
#else
    (void)name;
#endif
    return -1;
}

const char *CODOL_319MenuName(unsigned slot)
{
#ifdef CODOL_SERVER
    ncs_load();
    if (slot < CODOL_319_MENUS && menu_names[slot][0])
        return menu_names[slot];
#else
    (void)slot;
#endif
    return NULL;
}

/* codol_319CategoryTables <dir>: a non-mp match on map M uses <dir>\M\r1-mod_cstypes319.bin (and the r1-mod_*319
 * files beside it, made by tools/r319/gen_ncs319_category.py from that map's and its gametype zone's
 * netconststrings) in place of the client-dumped mp set; an mp match, or a map without its own set, goes back to the
 * codol_319TypesPath it started with. Called at every map mount. */
void CODOL_319SelectCategoryTables(const char *zone_type, const char *map)
{
#ifdef CODOL_SERVER
    if (V461_NcsBuildFromCvars(zone_type, map)) {
        sync_from_v461_ncs();
        return;
    }
    cvar_t *types = CODOL_319TypesPathCvar();
    const cvar_t *dir = Cvar_FindVar("codol_319CategoryTables");
    char want[260];
    struct stat st;
    if (!types) return;
    if (!mp_types_saved) { snprintf(mp_types, sizeof(mp_types), "%s", types->string); mp_types_saved = 1; }
    snprintf(want, sizeof(want), "%s", mp_types);
    if (dir && dir->string[0] && zone_type && strcmp(zone_type, "mp") && map && map[0]) {
        char candidate[260];
        /* one separator kind: the readers take the files beside it from the LAST '\\' when there is one */
        const char sep = strchr(dir->string, '\\') ? '\\' : '/';
        int n = snprintf(candidate, sizeof(candidate), "%s%c%s%cr1-mod_cstypes319.bin", dir->string, sep, map, sep);
        if (n > 0 && (size_t)n < sizeof(candidate) && !stat(candidate, &st)) snprintf(want, sizeof(want), "%s", candidate);
        else Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 tables: no %s set for %s (%s); keeping the mp numbering, "
                              "which 3.19 clients will not match\n", zone_type, map, candidate);
    }
    if (strcmp(types->string, want)) {
        Cvar_SetString(types, want);
        Com_Printf(CON_CHANNEL_SERVER, "3.19 tables for %s %s: %s\n", zone_type ? zone_type : "?", map ? map : "?", want);
    }
#else
    (void)zone_type; (void)map;
#endif
}

/* The first weapon number the client leaves to the server (composed / non-net-const guns): one past the last
 * net-const weapon of the zones it loaded. 1224 with the mp zones (code_post_gfx 1 + common_mp 1134 +
 * common_gametype_mp 88); 1159 on zm_prototype_sh (common_gametype_zm 19 + the map's 4). 1224 when no table. */
static void composed319_reset(void);
int CODOL_319ComposedFirst(void)
{
    int first = 1224;
#ifdef CODOL_SERVER
    static int seen_first;
    ncs_load();
    if (weapon_top > 0 && weapon_top + 1 < CODOL_319_WEAPONS) first = weapon_top + 1;
    /* A slot number is FIRST + the entry's index, so a table kept across a change of FIRST (the next map's level
     * weapons move it: live 2026-11-21, Mogadishu -> Skidrow in one server process) names every held gun by the
     * wrong entry: the player's CheyTac slot then carried the UMP45's text, and 3.19's own weapon code fired it as
     * a full-auto UMP45. Start the table over; guns are composed again on demand under the new numbering. */
    if (seen_first && seen_first != first) {
        Com_Printf(CON_CHANNEL_SERVER, "3.19 composed weapons: first slot %d -> %d, table cleared\n", seen_first, first);
        composed319_reset();
    }
    seen_first = first;
#endif
    return first;
}

unsigned CODOL_319NcsWeaponChecksum(void)
{
#ifdef CODOL_SERVER
    unsigned h = 2166136261u;
    int i;
    const char *c;
    ncs_load();
    if (weapon_top <= 0) return 0;
    for (i = 1; i <= weapon_top; ++i) {
        for (c = weapon_names[i]; *c; ++c) { h ^= (unsigned char)*c; h *= 16777619u; }
        h ^= 10u; h *= 16777619u; /* name separator */
    }
    return h;
#else
    return 0;
#endif
}

int CODOL_319WeaponId(const char *name)
{
#ifdef CODOL_SERVER
    static char last_name[48];
    static int last_id;
    int i;
    if (!name || !name[0]) return 0;
    ncs_load();
    if (last_id && !strcmp(last_name, name) && !strcmp(weapon_names[last_id], name)) return last_id;
    for (i = 1; i < CODOL_319_WEAPONS; ++i)
        if (weapon_names[i][0] && !strcmp(weapon_names[i], name)) {
            snprintf(last_name, sizeof(last_name), "%s", name);
            return last_id = i;
        }
#else
    (void)name;
#endif
    return 0;
}

/* 3.19's model n is configstring 2568 + n (QA 2051 + n); its net-const models are 2569 .. 2970 on mp_killhouse_sh,
 * 2971 .. 3592 are free. QA's dynamic model slots land on 3.19 constants (QA model 96, the server's arms
 * fja_redsnake_ss_f_vmchar, is 3.19's projectile_us_smoke_grenade: "1073 tag_weapon projectile_us_smoke_grenade").
 * Until models are renumbered by name, the first-person arms are a 3.19 net-const model: codol_319Arms. */
/* 3.19's vehicle definition number of a definition name (cobra_mp, pavelow_mp, rc_car_medium_mp ...), 0 when it has none */
int CODOL_319VehicleId(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return 0;
    ncs_load();
    for (i = 1; i < CODOL_319_VEHICLES; ++i)
        if (vehicle_names[i][0] && !strcmp(vehicle_names[i], name)) return i;
#else
    (void)name;
#endif
    return 0;
}

int CODOL_319ModelId(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return 0;
    ncs_load();
    for (i = 1; i < CODOL_319_MODELS; ++i)
        if (model_names[i][0] && !_stricmp(model_names[i], name)) return i;
#else
    (void)name;
#endif
    return 0;
}

/* 3.19's animation number (the 12-bit id an actor animation command carries) of an animation name, 0 when the client
 * holds none. Script names and the net-const list differ by a leading '%' on the knob nodes, and 3.19's NCS list
 * lowercases several clips that C1/dog.atr spell with uppercase suffixes (e.g. german_shepherd_run_start_L -> _l). */
int CODOL_319AnimId(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return 0;
    if (name[0] == '%') ++name;
    ncs_load();
    for (i = 1; i < CODOL_319_ANIMS; ++i) {
        const char *have = anim_names[i];
        if (have[0] == '%') ++have;
        if (have[0] && !_stricmp(have, name)) return i;
    }
#else
    (void)name;
#endif
    return 0;
}

/* 3.19's tag number (configstring 5896 + n) of a bone / tag name, 0 when the client holds no such net-const */
int CODOL_319TagId(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return 0;
    ncs_load();
    for (i = 1; i < CODOL_319_TAGS; ++i)
        if (tag_names[i][0] && !_stricmp(tag_names[i], name)) return i;
#else
    (void)name;
#endif
    return 0;
}

/* 3.19's HUD material number of a material name (hudelem materialIndex), 0 when 3.19 holds no such net-const */
int CODOL_319MaterialId(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return 0;
    ncs_load();
    for (i = 1; i < CODOL_319_MATERIALS; ++i)
        if (material_names[i][0] && !_stricmp(material_names[i], name)) return i;
#else
    (void)name;
#endif
    return 0;
}

int CODOL_319EffectId(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return 0;
    ncs_load();
    for (i = 1; i < CODOL_319_EFFECTS; ++i)
        if (effect_names[i][0] && !_stricmp(effect_names[i], name)) return i;
#else
    (void)name;
#endif
    return 0;
}

int CODOL_319HintStringId(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return -1;
    ncs_load();
    for (i = 0; i < CODOL_319_HNTS; ++i)
        if (hint_names[i][0] && !strcmp(hint_names[i], name)) return i;
#else
    (void)name;
#endif
    return -1;
}

/* The first-person arms: CoDOL guns are animated on the character arms rig (a jacket "fja_*_vmchar" carries
 * tag_weapon; hands alone drop the client with 1073, MW2's viewhands_player_tf141 twisted the gun and the camera,
 * 2026-11-16). 3.19 holds no jacket as a net-const, so a name 3.19 does not hold goes into its last free model slot,
 * model 1023 = configstring 3591 (the field is 10 bits; 2971 .. 3592 are free on mp_killhouse_sh). */
#define CODOL_319_ARMS_DYNAMIC 1023
const char *CODOL_319ArmsName(void)
{
#ifdef CODOL_SERVER
    const cvar_t *arms = Cvar_FindVar("codol_319Arms");
    return arms && arms->string[0] ? arms->string : "fja_redsnake_ss_f_vmchar";
#else
    return "";
#endif
}

int CODOL_319ArmsModel(void)
{
    int id = CODOL_319ModelId(CODOL_319ArmsName());
    return id > 0 ? id : CODOL_319_ARMS_DYNAMIC;
}

/* The 3.19 configstring the gamestate must name for the arms, or -1 when the arms are a 3.19 net-const. */
int CODOL_319ArmsConfigstring(void)
{
    if (!_stricmp(CODOL_319ArmsName(), "none")) return -1;   /* viewmodelIndex 0: nothing to register */
    return CODOL_319ModelId(CODOL_319ArmsName()) > 0 ? -1 : CODOL_319_MODEL_BASE + CODOL_319_ARMS_DYNAMIC;
}

const char *CODOL_319WeaponName(unsigned id)
{
#ifdef CODOL_SERVER
    if (!id || id >= CODOL_319_WEAPONS) return NULL;
    ncs_load();
    return weapon_names[id][0] ? weapon_names[id] : NULL;
#else
    (void)id;
    return NULL;
#endif
}

/* codol_319WeaponAnims (default 1): 0 leaves the weapon timing/animation fields out of 3.19 player states */
int CODOL_319SendWeaponAnims(void)
{
#ifdef CODOL_SERVER
    const cvar_t *anims = Cvar_FindVar("codol_319WeaponAnims");
    return !anims || anims->integer != 0;
#else
    return 1;
#endif
}

/* codol_319TraceAnims 1: log the weapon animation slots sent to 3.19 clients (codol_qa_playerstate.c) */
int CODOL_319TraceWeaponAnims(void)
{
#ifdef CODOL_SERVER
    const cvar_t *trace = Cvar_FindVar("codol_319TraceAnims");
    return trace && trace->integer;
#else
    return 0;
#endif
}

void CODOL_319Trace(const char *format, ...)
{
#ifdef CODOL_SERVER
    char text[512];
    va_list args;
    va_start(args, format);
    vsnprintf(text, sizeof(text), format, args);
    va_end(args);
    Com_Printf(CON_CHANNEL_SERVER, "%s", text);
#else
    (void)format;
#endif
}

/* 3.19's animation slot of a clip in a weapon's first animation table (r1-mod cx_weaptimes319 writes
 * r1-mod_weapon_anims319.tsv next to codol_319TypesPath: "weapon<TAB>slot<TAB>clip"); the lowest slot naming the
 * clip; -1 when unknown. */
#define ANIM_HASH 65536
#ifdef CODOL_SERVER
static struct { unsigned hash; short slot; char key[80]; } *anim_table;
static unsigned anim_key_hash(const char *weapon, const char *clip)
{
    unsigned h = 2166136261u;
    for (; *weapon; ++weapon) h = (h ^ (unsigned char)*weapon) * 16777619u;
    h = (h ^ '\t') * 16777619u;
    for (; *clip; ++clip) h = (h ^ (unsigned char)*clip) * 16777619u;
    return h ? h : 1u;
}
#endif

int CODOL_319AnimSlot(const char *weapon, const char *clip)
{
#ifdef CODOL_SERVER
    if (sync_from_v461_ncs() && V461_WeaponBuild())
        return V461_WeaponAnimSlot(weapon, clip);
    static time_t loaded_mtime;
    static int tried;
    const cvar_t *path = CODOL_319TypesPathCvar();
    char file[260], line[512], key[80];
    const char *slash;
    struct stat st;
    unsigned h, k;
    if (!weapon || !clip || !weapon[0] || !clip[0] || !path || !path->string[0]) return -1;
    slash = strrchr(path->string, '\\');
    if (!slash) slash = strrchr(path->string, '/');
    {
        char dirbuf[260];
        snprintf(dirbuf, sizeof(dirbuf), "%.*s", slash ? (int)(slash - path->string + 1) : 0, path->string);
        CODOL_319ResolveDataFile(dirbuf, "r1-mod_weapon_anims319.tsv", file, sizeof(file));
    }
    static time_t checked_0;
    if (reload_check_due(&checked_0) && !stat(file, &st) && st.st_mtime != loaded_mtime) {
        FILE *f = fopen(file, "rb");
        if (f) {
            unsigned rows = 0;
            if (!anim_table) anim_table = calloc(ANIM_HASH, sizeof(*anim_table));
            else memset(anim_table, 0, ANIM_HASH * sizeof(*anim_table));
            while (anim_table && fgets(line, sizeof(line), f)) {
                char *w = line, *sl, *c, *e;
                long slot;
                sl = strchr(w, '\t'); if (!sl) continue; *sl++ = 0;
                slot = strtol(sl, &c, 10); if (*c != '\t') continue; ++c;
                e = strpbrk(c, "\r\n"); if (e) *e = 0;
                snprintf(key, sizeof(key), "%s\t%s", w, c);
                h = anim_key_hash(w, c);
                for (k = 0; k < 64; ++k) {
                    unsigned i = (h + k) & (ANIM_HASH - 1);
                    if (!anim_table[i].hash) {
                        anim_table[i].hash = h; anim_table[i].slot = (short)slot;
                        snprintf(anim_table[i].key, sizeof(anim_table[i].key), "%s", key);
                        ++rows; break;
                    }
                    if (anim_table[i].hash == h && !strcmp(anim_table[i].key, key)) break;   /* lowest slot wins */
                }
            }
            fclose(f);
            loaded_mtime = st.st_mtime;
            Com_Printf(CON_CHANNEL_SERVER, "3.19 weapon animations: %u clip slot(s) from %s\n", rows, file);
        }
    } else if (!tried && stat(file, &st)) {
        tried = 1;
        Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 weapon animations: %s missing (run cx_weaptimes319 in the client)\n", file);
    }
    if (!anim_table) return -1;
    snprintf(key, sizeof(key), "%s\t%s", weapon, clip);
    h = anim_key_hash(weapon, clip);
    for (k = 0; k < 64; ++k) {
        unsigned i = (h + k) & (ANIM_HASH - 1);
        if (!anim_table[i].hash) return -1;
        if (anim_table[i].hash == h && !strcmp(anim_table[i].key, key)) return anim_table[i].slot;
    }
#else
    (void)weapon; (void)clip;
#endif
    return -1;
}

/* The 3.19 weapon definitions in QA's 3,624-byte layout (r1-mod cx_weapdefs319: r1-mod_weapdefs319.bin next to
 * codol_319TypesPath, "R1WD" u32 count, then a 64-byte name and 3,624 bytes each); NULL when absent. Loaded once
 * and again when the file changes. */
#define WEAPDEF_RECORD 3624
#ifdef CODOL_SERVER
static unsigned char *weapdef_data;
static unsigned weapdef_count;
#endif
const unsigned char *CODOL_319WeaponRecord(const char *name)
{
#ifdef CODOL_SERVER
    if (sync_from_v461_ncs() && V461_WeaponBuild()) {
        const uint8_t *qa = V461_WeaponQaProjection(name);
        if (qa) return qa;
    }
    static time_t loaded_mtime;
    const cvar_t *path = CODOL_319TypesPathCvar();
    char file[260];
    const char *slash;
    struct stat st;
    unsigned i;
    if (!name || !name[0] || !path || !path->string[0]) return NULL;
    slash = strrchr(path->string, '\\');
    if (!slash) slash = strrchr(path->string, '/');
    {
        char dirbuf[260];
        snprintf(dirbuf, sizeof(dirbuf), "%.*s", slash ? (int)(slash - path->string + 1) : 0, path->string);
        CODOL_319ResolveDataFile(dirbuf, "r1-mod_weapdefs319.bin", file, sizeof(file));
    }
    static time_t checked_1;
    if (reload_check_due(&checked_1) && !stat(file, &st) && st.st_mtime != loaded_mtime) {
        FILE *f = fopen(file, "rb");
        if (f) {
            char magic[4]; unsigned count = 0;
            if (fread(magic, 1, 4, f) == 4 && !memcmp(magic, "R1WD", 4) && fread(&count, 4, 1, f) == 1 &&
                count && count < 8192) {
                unsigned char *data = malloc((size_t)count * (64 + WEAPDEF_RECORD));
                if (data && fread(data, 64 + WEAPDEF_RECORD, count, f) == count) {
                    free(weapdef_data); weapdef_data = data; weapdef_count = count;
                    Com_Printf(CON_CHANNEL_SERVER, "3.19 weapon definitions: %u from %s\n", count, file);
                } else free(data);
            }
            fclose(f);
            loaded_mtime = st.st_mtime;
        }
    }
    for (i = 0; weapdef_data && i < weapdef_count; ++i) {
        const unsigned char *rec = weapdef_data + (size_t)i * (64 + WEAPDEF_RECORD);
        if (!strncmp((const char *)rec, name, 63)) return rec + 64;
    }
#else
    (void)name;
#endif
    return NULL;
}

/* A 3.19 weapon's ammo and clip pool keys (r1-mod cx_weapdefs319 writes r1-mod_weapon_keys319.tsv next to
 * codol_319TypesPath: "id name ammoKey clipKey ..."); 0 when unknown (the caller then uses the weapon's own id). */
int CODOL_319WeaponKeys(unsigned id, int *ammo_key, int *clip_key)
{
#ifdef CODOL_SERVER
    if (sync_from_v461_ncs() && V461_WeaponBuild())
        return V461_WeaponKeys(id, ammo_key, clip_key);
    static short ammo[2048], clipk[2048];
    static time_t loaded_mtime;
    const cvar_t *path = CODOL_319TypesPathCvar();
    char file[260], line[256];
    const char *slash;
    struct stat st;
    if (!path || !path->string[0] || id >= 2048) return 0;
    slash = strrchr(path->string, 92);
    if (!slash) slash = strrchr(path->string, '/');
    snprintf(file, sizeof(file), "%.*sr1-mod_weapon_keys319.tsv", slash ? (int)(slash - path->string + 1) : 0,
             path->string);
    static time_t checked_2;
    if (reload_check_due(&checked_2) && !stat(file, &st) && st.st_mtime != loaded_mtime) {
        FILE *f = fopen(file, "rb");
        if (f) {
            memset(ammo, 0, sizeof(ammo)); memset(clipk, 0, sizeof(clipk));
            while (fgets(line, sizeof(line), f)) {
                char *p = line, *q;
                long i = strtol(p, &q, 10), a, c;
                if (q == p || *q != 9 || i <= 0 || i >= 2048) continue;
                q = strchr(q + 1, 9); if (!q) continue;
                a = strtol(q + 1, &q, 10); if (*q != 9) continue;
                c = strtol(q + 1, &q, 10);
                ammo[i] = (short)a; clipk[i] = (short)c;
            }
            fclose(f);
            loaded_mtime = st.st_mtime;
            Com_Printf(CON_CHANNEL_SERVER, "3.19 weapon keys: loaded from %s\n", file);
        }
    }
    if (!ammo[id] && !clipk[id]) return 0;
    if (ammo_key) *ammo_key = ammo[id];
    if (clip_key) *clip_key = clipk[id];
    return 1;
#else
    (void)id; (void)ammo_key; (void)clip_key;
    return 0;
#endif
}

/* 3.19 weapon part numbers by name (r1-mod cx_parts319: r1-mod_parts319.tsv next to codol_319TypesPath) */
int CODOL_319PartIndex(const char *name)
{
#ifdef CODOL_SERVER
    if (V461_AttachIsLoaded() || V461_AttachBuild())
        return V461_AttachPartIndex(name);
#endif
    /* 3.19 keeps part names in a 16,381-slot hash table (dword_1978640, sub_42F4C0): slot = h % 0x3FFD with
     * h = c ^ 16777619 * h over the name's bytes (0 -> 1), probing forward on a collision. */
    uint32_t h = 0;
    const unsigned char *c;
    if (!name || !name[0]) return 0;
    for (c = (const unsigned char *)name; *c; ++c) h = (uint32_t)*c ^ (16777619u * h);
    h %= 0x3FFDu;
    return h ? (int)h : 1;
}

/* Composed 3.19 weapons published by the server: weapon slot 5960 + id with ids from 1224 (3.19's net-const
 * weapons end at 7183 = id 1223 on mp_killhouse_sh; 7184..7660 are free). */
#define COMPOSED319_FIRST ((unsigned)CODOL_319ComposedFirst())   /* 1224 mp; per match from the loaded table */
#define COMPOSED319_MAX 400
static char composed319[COMPOSED319_MAX][160];
static unsigned composed319_count;
static unsigned composed319_generation;
static void composed319_reset(void)
{
    memset(composed319, 0, sizeof(composed319));
    composed319_count = 0;
    ++composed319_generation;
}
/* Bumped each time the table is cleared: caches of composed slot numbers compare it and drop themselves. */
unsigned CODOL_319ComposedGeneration(void) { return composed319_generation; }
const char *CODOL_319ComposedAltName(const char *text)
{
#ifdef CODOL_SERVER
    char tag[16];
    unsigned base = 0, field = 0;
    const char *c;
    if (!text || !text[0]) return NULL;
    if (sscanf(text, "%15s %u", tag, &base) != 2 || base == 0u) return NULL;
    if (!(V461_AttachIsLoaded() || V461_AttachBuild())) return NULL;
    c = text;
    while (*c) {
        while (*c == ' ') ++c;
        if (!*c) break;
        if (field >= 4u) {
            unsigned pslot = (unsigned)strtoul(c, NULL, 10);
            if (pslot > 0u) {
                const char *alt = V461_AttachSlotAltWeaponName(base, pslot);
                if (alt && alt[0]) return alt;
            }
        }
        while (*c && *c != ' ') ++c;
        ++field;
    }
#else
    (void)text;
#endif
    return NULL;
}

int CODOL_319ComposedSlot(const char *text, int *created)
{
    unsigned i;
    int has_alt = 0;
    if (created) *created = 0;
    if (!text || !text[0]) return 0;
    for (i = 0; i < composed319_count; ++i)
        if (!strcmp(composed319[i], text)) return (int)(COMPOSED319_FIRST + i);
    {
        /* The client registers a composed gun's alternate fire itself, right after the gun (sub_42F1E0 ->
         * sub_42EF60 -> sub_431490 composes it from the gun's assembly whenever WeaponDef+0xE84 szAltWeaponName
         * is non-empty), taking the next weapon index. The server leaves that slot unnamed so its numbering stays
         * the client's: without it the next weapon announced landed one index early and the client stopped with
         * "181 <name> <its index> <ours>" (live 2026-11-17).
         * Reserve the slot for built-in alt-fire (including non-"altfire<gun>" names like ak47ssaltfire_mp /
         * an94ssaltfire_mp / cheytacseekerzcaltfire_mp via DEF319_OFF_ALT_WEAPON_INDEX +3720) and underbarrel
         * attachments (sho_ / gre_ setting +3716). */
        unsigned base = 0;
        char tag[16], alt[96];
        const char *gun;
        if (sscanf(text, "%15s %u", tag, &base) == 2 && (gun = CODOL_319WeaponName(base)) != NULL && gun[0]) {
#ifdef CODOL_SERVER
            {
                const unsigned char *bdef;
                BG_WeaponDefEnsureLoaded();
                bdef = BG_WeaponDef((int)base);
                if (bdef) {
                    int32_t inv = 0, alt_idx = 0;
                    memcpy(&inv, bdef + 1428, 4);
                    memcpy(&alt_idx, bdef + 3720, 4);
                    if (inv != 3 && alt_idx > 0 && alt_idx != (int32_t)base)
                        has_alt = 1;
                }
            }
#endif
            if (!has_alt) {
                snprintf(alt, sizeof(alt), "altfire%s", gun);
                if (CODOL_319WeaponId(alt) > 0) has_alt = 1;
            }
            if (!has_alt) {
                const char *att_alt = CODOL_319ComposedAltName(text);
                if (att_alt && att_alt[0] && CODOL_319WeaponId(att_alt) > 0) has_alt = 1;
            }
        }
    }
#ifdef CODOL_SERVER
    /* Skip any slot already claimed as a connected client's composed alt-fire wire index
     * (live 2026-12-14: mid-match composition of slot 1245 overwrote client 4's Destroyer
     * alt-fire slot 1245 and corrupted alt-fire switching to stale slot 1246). */
    while (composed319_count < COMPOSED319_MAX) {
        extern int CODOL_319IsClientAltWireReserved(unsigned slot);
        unsigned cand = (unsigned)(COMPOSED319_FIRST + composed319_count);
        if (!CODOL_319IsClientAltWireReserved(cand) &&
            (!has_alt || !CODOL_319IsClientAltWireReserved(cand + 1u)))
            break;
        composed319[composed319_count++][0] = 0;
    }
#endif
    if (composed319_count >= COMPOSED319_MAX) return 0;
    snprintf(composed319[composed319_count], sizeof(composed319[0]), "%s", text);
    if (created) *created = 1;
    i = composed319_count++;
    if (has_alt && composed319_count < COMPOSED319_MAX)
        composed319[composed319_count++][0] = 0;
    return (int)(COMPOSED319_FIRST + i);
}
unsigned CODOL_319ComposedCount(void) { return composed319_count; }
/* entries the gamestate names: the reserved alternate-fire slots stay empty */
unsigned CODOL_319ComposedNamedCount(void)
{
    unsigned i, n = 0;
    for (i = 0; i < composed319_count; ++i) if (composed319[i][0]) ++n;
    return n;
}
const char *CODOL_319ComposedText(unsigned i) { return i < composed319_count ? composed319[i] : NULL; }

static const char *const link_tags319[CODOL_319_LINK_TAG_COUNT] = {"tag_weapon_right", "tag_weapon_left", "tag_inhand"};
const char *CODOL_319LinkTagName(unsigned i) { return i < CODOL_319_LINK_TAG_COUNT ? link_tags319[i] : ""; }
int CODOL_319LinkTag(const char *name)
{
    unsigned i;
    if (!name) return 0;
    for (i = 0; i < CODOL_319_LINK_TAG_COUNT; ++i)
        if (!strcmp(link_tags319[i], name)) return (int)(CODOL_319_LINK_TAG_FIRST + i);
    return 0;
}

int CODOL_319ConfigstringSlot(unsigned qa)
{
    if (qa < 1975) return (int)qa;
    if (qa < 1995) return (int)qa + 477;
    if (qa < 2035) return -1;
    if (qa < 6343) return (int)qa + 517;
    if (qa < 6351) return (int)qa + 1317;
    if (qa < 7058) return (int)qa + 5446;
    return -1;
}

int CODOL_319ConfigstringIndex(unsigned qa)
{
    const unsigned char *t;
    int slot = CODOL_319ConfigstringSlot(qa);
    if (slot < 0 || slot >= CODOL_319_MAX_CONFIGSTRINGS) return -1;
    t = load_types();
    if (t && t[slot] < 23 && t[slot] != 21) return -1;
    return slot;
}
