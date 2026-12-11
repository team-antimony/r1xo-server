/* CoD Online 3.19.26.22 PM_Weapon environment, definition loader, and math helpers.
 * Replaces codol_319_pmweapon_glue.c without setjmp/longjmp or raw pointer-to-int casts.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "pm319_defs.h"
#include "codol_319_csmap.h"
#ifdef CODOL_SERVER
#include "v461_attach.h"
#endif

#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef _WIN32
#include <strings.h>
#define _stricmp strcasecmp
#define _strnicmp strncasecmp
#endif
#include <time.h>

#ifndef GLUE_CHANNEL_SERVER
#define GLUE_CHANNEL_SERVER 0xF
#endif

/* External server hooks */
typedef struct { const char *name; int columnCount, rowCount; const char **values; } pm319_engine_table_t;
int  CODOL_LoadEngineStringTable(const char *name, const pm319_engine_table_t **out);
void Com_Printf(int channel, const char *fmt, ...);
int  CODOL_TurretAdsAllowed(void);
int  CODOL_319ZoneWeaponRecord(const char *name, unsigned char *out, const char **strings);

static pm319_env_t g_default_env;
static const char  g_empty_name[4] = "";

pm319_env_t *pm319_default_env(void)
{
    return &g_default_env;
}

/* ---- Math / CRT helpers matching 3.19 client semantics ---- */

double pm319_approach(float target, float current, float rate, float dt)
{
    float d = target - current;
    float step = d * rate * dt;
    if (fabsf(d) <= 0.001f || fabsf(step) > fabsf(d))
        return target;
    return step + current;
}

double pm319_vec3_normalize(const float *in, float *out)
{
    float len = sqrtf(in[0] * in[0] + in[1] * in[1] + in[2] * in[2]);
    if (len > 0.0f) {
        out[0] = in[0] / len;
        out[1] = in[1] / len;
        out[2] = in[2] / len;
    } else {
        out[0] = out[1] = out[2] = 0.0f;
    }
    return len;
}

double pm319_vectoyaw(const float *vec)
{
    if (vec[1] == 0.0f && vec[0] == 0.0f)
        return vec[2] > 0.0f ? 90.0f : 270.0f;
    {
        float yaw = (float)(atan2(vec[1], vec[0]) * 57.295776f);
        return yaw < 0.0f ? yaw + 360.0f : yaw;
    }
}

float *pm319_rotate2d(float *out, const float *in, float deg)
{
    float r = deg * 0.01745329238474369f;
    float c = cosf(r);
    float s = sinf(r);
    float x = in[0];
    float y = in[1];
    out[0] = x * c - y * s;
    out[1] = x * s + y * c;
    return out;
}

int32_t pm319_prng(int32_t *state)
{
    int32_t r = 16807 * (*state % 0x1F31D) - 2836 * (*state / 0x1F31D);
    if (r <= 0)
        r += 0x7FFFFFFF;
    *state = r;
    return r;
}

/* ---- Ability modifier map (mp/coAbilityModifiersTable.csv) ---- */

#define PM319_ABILITY_IDS 1024
static struct {
    int      state; /* 0 not built, 1 built, -1 too few columns */
    int16_t  slot[PM319_ABILITY_IDS];
    uint32_t sum;
} g_ability_map;

static uint32_t ability_map_sum(void)
{
    uint32_t s = 0x9E3779B9u ^ (uint32_t)g_ability_map.state;
    int i;
    for (i = 0; i < PM319_ABILITY_IDS; ++i)
        s = (s << 5 | s >> 27) ^ (uint16_t)g_ability_map.slot[i];
    return s;
}

static int ability_map_build(void)
{
    const pm319_engine_table_t *t = NULL;
    int row, i;
    for (i = 0; i < PM319_ABILITY_IDS; ++i)
        g_ability_map.slot[i] = -2;
    if (CODOL_LoadEngineStringTable("mp/coAbilityModifiersTable.csv", &t) != 1 ||
        !t || !t->values || t->columnCount <= 0 || t->rowCount <= 0) {
        g_ability_map.state = 0;
        return 0;
    }
    g_ability_map.state = t->columnCount <= 2 ? -1 : 1;
    if (g_ability_map.state == 1) {
        for (row = 0; row < t->rowCount; ++row) {
            const char *id = t->values[row * t->columnCount];
            const char *cell = t->values[row * t->columnCount + 2];
            char *end;
            long n;
            if (!id || !*id)
                continue;
            n = strtol(id, &end, 10);
            if (*end || n < 0 || n >= PM319_ABILITY_IDS)
                continue;
            g_ability_map.slot[n] = (int16_t)(cell && *cell ? atoi(cell) : -3);
        }
    }
    g_ability_map.sum = ability_map_sum();
    return 1;
}

int pm319_ability_slot(int id, int *slot)
{
    static int damage_reported;
    int v;
    if (g_ability_map.state != 0 && ability_map_sum() != g_ability_map.sum) {
        if (!damage_reported) {
            damage_reported = 1;
            Com_Printf(GLUE_CHANNEL_SERVER,
                       "3.19 PM_Weapon: ability map DAMAGED at server time %d (lookup %d); rebuilt.\n",
                       g_default_env.now_ms, id);
        }
        g_ability_map.state = 0;
    }
    if (g_ability_map.state == 0 && !ability_map_build())
        return 0;
    if (g_ability_map.state < 0)
        return -1;
    v = (id >= 0 && id < PM319_ABILITY_IDS) ? g_ability_map.slot[id] : -2;
    if (v < 0)
        return v;
    *slot = v;
    return 1;
}

void pm319_ability_lookup_failed(int id, int reason)
{
    static uint8_t seen[256];
    static const char *const why[] = {
        "no ability table", "table has too few columns", "no row for the id", "empty slot cell"
    };
    unsigned key = (unsigned)id & 0xFFu;
    if (reason < 0 || reason > 3 || (seen[key] & (1u << reason)))
        return;
    seen[key] |= (uint8_t)(1u << reason);
    Com_Printf(GLUE_CHANNEL_SERVER, "3.19 PM_Weapon: ability lookup %d failed (%s); modifier skipped\n",
               id, why[reason]);
}

