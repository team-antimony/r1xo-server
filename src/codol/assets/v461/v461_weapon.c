/* CoD Online 3.19.26.22 native type-28 (WeaponDef) anim & ammo/clip key builder.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "v461_weapon.h"
#include "v461_ncs.h"
#include "codol_assets.h"
#include "codol_load_blocks.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef CODOL_SERVER
extern int CODOL_319ZoneWeaponRecord(const char *name, uint8_t *out, const char **strings);
#endif

#define V461_WEAP_MAX 2048u

typedef struct {
    char     name[64];
    char     ammo_name[64];
    char     clip_name[64];
    int      ammo_key;
    int      clip_key;
    char    *anims[V461_WEAP_ANIM_SLOTS];
    uint8_t *raw;
    uint8_t *qa_proj;
    int      valid;
} v461_weap_entry_t;

static v461_weap_entry_t g_weapons[V461_WEAP_MAX];
static unsigned          g_weapon_gen;
static int               g_weapon_loaded;
static int               g_weapon_count;

static void clear_weapons(void)
{
    unsigned i, s;
    for (i = 0; i < V461_WEAP_MAX; ++i) {
        for (s = 0; s < V461_WEAP_ANIM_SLOTS; ++s) {
            free(g_weapons[i].anims[s]);
            g_weapons[i].anims[s] = NULL;
        }
        free(g_weapons[i].raw);
        g_weapons[i].raw = NULL;
        free(g_weapons[i].qa_proj);
        g_weapons[i].qa_proj = NULL;
        g_weapons[i].name[0] = 0;
        g_weapons[i].ammo_name[0] = 0;
        g_weapons[i].clip_name[0] = 0;
        g_weapons[i].ammo_key = -1;
        g_weapons[i].clip_key = -1;
        g_weapons[i].valid = 0;
    }
    g_weapon_loaded = 0;
    g_weapon_count = 0;
}

int V461_WeaponBuild(void)
{
#ifdef CODOL_SERVER
    static uint8_t raw[V461_WEAPDEF_SIZE];
    static const char *strings[V461_WEAPDEF_SIZE / 4u];
    unsigned ncs_gen;
    int top, id, k;
    int count = 0;

    if (!V461_NcsIsLoaded())
        return 0;

    ncs_gen = V461_NcsGeneration();
    if (g_weapon_loaded && g_weapon_gen == ncs_gen && ncs_gen != 0)
        return 1;

    clear_weapons();
    top = V461_NcsWeaponTop();
    if (top <= 0)
        return 0;
    if ((unsigned)top >= V461_WEAP_MAX)
        top = (int)(V461_WEAP_MAX - 1u);

    for (id = 1; id <= top; ++id) {
        const char *wname = V461_NcsWeaponName((unsigned)id);
        unsigned s;
        if (!wname || !wname[0])
            continue;
        if (CODOL_319ZoneWeaponRecord(wname, raw, strings) != 1)
            continue;

        snprintf(g_weapons[id].name, sizeof(g_weapons[id].name), "%s", wname);
        g_weapons[id].raw = (uint8_t *)malloc(V461_WEAPDEF_SIZE);
        if (g_weapons[id].raw)
            memcpy(g_weapons[id].raw, raw, V461_WEAPDEF_SIZE);
        if (strings[V461_WEAP_OFF_AMMO_NAME / 4u] && strings[V461_WEAP_OFF_AMMO_NAME / 4u][0])
            snprintf(g_weapons[id].ammo_name, sizeof(g_weapons[id].ammo_name), "%s",
                     strings[V461_WEAP_OFF_AMMO_NAME / 4u]);
        if (strings[V461_WEAP_OFF_CLIP_NAME / 4u] && strings[V461_WEAP_OFF_CLIP_NAME / 4u][0])
            snprintf(g_weapons[id].clip_name, sizeof(g_weapons[id].clip_name), "%s",
                     strings[V461_WEAP_OFF_CLIP_NAME / 4u]);

        for (s = 1u; s < V461_WEAP_ANIM_SLOTS; ++s) {
            const char *an = strings[(V461_WEAP_OFF_ANIMS / 4u) + s];
            if (an && an[0]) {
                size_t len = strlen(an) + 1u;
                g_weapons[id].anims[s] = (char *)malloc(len);
                if (g_weapons[id].anims[s])
                    memcpy(g_weapons[id].anims[s], an, len);
            }
        }

        g_weapons[id].ammo_key = -1;
        g_weapons[id].clip_key = -1;
        for (k = 1; k <= id && (g_weapons[id].ammo_key < 0 || g_weapons[id].clip_key < 0); ++k) {
            if (!g_weapons[k].valid && k != id)
                continue;
            if (g_weapons[id].ammo_key < 0 && g_weapons[id].ammo_name[0] &&
                strcmp(g_weapons[k].ammo_name, g_weapons[id].ammo_name) == 0) {
                g_weapons[id].ammo_key = k;
            }
            if (g_weapons[id].clip_key < 0 && g_weapons[id].clip_name[0] &&
                strcmp(g_weapons[k].clip_name, g_weapons[id].clip_name) == 0) {
                g_weapons[id].clip_key = k;
            }
        }

        g_weapons[id].valid = 1;
        ++count;
    }

    if (count > 0) {
        g_weapon_gen = ncs_gen;
        g_weapon_loaded = 1;
        g_weapon_count = count;
        return 1;
    }
    return 0;
#else
    return g_weapon_loaded;
#endif
}

static uint32_t weap_rd_u32(const uint8_t *p)
{
    uint32_t v;
    memcpy(&v, p, 4);
    return v;
}

static const char *weap_resolve_str(const codol_load_blocks_t *blocks, uint32_t ptr)
{
    uint32_t blk, off;
    const char *s;
    if (!blocks || ptr == 0u || ptr == V461_PTR_INLINE)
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

static int parse_weapon_from_zone(const codol_asset_t *asset, const codol_load_blocks_t *blocks)
{
    enum { W_STRING, W_MODEL, W_EFFECT, W_MATERIAL, W_SOUND, W_SOUND_ARRAY, W_SOUND_LIST };
    static const unsigned short fields[][3] = {
        {0, 4, W_STRING}, {16, 10, W_MODEL}, {124, 62, W_STRING}, {372, 62, W_STRING}, {620, 62, W_STRING},
        {1028, 16, W_EFFECT}, {1124, 16, W_EFFECT}, {1188, 16, W_EFFECT}, {1316, 16, W_EFFECT}, {1444, 5, W_EFFECT},
        {1464, 1, W_STRING}, {1472, 1, W_STRING}, {1476, 53, W_SOUND}, {1688, 5, W_SOUND_LIST}, {1708, 2, W_SOUND_ARRAY},
        {1716, 4, W_EFFECT}, {1732, 2, W_MATERIAL}, {1952, 6, W_MATERIAL}, {1980, 1, W_MATERIAL},
        {1988, 1, W_MATERIAL}, {2000, 4, W_MATERIAL}, {2024, 1, W_STRING}, {2032, 1, W_STRING}
    };
    const uint8_t *h = asset->data;
    size_t pos = V461_WEAPDEF_SIZE;
    unsigned i, j, k;
    const char *wname = NULL;
    const char *anims[V461_WEAP_ANIM_SLOTS];
    const char *ammo_name = NULL, *clip_name = NULL;
    int id;

    if (!asset || !asset->data || asset->size < V461_WEAPDEF_SIZE)
        return 0;
    memset(anims, 0, sizeof(anims));

    for (i = 0; i < (unsigned)(sizeof(fields) / sizeof(fields[0])); ++i) {
        for (j = 0; j < fields[i][1]; ++j) {
            unsigned offset = fields[i][0] + 4u * j;
            unsigned kind = fields[i][2];
            uint32_t ref = weap_rd_u32(h + offset);
            const char *str = NULL;

            if (kind == W_SOUND_ARRAY) {
                if (ref == UINT32_MAX) {
                    const uint8_t *arr;
                    if (asset->size - pos < 31u * 4u) goto done_fields;
                    arr = asset->data + pos;
                    pos += 31u * 4u;
                    for (k = 0; k < 31u; ++k) {
                        uint32_t sr = weap_rd_u32(arr + 4u * k);
                        if (sr == UINT32_MAX) {
                            const void *nul = memchr(asset->data + pos, 0, asset->size - pos);
                            if (!nul) goto done_fields;
                            pos = (size_t)((const uint8_t *)nul - asset->data) + 1u;
                        }
                    }
                }
                continue;
            }
            if (kind == W_STRING || kind == W_SOUND) {
                if (ref == UINT32_MAX) {
                    const char *s = (const char *)(asset->data + pos);
                    const void *nul = memchr(s, 0, asset->size - pos);
                    if (!nul) goto done_fields;
                    str = s;
                    pos = (size_t)((const uint8_t *)nul - asset->data) + 1u;
                } else if (ref != 0u) {
                    str = weap_resolve_str(blocks, ref);
                }
                if (kind == W_STRING) {
                    if (offset == 0u) wname = str;
                    else if (offset >= V461_WEAP_OFF_ANIMS &&
                             offset < V461_WEAP_OFF_ANIMS + 4u * V461_WEAP_ANIM_SLOTS) {
                        anims[(offset - V461_WEAP_OFF_ANIMS) / 4u] = str;
                    } else if (offset == V461_WEAP_OFF_AMMO_NAME) ammo_name = str;
                    else if (offset == V461_WEAP_OFF_CLIP_NAME) clip_name = str;
                }
            } else {
                /* MODEL / EFFECT / MATERIAL / SOUND_LIST */
                if (ref >= UINT32_MAX - 1u) {
                    size_t m;
                    int found = 0;
                    if (blocks) {
                        for (m = 0; m < blocks->asset_alias_count; ++m) {
                            const codol_asset_alias_t *cand = blocks->asset_aliases + m;
                            if (cand->asset.data == asset->data + pos) {
                                if (cand->asset.size > asset->size - pos) goto done_fields;
                                pos += cand->asset.size;
                                found = 1;
                                break;
                            }
                        }
                    }
                    if (!found && (kind == W_MODEL || kind == W_MATERIAL)) {
                        unsigned atype = (kind == W_MODEL) ? 4u : 5u;
                        if (CODOL_MeasureAssetStream(atype, 461u, asset->data, asset->size, &pos))
                            found = 1;
                    }
                    if (!found)
                        goto done_fields;
                }
            }
        }
    }