/* ---- Weapon definition pointer sanitation & loading ---- */

static int looks_like_client_pointer(uint32_t v)
{
    return v >= 0x00400000u && v < 0x30000000u;
}

static int is_pointer_field(unsigned off)
{
    static const unsigned short fields[][2] = {
        {0,4},{16,10},{124,62},{372,62},{620,62},{1028,16},{1124,16},{1188,16},{1316,16},{1444,5},
        {1464,1},{1472,1},{1476,53},{1688,5},{1708,2},{1716,4},{1732,2},{1952,6},{1980,1},{1988,1},{2000,4},
        {2024,1},{2032,1},{2048,1},{2332,4},{2544,1},{2548,1},{2656,1},{2664,2},{2672,2},{2952,2},{2984,1},
        {2988,1},{2992,5},{3196,1},{3204,1},{3200,1},{3208,1},{3292,2},{3328,2},{3488,2},{3496,3},{3532,1},
        {3536,1},{3540,1},{3556,1},{3560,4},{3576,4},{3592,2},{3664,6},{3716,1},{3732,2},{3744,4},{3784,1},
        {3788,1},{3880,3},{4000,1},{4016,1}
    };
    unsigned i;
    for (i = 0; i < sizeof(fields) / sizeof(fields[0]); ++i) {
        if (off >= fields[i][0] && off < fields[i][0] + 4u * fields[i][1] && !((off - fields[i][0]) & 3))
            return 1;
    }
    return 0;
}

#define DEF319_ANIM_SLOTS 124
static void fill_anim_names(pm319_weapdef_t *d)
{
    unsigned i;
    for (i = 0; i < DEF319_ANIM_SLOTS; ++i) {
        if (!pm319_rd_ptr(d->raw, DEF319_OFF_ANIMS_RIGHT + 4u * i))
            pm319_wr_ptr(d->raw, DEF319_OFF_ANIMS_RIGHT + 4u * i, g_empty_name);
    }
}

#ifdef CODOL_SERVER
static const struct { unsigned short qa, shift; } g_runs319[] = {
    {0x000, 0},   {0x038, 4},   {0x08c, 12},  {0x158, 28},  {0x16c, 36},  {0x238, 52},  {0x24c, 60},  {0x318, 76},
    {0x478, 268}, {0x4a4, 288}, {0x578, 308}, {0x6d8, 312}, {0x700, 316}, {0x70c, 317}, {0x713, 319}, {0x716, 320},
    {0x8c0, 324}, {0x8fc, 336}, {0xa6c, 344}, {0xb80, 348}, {0xc6c, 352}, {0xd20, 356}, {0xd43, 360}, {0xd84, 361},
    {0xd85, 362}, {0xd8c, 363}, {0xd9e, 364}, {0xda9, 365}, {0xdb2, 402}, {0xdb8, 408}, {0xe1c, 416}
};
#define QA_DEF_SIZE 3624

static pm319_weapdef_t *build_def_from_qa(const uint8_t *qa)
{
    pm319_weapdef_t *d = calloc(1, sizeof(*d));
    unsigned r, n = (unsigned)(sizeof(g_runs319) / sizeof(g_runs319[0])), off;
    if (!d)
        return NULL;
    for (r = 0; r < n; ++r) {
        unsigned start = g_runs319[r].qa;
        unsigned stop = r + 1 < n ? g_runs319[r + 1].qa : QA_DEF_SIZE;
        unsigned dst = start + g_runs319[r].shift;
        if (dst + (stop - start) > PM319_WEAPDEF_SIZE)
            stop = start + (PM319_WEAPDEF_SIZE - dst);
        memcpy(d->raw + dst, qa + start, stop - start);
    }
    for (off = 0; off + 4 <= PM319_WEAPDEF_SIZE; off += 4) {
        uint32_t v = pm319_rd_u32(d->raw, off);
        if (is_pointer_field(off) && looks_like_client_pointer(v))
            pm319_wr_ptr(d->raw, off, g_empty_name);
    }
    fill_anim_names(d);
    return d;
}

static void resolve_data_file(const char *dir, const char *file, char *out, size_t outsz)
{
    CODOL_319ResolveDataFile(dir, file, out, outsz);
}
#else
static void resolve_data_file(const char *dir, const char *file, char *out, size_t outsz)
{
    snprintf(out, outsz, "%s%s", dir ? dir : "", file);
}
#endif

static void load_anim_names(pm319_env_t *env, const char *dir)
{
    char path[300], line[512];
    FILE *f;
    resolve_data_file(dir, "r1-mod_weapon_anims319.tsv", path, sizeof(path));
    f = fopen(path, "rb");
    if (!f)
        return;
    while (fgets(line, sizeof(line), f)) {
        char *slot_s = strchr(line, '\t');
        char *anim, *end;
        int id, slot;
        if (!slot_s)
            continue;
        *slot_s++ = 0;
        anim = strchr(slot_s, '\t');
        if (!anim)
            continue;
        *anim++ = 0;
        end = strpbrk(anim, "\r\n");
        if (end)
            *end = 0;
        slot = atoi(slot_s);
        id = CODOL_319WeaponId(line);
        if (id > 0 && id < PM319_MAX_WEAPONS && env->defs[id] && slot > 0 && slot < 62 && anim[0]) {
            char *copy = strdup(anim);
            if (copy)
                pm319_wr_ptr(env->defs[id]->raw, DEF319_OFF_ANIMS_RIGHT + 4u * (unsigned)slot, copy);
        }
    }
    fclose(f);
}

static unsigned load_raw_defs(pm319_env_t *env, const char *dir)
{
    char path[300], name[65];
    uint8_t head[8];
    uint32_t count = 0, i;
    unsigned taken = 0, off;
    FILE *f;
    resolve_data_file(dir, "r1-mod_weapdefs319_raw.bin", path, sizeof(path));
    f = fopen(path, "rb");
    if (!f)
        return 0;
    if (fread(head, 1, 8, f) != 8 || memcmp(head, "R1WR", 4) != 0) {
        fclose(f);
        return 0;
    }
    memcpy(&count, head + 4, 4);
    for (i = 0; i < count; ++i) {
        pm319_weapdef_t *d = calloc(1, sizeof(*d));
        int id;
        if (!d)
            break;
        if (fread(name, 1, 64, f) != 64 || fread(d->raw, 1, PM319_WEAPDEF_SIZE, f) != PM319_WEAPDEF_SIZE) {
            free(d);
            break;
        }
        name[64] = 0;
        id = CODOL_319WeaponId(name);
        if (id <= 0 || id >= PM319_MAX_WEAPONS || id >= (int)CODOL_319_COMPOSED_FIRST) {
            free(d);
            continue;
        }
        for (off = 0; off + 4 <= PM319_WEAPDEF_SIZE; off += 4) {
            uint32_t v = pm319_rd_u32(d->raw, off);
            if (is_pointer_field(off) && looks_like_client_pointer(v))
                pm319_wr_ptr(d->raw, off, g_empty_name);
        }
        fill_anim_names(d);
        free(env->defs[id]);
        env->defs[id] = d;
        env->def_from_dump[id] = 1;
        ++taken;
    }
    fclose(f);
    return taken;
}

#ifdef CODOL_SERVER
static pm319_weapdef_t *zone_def(const char *name)
{
    static uint8_t raw[PM319_WEAPDEF_SIZE];
    static const char *strings[PM319_WEAPDEF_SIZE / 4];
    pm319_weapdef_t *d;
    unsigned off;
    if (!name || CODOL_319ZoneWeaponRecord(name, raw, strings) != 1)
        return NULL;
    d = malloc(sizeof(*d));
    if (!d)
        return NULL;
    memcpy(d->raw, raw, PM319_WEAPDEF_SIZE);
    for (off = 0; off + 4 <= PM319_WEAPDEF_SIZE; off += 4) {
        uint32_t v;
        if (!is_pointer_field(off))
            continue;
        v = pm319_rd_u32(d->raw, off);
        if (strings[off / 4])
            pm319_wr_ptr(d->raw, off, strdup(strings[off / 4]));
        else if (v)
            pm319_wr_ptr(d->raw, off, g_empty_name);
    }
    fill_anim_names(d);
    return d;
}

static int zone_string_id_byte(unsigned b)
{
    return (b >= 60 && b < 124) || (b >= 868 && b < 1028) || (b >= 1092 && b < 1124) ||
           (b >= 1252 && b < 1262) || (b >= 1284 && b < 1296) || (b >= 1380 && b < 1382);
}

static uint16_t g_zone_diff_at[PM319_WEAPDEF_SIZE];
static unsigned zone_compare(const pm319_weapdef_t *zone, const pm319_weapdef_t *dump)
{
    unsigned off, b, n = 0;
    for (off = 0; off + 4 <= PM319_WEAPDEF_SIZE; off += 4) {
        if (is_pointer_field(off) || zone_string_id_byte(off))
            continue;
        for (b = off; b < off + 4; ++b) {
            if (zone->raw[b] != dump->raw[b]) {
                ++n;
                if (g_zone_diff_at[b] < 0xFFFFu)
                    ++g_zone_diff_at[b];
            }
        }
    }
    return n;
}

#define ZONE_NAMES 4
static const unsigned short g_zone_name_field[ZONE_NAMES] = {
    DEF319_OFF_AMMO_NAME, DEF319_OFF_CLIP_NAME, 2048, DEF319_OFF_ALT_WEAPON_NAME
};
static const char *g_zone_names[PM319_MAX_WEAPONS][ZONE_NAMES];

static const char *zone_effective_name(unsigned id, unsigned k)
{
    const char *s = g_zone_names[id][k];
    if (s && *s)
        return s;
    return k < 2 ? CODOL_319WeaponName(id) : NULL;
}

static void zone_fill_indices(pm319_env_t *env)
{
    unsigned id, j, k;
    unsigned comp_first = (unsigned)CODOL_319_COMPOSED_FIRST;
    for (id = 1; id < comp_first && id < PM319_MAX_WEAPONS; ++id) {
        pm319_weapdef_t *d = env->defs[id];
        int found[3] = {-1, -1, -1}, alt = 0;
        if (!d || env->def_from_dump[id])
            continue;
        /* Match 3.19 client sub_42EC80 (ammoIndex), sub_42EE90 (clipIndex), sub_42ED80 (sharedCap):
         * ammoIndex only shares by szAmmoName when raw[3793] || raw[3792];
         * clipIndex only shares by szClipName when raw[3794] || raw[3792]. */
        if (d->raw[3793] || d->raw[3792]) {
            const char *want = zone_effective_name(id, 0);
            if (want) {
                for (j = 1; j <= id; ++j) {
                    const pm319_weapdef_t *o = env->defs[j];
                    const char *have = zone_effective_name(j, 0);
                    if (o && (o->raw[3793] || o->raw[3792]) && have && !strcmp(have, want)) {
                        found[0] = (int)j;
                        break;
                    }
                }
            }
        }
        if (found[0] <= 0)
            found[0] = (int)id;
        if (!d->raw[3866]) {
            if (d->raw[3794] || d->raw[3792]) {
                const char *want = zone_effective_name(id, 1);
                if (want) {
                    for (j = 1; j <= id; ++j) {
                        const pm319_weapdef_t *o = env->defs[j];
                        const char *have = zone_effective_name(j, 1);
                        if (o && (o->raw[3794] || o->raw[3792]) && have && !strcmp(have, want)) {
                            found[1] = (int)j;
                            break;
                        }
                    }
                }
            }
            if (found[1] <= 0)
                found[1] = (int)id;
        }
        {
            const char *want = zone_effective_name(id, 2);
            if (want) {
                for (j = 1; j <= id; ++j) {
                    const char *have = zone_effective_name(j, 2);
                    if (have && !strcmp(have, want)) {
                        found[2] = (int)j;
                        break;
                    }
                }
            }
        }
        if (g_zone_names[id][3] && *g_zone_names[id][3])
            alt = CODOL_319WeaponId(g_zone_names[id][3]);
        pm319_wr_i32(d->raw, DEF319_OFF_AMMO_INDEX, found[0] > 0 ? found[0] : (int)id);
        if (!d->raw[3866])
            pm319_wr_i32(d->raw, DEF319_OFF_CLIP_INDEX, found[1] > 0 ? found[1] : (int)id);
        pm319_wr_i32(d->raw, 2052, found[2]);
        pm319_wr_i32(d->raw, DEF319_OFF_ALT_WEAPON_INDEX, alt > 0 ? alt : 0);
        for (k = 0; k < 3; ++k) {
            const char *p = (const char *)pm319_rd_ptr(d->raw, 3880 + 4u * k);
            int w = (p && p != g_empty_name && *p) ? CODOL_319WeaponId(p) : 0;
            pm319_wr_i32(d->raw, 3892 + 4u * k, w > 0 ? w : 0);
        }
        {
            const char *sp = (const char *)pm319_rd_ptr(d->raw, 3716);
            int sw = (sp && sp != g_empty_name && *sp) ? CODOL_319WeaponId(sp) : 0;
            pm319_wr_i32(d->raw, 3720, sw > 0 ? sw : 0);
        }
    }
    for (id = CODOL_319_COMPOSED_FIRST - 1; id >= 1; --id) {
        pm319_weapdef_t *d = env->defs[id];
        uint32_t alt_id;
        int32_t clip;
        if (!d || env->def_from_dump[id])
            continue;
        alt_id = pm319_def_u32(d, DEF319_OFF_ALT_WEAPON_INDEX);
        if (!alt_id || alt_id == id || alt_id >= comp_first ||
            !env->defs[alt_id] || env->def_from_dump[alt_id])
            continue;
        /* Match 3.19 sub_42EF60: only share parent's clipIndex when alt's raw[3866] != 0. */
        if (env->defs[alt_id]->raw[3866]) {
            clip = pm319_def_i32(d, DEF319_OFF_CLIP_INDEX);
            pm319_wr_i32(env->defs[alt_id]->raw, DEF319_OFF_CLIP_INDEX, clip);
        }
    }
    for (id = 1; id < comp_first && id < PM319_MAX_WEAPONS; ++id) {
        pm319_weapdef_t *d = env->defs[id];
        int type;
        if (!d || env->def_from_dump[id])
            continue;
        type = pm319_def_i32(d, DEF319_OFF_WEAP_TYPE);
        if (d->raw[DEF319_OFF_NO_CLIP] && type != 3)
            pm319_wr_u32(d->raw, DEF319_OFF_CLIP_INDEX, UINT32_MAX);
    }
}