done_fields:
    if (!wname || !wname[0])
        return 0;
    id = V461_NcsWeaponId(wname);
    if (id <= 0 || (unsigned)id >= V461_WEAP_MAX)
        return 1;
    if (g_weapons[id].valid)
        return 1;

    snprintf(g_weapons[id].name, sizeof(g_weapons[id].name), "%s", wname);
    g_weapons[id].raw = (uint8_t *)malloc(V461_WEAPDEF_SIZE);
    if (g_weapons[id].raw)
        memcpy(g_weapons[id].raw, h, V461_WEAPDEF_SIZE);
    if (ammo_name && ammo_name[0])
        snprintf(g_weapons[id].ammo_name, sizeof(g_weapons[id].ammo_name), "%s", ammo_name);
    if (clip_name && clip_name[0])
        snprintf(g_weapons[id].clip_name, sizeof(g_weapons[id].clip_name), "%s", clip_name);
    for (k = 1u; k < V461_WEAP_ANIM_SLOTS; ++k) {
        if (anims[k] && anims[k][0]) {
            size_t len = strlen(anims[k]) + 1u;
            g_weapons[id].anims[k] = (char *)malloc(len);
            if (g_weapons[id].anims[k])
                memcpy(g_weapons[id].anims[k], anims[k], len);
        }
    }
    g_weapons[id].valid = 1;
    ++g_weapon_count;
    return 1;
}