static void load_zone_defs(pm319_env_t *env)
{
    unsigned id, compared = 0, differing = 0, taken = 0, shown = 0, b;
    unsigned comp_first = (unsigned)CODOL_319_COMPOSED_FIRST;
    static pm319_weapdef_t *dump_copy[PM319_MAX_WEAPONS];
    memset(g_zone_diff_at, 0, sizeof(g_zone_diff_at));
    memset(g_zone_names, 0, sizeof(g_zone_names));
    for (id = 1; id < comp_first && id < PM319_MAX_WEAPONS; ++id) {
        const char *name = CODOL_319WeaponName(id);
        pm319_weapdef_t *d = zone_def(name);
        unsigned k;
        if (!d)
            continue;
        for (k = 0; k < ZONE_NAMES; ++k) {
            const char *p = (const char *)pm319_rd_ptr(d->raw, g_zone_name_field[k]);
            g_zone_names[id][k] = (p && p != g_empty_name) ? p : NULL;
        }
        if (env->def_from_dump[id] && env->defs[id]) {
            dump_copy[id] = env->defs[id];
            env->defs[id] = NULL;
        } else {
            free(env->defs[id]);
        }
        env->defs[id] = d;
        env->def_from_dump[id] = 0;
        ++taken;
    }
    zone_fill_indices(env);
    for (id = 1; id < comp_first && id < PM319_MAX_WEAPONS; ++id) {
        const char *name = CODOL_319WeaponName(id);
        pm319_weapdef_t *d = env->defs[id];
        if (!dump_copy[id])
            continue;
        if (d && !env->def_from_dump[id]) {
            unsigned n = zone_compare(d, dump_copy[id]);
            ++compared;
            if (n) {
                ++differing;
                if (shown < 8) {
                    unsigned off, at = 0;
                    ++shown;
                    for (off = 0; off < PM319_WEAPDEF_SIZE; ++off) {
                        if (!is_pointer_field(off & ~3u) && !zone_string_id_byte(off) &&
                            d->raw[off] != dump_copy[id]->raw[off]) {
                            at = off & ~3u;
                            break;
                        }
                    }
                    Com_Printf(GLUE_CHANNEL_SERVER,
                               "3.19 PM_Weapon: zone record of %u %s differs from client dump in %u byte(s), first +%u zone 0x%08x dump 0x%08x\n",
                               id, name ? name : "?", n, at,
                               pm319_def_u32(d, at), pm319_def_u32(dump_copy[id], at));
                }
            }
        }
        free(dump_copy[id]);
        dump_copy[id] = NULL;
    }
    env->defs_zone = taken;
    Com_Printf(GLUE_CHANNEL_SERVER,
               "3.19 PM_Weapon: %u weapon definitions from the 3.19 zones; %u compared with the client dump, %u differ\n",
               taken, compared, differing);
    if (differing) {
        char line[900];
        int len = 0;
        for (b = 0; b < PM319_WEAPDEF_SIZE && len < (int)sizeof(line) - 32; ++b) {
            unsigned e = b, most = 0;
            if (!g_zone_diff_at[b])
                continue;
            while (e < PM319_WEAPDEF_SIZE && g_zone_diff_at[e]) {
                if (g_zone_diff_at[e] > most)
                    most = g_zone_diff_at[e];
                ++e;
            }
            len += snprintf(line + len, sizeof(line) - (size_t)len, " +%u..%u:%u", b, e - 1, most);
            b = e;
        }
        Com_Printf(GLUE_CHANNEL_SERVER, "3.19 PM_Weapon: differing bytes (+first..last:weapons):%s\n", line);
    }
}
#endif

void pm319_env_load_defs(pm319_env_t *env, const char *dir)
{
    unsigned id;
    if (!env->initialized)
        pm319_env_init(env);
    snprintf(env->att_dir, sizeof(env->att_dir), "%s", dir ? dir : "");
    env->defs_loaded = 0;
    fill_anim_names(&env->empty_def);
#ifdef CODOL_SERVER
    load_zone_defs(env);
    if (env->defs_zone == 0) {
        for (id = 1; id < (unsigned)CODOL_319_COMPOSED_FIRST && id < PM319_MAX_WEAPONS; ++id) {
            const char *name = CODOL_319WeaponName(id);
            const uint8_t *qa = name ? CODOL_319WeaponRecord(name) : NULL;
            if (!qa)
                continue;
            free(env->defs[id]);
            env->defs[id] = build_def_from_qa(qa);
        }
        env->defs_raw = load_raw_defs(env, dir);
        if (dir)
            load_anim_names(env, dir);
    }
#else
    env->defs_raw = load_raw_defs(env, dir);
    if (dir)
        load_anim_names(env, dir);
#endif
    for (id = 1; id < PM319_MAX_WEAPONS; ++id) {
        if (env->defs[id])
            ++env->defs_loaded;
    }
#ifdef CODOL_SERVER
    {
        unsigned c;
        for (c = 0; c < CODOL_319ComposedCount(); ++c) {
            const char *text = CODOL_319ComposedText(c);
            unsigned base = 0, slot = CODOL_319_COMPOSED_FIRST + c;
            if (text && sscanf(text, "** %u", &base) == 1 && base < PM319_MAX_WEAPONS && slot < PM319_MAX_WEAPONS)
                env->defs[slot] = env->defs[base];
        }
    }
#endif
}

/* ---- Attachment overrides (r1-mod_attach319.bin) ---- */

typedef struct {
    uint16_t weapon;
    uint16_t slot;
    uint32_t count;
    uint8_t *entries;
} pm319_att_block_t;

static pm319_att_block_t *g_att;
static unsigned g_att_count, g_att_default_count;
static uint8_t *g_att_default;
static int g_att_tried;
static int g_att_renames_clip;

static void load_attach(const pm319_env_t *env)
{
    char path[300];
    uint8_t head[4];
    FILE *f;
    unsigned cap = 0;
    g_att_tried = 1;
    resolve_data_file(env->att_dir, "r1-mod_attach319.bin", path, sizeof(path));
    f = fopen(path, "rb");
    if (!f)
        return;
    if (fread(head, 1, 4, f) != 4 || memcmp(head, "R1AT", 4) != 0 ||
        fread(&g_att_default_count, 4, 1, f) != 1 || g_att_default_count > 512) {
        fclose(f);
        g_att_default_count = 0;
        return;
    }
    g_att_default = malloc(12u * g_att_default_count + 1u);
    if (!g_att_default || fread(g_att_default, 12, g_att_default_count, f) != g_att_default_count)
        g_att_default_count = 0;
    for (;;) {
        uint16_t w = 0, slot = 0;
        uint32_t count = 0;
        if (fread(&w, 2, 1, f) != 1 || !w || fread(&slot, 2, 1, f) != 1 ||
            fread(&count, 4, 1, f) != 1 || count > 512)
            break;
        if (g_att_count == cap) {
            unsigned new_cap = cap ? 2u * cap : 1024u;
            pm319_att_block_t *grown = realloc(g_att, new_cap * sizeof(*g_att));
            if (!grown)
                break;
            g_att = grown;
            cap = new_cap;
        }
        g_att[g_att_count].weapon = w;
        g_att[g_att_count].slot = slot;
        g_att[g_att_count].count = count;
        g_att[g_att_count].entries = malloc(12u * count + 1u);
        if (!g_att[g_att_count].entries || fread(g_att[g_att_count].entries, 12, count, f) != count)
            break;
        ++g_att_count;
    }
    fclose(f);
}

typedef struct { unsigned offset, op; const uint8_t *e; } pm319_att_entry_t;

static int att_cmp(const void *a, const void *b)
{
    const pm319_att_entry_t *x = (const pm319_att_entry_t *)a;
    const pm319_att_entry_t *y = (const pm319_att_entry_t *)b;
    if (x->offset != y->offset)
        return (int)x->offset - (int)y->offset;
    return (int)x->op - (int)y->op;
}

static float op_apply(unsigned op, float base, float current, float value)
{
    switch (op) {
    case 7: return current + value;
    case 8: return base * value + current;
    case 9: return current * value;
    default: return value;
    }
}

static void att_apply_one(uint8_t *def, const uint8_t *base, const uint8_t *e)
{
    unsigned type = e[0], op = e[1], off = (unsigned)e[4] | ((unsigned)e[5] << 8);
    float value, fb, fc;
    int32_t ib, ic, iv;
    memcpy(&value, e + 8, 4);
    if (off + 4 > PM319_WEAPDEF_SIZE)
        return;
    switch (type) {
    case 4:
        ib = pm319_rd_i32(base, off);
        ic = pm319_rd_i32(def, off);
        iv = (int32_t)op_apply(op, (float)ib, (float)ic, value);
        pm319_wr_i32(def, off, iv);
        break;
    case 5:
        iv = 16843009 * (int32_t)e[8];
        pm319_wr_i32(def, off, iv);
        break;
    case 6:
        iv = pm319_rd_i32(e, 8);
        def[off] = iv != 0 ? 1 : 0;
        break;
    case 7:
        fb = pm319_rd_f32(base, off);
        fc = pm319_rd_f32(def, off);
        fc = op_apply(op, fb, fc, value);
        pm319_wr_f32(def, off, fc);
        break;
    case 8:
        if (op != 8 && op != 9)
            value *= 17.6f;
        fb = pm319_rd_f32(base, off);
        fc = pm319_rd_f32(def, off);
        fc = op_apply(op, fb, fc, value);
        pm319_wr_f32(def, off, fc);
        break;
    case 16: case 17: case 18: case 19: case 20: case 32: case 39:
        iv = pm319_rd_i32(e, 8);
        pm319_wr_i32(def, off, iv);
        break;
    case 9:
        if (op != 8 && op != 9)
            value *= 1000.0f;
        ib = pm319_rd_i32(base, off);
        ic = pm319_rd_i32(def, off);
        iv = (int32_t)op_apply(op, (float)ib, (float)ic, value);
        pm319_wr_i32(def, off, iv);
        break;
    default:
        /* Retail 0x0042DD70: every other enum/int type >= 16 (weapType, weapClass,
         * penetrateType, impactType, fireType, ...) stores the 32-bit payload;
         * 40/41 hideTags and 43..45 are handled elsewhere. */
        if (type >= 16 && type != 40 && type != 41 && type != 43 && type != 44 && type != 45)
            pm319_wr_i32(def, off, pm319_rd_i32(e, 8));
        break;
    }
}