static void load_zone_weapons_file(const char *ff_path, const char *client_exe)
{
    codol_zone_t z;
    codol_load_blocks_t blocks;
    unsigned i, failed_asset = 0;
    int have_blocks = 0;
    memset(&z, 0, sizeof(z));
    memset(&blocks, 0, sizeof(blocks));
    if (!CODOL_OpenFastFile(&z, ff_path, client_exe))
        return;
    if (CODOL_ReplayZone(&z, &blocks, &failed_asset)) {
        have_blocks = 1;
    } else if (CODOL_BeginZoneReplay(&z, &blocks)) {
        have_blocks = 1;
        for (i = 0; i < z.asset_count; ++i) {
            if (CODOL_ReplayZoneAsset(&z, i, &blocks) != 1)
                break;
        }
    }
    for (i = 0; i < z.asset_count; ++i) {
        codol_asset_t a;
        if (!CODOL_ZoneAsset(&z, i, &a)) break;
        if (a.type == V461_ASSET_WEAPON)
            parse_weapon_from_zone(&a, have_blocks ? &blocks : NULL);
    }
    if (have_blocks) {
        size_t m;
        for (m = 0; m < blocks.asset_alias_count; ++m) {
            const codol_asset_alias_t *cand = blocks.asset_aliases + m;
            if (cand->asset.type == V461_ASSET_WEAPON)
                parse_weapon_from_zone(&cand->asset, &blocks);
        }
        CODOL_FreeLoadBlocks(&blocks);
    }
    CODOL_CloseZone(&z);
}