static const pm319_att_block_t *att_find(unsigned weapon, unsigned slot)
{
    unsigned i;
    for (i = 0; i < g_att_count; ++i) {
        if (g_att[i].weapon == weapon && g_att[i].slot == slot)
            return &g_att[i];
    }
    return NULL;
}

static unsigned apply_attachments(uint8_t *def, const uint8_t *base, unsigned base_id,
                                  const unsigned *slots, unsigned nslots)
{
    pm319_att_entry_t a[512], b[512];
    unsigned na = 0, nb = 0, i, k, applied = 0;
#ifdef CODOL_SERVER
    if (V461_AttachIsLoaded() || V461_AttachBuild()) {
        uint32_t def_cnt = 0;
        const uint8_t *def_ent = V461_AttachDefaultEntries(&def_cnt);
        for (k = 0; k < nslots; ++k) {
            uint32_t count = 0;
            const uint8_t *entries = V461_AttachWeaponSlotEntries(base_id, slots[k], &count);
            if (!entries) {
                entries = def_ent;
                count = def_cnt;
            }
            for (i = 0; i < count && entries; ++i) {
                const uint8_t *e = entries + 12u * i;
                pm319_att_entry_t x;
                x.offset = (unsigned)e[4] | ((unsigned)e[5] << 8);
                x.op = e[1];
                x.e = e;
                if (x.offset == DEF319_OFF_CLIP_NAME)
                    g_att_renames_clip = 1;
                if (x.op >= 6 && x.op <= 9) {
                    if (nb < 512)
                        b[nb++] = x;
                } else if (na < 512) {
                    a[na++] = x;
                }
            }
        }
        goto apply_sorted;
    }
#endif
    if (!g_att_count && !g_att_default_count)
        return 0;
    for (k = 0; k < nslots; ++k) {
        const pm319_att_block_t *blk = att_find(base_id, slots[k]);
        unsigned count = blk ? blk->count : g_att_default_count;
        const uint8_t *entries = blk ? blk->entries : g_att_default;
        for (i = 0; i < count && entries; ++i) {
            const uint8_t *e = entries + 12u * i;
            pm319_att_entry_t x;
            x.offset = (unsigned)e[4] | ((unsigned)e[5] << 8);
            x.op = e[1];
            x.e = e;
            if (x.offset == DEF319_OFF_CLIP_NAME)
                g_att_renames_clip = 1;
            if (x.op >= 6 && x.op <= 9) {
                if (nb < 512)
                    b[nb++] = x;
            } else if (na < 512) {
                a[na++] = x;
            }
        }
    }
#ifdef CODOL_SERVER
apply_sorted:
#endif
    qsort(a, na, sizeof(a[0]), att_cmp);
    for (i = 0; i < na;) {
        unsigned end = i + 1, v = i;
        while (end < na && a[end].offset == a[i].offset)
            ++end;
        if (a[i].op <= 2) {
            att_apply_one(def, base, a[i].e);
            ++applied;
        } else {
            if (a[v].op == 3) {
                att_apply_one(def, base, a[v].e);
                ++applied;
                ++v;
            }
            while (v < end && a[v].op == 3)
                ++v;
            while (v < end && a[v].op == 4) {
                att_apply_one(def, base, a[v].e);
                ++applied;
                ++v;
            }
            for (; v < end; ++v) {
                att_apply_one(def, base, a[v].e);
                ++applied;
            }
        }
        i = end;
    }
    qsort(b, nb, sizeof(b[0]), att_cmp);
    for (i = 0; i < nb; ++i) {
        att_apply_one(def, base, b[i].e);
        ++applied;
    }
    return applied;
}

static void attach_poll(pm319_env_t *env)
{
    static int last;
#ifdef CODOL_SERVER
    static int native_logged;
    if (V461_AttachIsLoaded() || V461_AttachBuild()) {
        if (!native_logged) {
            unsigned id;
            native_logged = 1;
            Com_Printf(GLUE_CHANNEL_SERVER, "3.19 PM_Weapon: %u native v461 attachment override pair(s) loaded\n",
                       V461_AttachTotalPairs());
            for (id = CODOL_319_COMPOSED_FIRST; id < PM319_MAX_WEAPONS; ++id) {
                if (env->defs[id]) {
                    free(env->defs[id]);
                    env->defs[id] = NULL;
                }
            }
        }
        return;
    }
#endif
    int now = (int)clock() / (CLOCKS_PER_SEC / 1000 ? CLOCKS_PER_SEC / 1000 : 1);
    unsigned id;
    if (g_att_count || g_att_default_count)
        return;
    if (g_att_tried && now - last < 5000)
        return;
    last = now;
    load_attach(env);
    if (!g_att_count && !g_att_default_count)
        return;
    Com_Printf(GLUE_CHANNEL_SERVER, "3.19 PM_Weapon: %u attachment override block(s) loaded; composed weapons rebuilt\n",
               g_att_count);
    for (id = CODOL_319_COMPOSED_FIRST; id < PM319_MAX_WEAPONS; ++id) {
        if (env->defs[id]) {
            free(env->defs[id]);
            env->defs[id] = NULL;
        }
    }
}

int pm319_env_attach_slot_setting(pm319_env_t *env, unsigned weapon, unsigned offset)
{
    unsigned i, k;
#ifdef CODOL_SERVER
    if (V461_AttachIsLoaded() || V461_AttachBuild())
        return V461_AttachSlotSetting(weapon, offset);
#endif
    attach_poll(env);
    for (i = 0; i < g_att_count; ++i) {
        if (g_att[i].weapon != weapon)
            continue;
        for (k = 0; k < g_att[i].count; ++k) {
            if (((unsigned)g_att[i].entries[12 * k + 4] | ((unsigned)g_att[i].entries[12 * k + 5] << 8)) == offset)
                return (int)g_att[i].slot;
        }
    }
    return 0;
}