int V461_WeaponBuildFromPaths(const v461_ncs_paths_t *paths, const char *zone_type, const char *mapname)
{
    static const char *const znames[] = {
        "code_post_gfx_mp",
        "common_mp"
    };
    const char *cat = (zone_type && zone_type[0]) ? zone_type : "mp";
    char zpath[512], gt[128];
    unsigned i;
    int top, id, k;

    if (!paths || !paths->zone_dir)
        return 0;
    if (!V461_NcsBuild(paths, cat, mapname))
        return 0;

    clear_weapons();
    if (mapname && mapname[0]) {
        if (V461_ResolveZonePath(paths, mapname, 1, zpath, sizeof(zpath)))
            load_zone_weapons_file(zpath, paths->client_exe);
    }
    snprintf(gt, sizeof(gt), "common_gametype_%s", cat);
    if (V461_ResolveZonePath(paths, gt, 1, zpath, sizeof(zpath)))
        load_zone_weapons_file(zpath, paths->client_exe);
    for (i = 0; i < (unsigned)(sizeof(znames) / sizeof(znames[0])); ++i) {
        if (V461_ResolveZonePath(paths, znames[i], 0, zpath, sizeof(zpath)))
            load_zone_weapons_file(zpath, paths->client_exe);
    }

    top = V461_NcsWeaponTop();
    if ((unsigned)top >= V461_WEAP_MAX) top = (int)(V461_WEAP_MAX - 1u);
    for (id = 1; id <= top; ++id) {
        if (!g_weapons[id].valid) continue;
        g_weapons[id].ammo_key = -1;
        g_weapons[id].clip_key = -1;
        for (k = 1; k <= id && (g_weapons[id].ammo_key < 0 || g_weapons[id].clip_key < 0); ++k) {
            if (!g_weapons[k].valid) continue;
            if (g_weapons[id].ammo_key < 0 && g_weapons[id].ammo_name[0] &&
                strcmp(g_weapons[k].ammo_name, g_weapons[id].ammo_name) == 0)
                g_weapons[id].ammo_key = k;
            if (g_weapons[id].clip_key < 0 && g_weapons[id].clip_name[0] &&
                strcmp(g_weapons[k].clip_name, g_weapons[id].clip_name) == 0)
                g_weapons[id].clip_key = k;
        }
    }

    if (g_weapon_count > 0) {
        g_weapon_gen = V461_NcsGeneration();
        g_weapon_loaded = 1;
        return 1;
    }
    return 0;
}