void pm319_env_set_alt_link(pm319_env_t *env, int id, int link)
{
    if (id > 0 && id < PM319_MAX_WEAPONS && env->defs[id] && env->defs[id] != &env->empty_def)
        pm319_wr_i32(env->defs[id]->raw, DEF319_OFF_ALT_WEAPON_INDEX, link);
}

static void composed_defs_sync(pm319_env_t *env)
{
    unsigned id, gen = CODOL_319ComposedGeneration();
    if (gen == env->composed_gen)
        return;
    env->composed_gen = gen;
    for (id = 1; id < PM319_MAX_WEAPONS; ++id) {
        if (env->def_is_composed[id]) {
            free(env->defs[id]);
            env->defs[id] = NULL;
            env->def_is_composed[id] = 0;
        }
    }
}

int pm319_env_ensure_def(pm319_env_t *env, int id)
{
    const char *text, *gun;
    char tag[16], alt[96];
    unsigned base = 0;
    int target = 0;
    composed_defs_sync(env);
    attach_poll(env);
    if (id < (int)CODOL_319_COMPOSED_FIRST || id >= PM319_MAX_WEAPONS)
        return id > 0 && id < PM319_MAX_WEAPONS && env->defs[id] != NULL;
    if (env->defs[id])
        return 1;
    text = CODOL_319ComposedText((unsigned)(id - (int)CODOL_319_COMPOSED_FIRST));
    if (!text)
        return 0;
    if (text[0]) {
        if (sscanf(text, "%15s %u", tag, &base) == 2 && base > 0 && base < (unsigned)CODOL_319_COMPOSED_FIRST)
            target = (int)base;
    } else if (id > (int)CODOL_319_COMPOSED_FIRST) {
        const char *parent = CODOL_319ComposedText((unsigned)(id - 1 - (int)CODOL_319_COMPOSED_FIRST));
        if (parent && sscanf(parent, "%15s %u", tag, &base) == 2 &&
            base > 0 && base < (unsigned)CODOL_319_COMPOSED_FIRST) {
            if (env->defs[base] && pm319_def_i32(env->defs[base], DEF319_OFF_INVENTORY_TYPE) != 3)
                target = pm319_def_i32(env->defs[base], DEF319_OFF_ALT_WEAPON_INDEX);
            if (target <= 0) {
                const char *att_alt = CODOL_319ComposedAltName(parent);
                if (att_alt && att_alt[0])
                    target = CODOL_319WeaponId(att_alt);
            }
            if (target <= 0 && (gun = CODOL_319WeaponName(base)) != NULL) {
                snprintf(alt, sizeof(alt), "altfire%s", gun);
                target = CODOL_319WeaponId(alt);
            }
        }
    }
    if (target <= 0 || target >= PM319_MAX_WEAPONS || !env->defs[target])
        return 0;
    {
        pm319_weapdef_t *copy = malloc(sizeof(*copy));
        int link = 0;
        const char *next;
        if (!copy)
            return 0;
        memcpy(copy->raw, env->defs[target]->raw, PM319_WEAPDEF_SIZE);
        if (text[0]) {
            next = CODOL_319ComposedText((unsigned)(id + 1 - (int)CODOL_319_COMPOSED_FIRST));
            if (next && !next[0])
                link = id + 1;
        } else {
            link = id - 1;
        }
        if (text[0]) {
            unsigned slots[32], nslots = 0, field = 0, applied;
            const char *c = text;
            while (*c && nslots < 32) {
                while (*c == ' ')
                    ++c;
                if (!*c)
                    break;
                if (field >= 4)
                    slots[nslots++] = (unsigned)strtoul(c, NULL, 10);
                while (*c && *c != ' ')
                    ++c;
                ++field;
            }
            g_att_renames_clip = 0;
            applied = apply_attachments(copy->raw, env->defs[target]->raw, (unsigned)target, slots, nslots);
            if (nslots)
                Com_Printf(GLUE_CHANNEL_SERVER,
                           "3.19 PM_Weapon: composed weapon %d (%s) built from %d, %u part(s), %u override(s)\n",
                           id, text, target, nslots, applied);
            /* Retail 0x00431810 -> 0x0042D8D0: ADS lerp reciprocals are recomputed from
             * the (possibly overridden) ADS transition times after attachments. */
            {
                int32_t ads_in = pm319_rd_i32(copy->raw, DEF319_OFF_ADS_TRANS_IN_TIME);
                int32_t ads_out = pm319_rd_i32(copy->raw, DEF319_OFF_ADS_TRANS_OUT_TIME);
                pm319_wr_f32(copy->raw, DEF319_OFF_ADS_RATE_IN,
                             ads_in <= 0 ? 0.0033333334f : (float)(1.0 / (double)ads_in));
                pm319_wr_f32(copy->raw, DEF319_OFF_ADS_RATE_OUT,
                             ads_out <= 0 ? 0.002f : (float)(1.0 / (double)ads_out));
            }
        }
        if (link)
            pm319_wr_i32(copy->raw, DEF319_OFF_ALT_WEAPON_INDEX, link);
        {
            int clip_key = pm319_def_i32(copy, DEF319_OFF_CLIP_INDEX);
            if (!(copy->raw[DEF319_OFF_NO_CLIP] == 0 || pm319_def_i32(copy, DEF319_OFF_WEAP_TYPE) == 3))
                clip_key = -1;
            else if (!copy->raw[3866] && !copy->raw[3794] && !copy->raw[3792])
                clip_key = id;
            else if (text[0] && g_att_renames_clip)
                clip_key = id;
            if (!text[0] && link > 0) {
                const char *parent = CODOL_319ComposedText((unsigned)(link - (int)CODOL_319_COMPOSED_FIRST));
                int plain_key = pm319_def_i32(env->defs[target], DEF319_OFF_CLIP_INDEX);
                if (parent && sscanf(parent, "%15s %u", tag, &base) == 2 && plain_key == (int)base)
                    clip_key = link;
            }
            pm319_wr_i32(copy->raw, DEF319_OFF_CLIP_INDEX, clip_key);
        }
        env->defs[id] = copy;
        env->def_is_composed[id] = 1;
    }
    return 1;
}

/* ---- Gametype / mode classification ---- */

static int prefix(const char *s, const char *p, size_t n)
{
    size_t len = strlen(p) + 1;
    if (n > len)
        n = len;
    return s && _strnicmp(s, p, n) == 0;
}

static int is_zombie_mode(const char *g)
{
    return prefix(g, "zarena", 6) || prefix(g, "zsurv", 5) || prefix(g, "zchamp", 6) ||
           prefix(g, "zhunt", 5) || prefix(g, "td", (size_t)-1);
}

int pm319_is_coop_gametype(const char *g)
{
    return g && (prefix(g, "coop", 4) || prefix(g, "zm", 2) || is_zombie_mode(g));
}

void pm319_env_set_game_mode(pm319_env_t *env, const char *gametype, const char *mapname)
{
    uint8_t mode;
    const char *g = gametype ? gametype : "";
    const char *m = mapname ? mapname : "";
    if (!env->initialized)
        pm319_env_init(env);
    if (env->gamemode_set && !strcmp(env->last_gametype, g) && !strcmp(env->last_mapname, m))
        return;
    env->gamemode_set = 1;
    snprintf(env->last_gametype, sizeof(env->last_gametype), "%s", g);
    snprintf(env->last_mapname, sizeof(env->last_mapname), "%s", m);
    if (prefix(g, "asym", 4) || prefix(g, "borg", 4)) mode = 1;
    else if (prefix(g, "clash", 5)) mode = 2;
    else if (*g && prefix(g, "spy", 3)) mode = 3;
    else if (*g && prefix(g, "chicken", 7)) mode = 4;
    else if (prefix(g, "zhunt", 5)) mode = 9;
    else if (prefix(g, "td", (size_t)-1)) mode = 12;
    else if (prefix(g, "nftbl", 5)) mode = 10;
    else if (*g && prefix(g, "vip", 3)) mode = 11;
    else if (prefix(g, "dmz", 3) || prefix(g, "tdmz", 4)) mode = 8;
    else if (is_zombie_mode(g)) mode = 5;
    else if (prefix(g, "dm", 2) || prefix(g, "oic", 3) || prefix(g, "gun", 3) ||
             prefix(g, "sas", 3) || prefix(g, "jugg", 4)) mode = 6;
    else if (prefix(m, "mp_shootingrange", 16) || prefix(m, "mp_cqbtraining", 14) ||
             prefix(m, "mp_trainingground", 17) || prefix(m, "coop_train_mp_firingrange", 25)) mode = 7;
    else mode = 0;
    env->level_state[717596] = mode;
    env->level_state[717597] = 0;
    env->level_state[717599] = pm319_is_coop_gametype(g) ? 1 : 0;
    env->dvars.gametype = env->last_gametype;
}

void pm319_env_init(pm319_env_t *env)
{
    unsigned i;
    memset(env, 0, sizeof(*env));
    fill_anim_names(&env->empty_def);
    for (i = 0; i < PM319_MAX_WEAPONS; ++i)
        env->clip_mult[i] = 1.0f;
    env->dvars.d2332 = 1;
    env->dvars.f210 = 250.0f;
    env->dvars.b3356 = 1;
    env->dvars.f168 = 110.0f;
    env->dvars.gametype = "dm";
    env->initialized = 1;
}

/* ---- pmove handler table (no-op stubs on dedicated server) ---- */
/* ---- Public codoMP_319 API ---- */
static int handler_trace(int a, int b, int c, int d, int e, int f)
{
    (void)a; (void)b; (void)c; (void)d; (void)e; (void)f;
    return 0;
}
typedef int (*pm319_handler_fn)(int, int, int, int, int, int);
static pm319_handler_fn g_handler_table[16] = {
    handler_trace, handler_trace, handler_trace, handler_trace,
    handler_trace, handler_trace, handler_trace, handler_trace,
    handler_trace, handler_trace, handler_trace, handler_trace,
    handler_trace, handler_trace, handler_trace, handler_trace
};
int         CODOL_319AbilitySlot(int id, int *slot) { return pm319_ability_slot(id, slot); }
void        CODOL_319AbilityLookupFailed(int id, int reason) { pm319_ability_lookup_failed(id, reason); }
void        BG_WeaponDefLoad(const char *dir) { pm319_env_load_defs(&g_default_env, dir); }
unsigned    BG_WeaponDefsLoaded(void) { return g_default_env.defs_loaded; }
unsigned    BG_WeaponDefsNative(void) { return g_default_env.defs_raw; }
const unsigned char *BG_WeaponDef(int id)
{
    return (id > 0 && id < PM319_MAX_WEAPONS && g_default_env.defs[id]) ? g_default_env.defs[id]->raw : NULL;
}
unsigned char *BG_WeaponDefMut(int id)
{
    if (id == 0)
        return g_default_env.empty_def.raw;
    return (id > 0 && id < PM319_MAX_WEAPONS && g_default_env.defs[id]) ? g_default_env.defs[id]->raw : NULL;
}
int         BG_WeaponDefEnsure(int id) { return pm319_env_ensure_def(&g_default_env, id); }
int         CODOL_319AttachSlotSetting(unsigned weapon, unsigned offset) { return pm319_env_attach_slot_setting(&g_default_env, weapon, offset); }
void        BG_WeaponDefSetAltLink(int id, int link) { pm319_env_set_alt_link(&g_default_env, id, link); }
void       *BG_WeaponHandlerTable(void) { return g_handler_table; }
unsigned char *BG_WeaponAnimTable(void) { return g_default_env.anim_table; }
void        BG_WeaponSetGameMode(const char *gametype, const char *mapname) { pm319_env_set_game_mode(&g_default_env, gametype, mapname); }
void        BG_WeaponSetTime(int ms) { g_default_env.now_ms = ms; }
int         BG_WeaponTime(void) { return g_default_env.now_ms; }
void        BG_WeaponEncodeValue(unsigned char *ps) { (void)ps; }
const char *BG_WeaponError(void) { return g_default_env.last_error; }