int V461_WeaponIsLoaded(void)
{
    return g_weapon_loaded;
}

int V461_WeaponAnimSlot(const char *weapon, const char *clip)
{
    int id;
    unsigned s;
    if (!weapon || !clip || !weapon[0] || !clip[0])
        return -1;
    if (!V461_WeaponBuild())
        return -1;
    id = V461_NcsWeaponId(weapon);
    if (id <= 0 || (unsigned)id >= V461_WEAP_MAX || !g_weapons[id].valid)
        return -1;
    for (s = 1u; s < V461_WEAP_ANIM_SLOTS; ++s) {
        if (g_weapons[id].anims[s] && strcmp(g_weapons[id].anims[s], clip) == 0)
            return (int)s;
    }
    return -1;
}

int V461_WeaponKeys(unsigned id, int *ammo_key, int *clip_key)
{
    if (id == 0 || id >= V461_WEAP_MAX)
        return 0;
    if (!V461_WeaponBuild())
        return 0;
    if (!g_weapons[id].valid)
        return 0;
    if (ammo_key) *ammo_key = g_weapons[id].ammo_key;
    if (clip_key) *clip_key = g_weapons[id].clip_key;
    return 1;
}

const uint8_t *V461_WeaponRawHeader(unsigned id)
{
    if (id == 0 || id >= V461_WEAP_MAX)
        return NULL;
    if (!V461_WeaponBuild())
        return NULL;
    return g_weapons[id].valid ? g_weapons[id].raw : NULL;
}

/* Exact 3.19 -> QA 3.3.3.3 WeaponDef offset projection (inverse of pm319_defs.c g_runs319). */
const uint8_t *V461_WeaponQaProjection(const char *name)
{
    static const struct { unsigned short qa, shift; } runs[] = {
        {0x000, 0},   {0x038, 4},   {0x08c, 12},  {0x158, 28},  {0x16c, 36},  {0x238, 52},  {0x24c, 60},  {0x318, 76},
        {0x478, 268}, {0x4a4, 288}, {0x578, 308}, {0x6d8, 312}, {0x700, 316}, {0x70c, 317}, {0x713, 319}, {0x716, 320},
        {0x8c0, 324}, {0x8fc, 336}, {0xa6c, 344}, {0xb80, 348}, {0xc6c, 352}, {0xd20, 356}, {0xd43, 360}, {0xd84, 361},
        {0xd85, 362}, {0xd8c, 363}, {0xd9e, 364}, {0xda9, 365}, {0xdb2, 402}, {0xdb8, 408}, {0xe1c, 416}
    };
    int id;
    unsigned r, n = (unsigned)(sizeof(runs) / sizeof(runs[0]));

    if (!name || !name[0])
        return NULL;
    if (!V461_WeaponBuild())
        return NULL;
    id = V461_NcsWeaponId(name);
    if (id <= 0 || (unsigned)id >= V461_WEAP_MAX || !g_weapons[id].valid || !g_weapons[id].raw)
        return NULL;
    if (!g_weapons[id].qa_proj) {
        uint8_t *qa = (uint8_t *)calloc(1, V461_QA_WEAPDEF_SIZE);
        if (!qa)
            return NULL;
        for (r = 0; r < n; ++r) {
            unsigned start = runs[r].qa;
            unsigned stop = (r + 1u < n) ? runs[r + 1u].qa : V461_QA_WEAPDEF_SIZE;
            unsigned src = start + runs[r].shift;
            if (src + (stop - start) > V461_WEAPDEF_SIZE)
                stop = start + (V461_WEAPDEF_SIZE - src);
            memcpy(qa + start, g_weapons[id].raw + src, stop - start);
        }
        g_weapons[id].qa_proj = qa;
    }
    return g_weapons[id].qa_proj;
}
