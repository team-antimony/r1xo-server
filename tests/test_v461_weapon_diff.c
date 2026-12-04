/* Differential test: native v461_weapon vs r1-mod_weapon_keys319.tsv & r1-mod_weapon_anims319.tsv.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "v461_ncs.h"
#include "v461_weapon.h"
#include "codol_assets.h"
#include "codol_load_blocks.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern int CODOL_319ZoneWeaponRecord(const char *name, uint8_t *out, const char **strings);

static int test_keys(const char *path)
{
    FILE *f = fopen(path, "rb");
    char line[512];
    int checked = 0, errs = 0;
    if (!f) { printf("SKIP keys (missing %s)\n", path); return 0; }
    while (fgets(line, sizeof(line), f)) {
        char *p1 = strchr(line, '\t'), *p2, *p3, *p4;
        int id, o_ak, o_ck, n_ak = -99, n_ck = -99;
        if (!p1) continue;
        *p1++ = 0;
        p2 = strchr(p1, '\t'); if (!p2) continue; *p2++ = 0;
        p3 = strchr(p2, '\t'); if (!p3) continue; *p3++ = 0;
        p4 = strchr(p3, '\t'); if (p4) *p4 = 0;
        id = atoi(line);
        o_ak = atoi(p2);
        o_ck = atoi(p3);
        if (!V461_WeaponKeys((unsigned)id, &n_ak, &n_ck)) {
            if (errs < 10) printf("DIFF key [%d %s] missing in native\n", id, p1);
            ++errs;
            continue;
        }
        if (n_ak != o_ak || n_ck != o_ck) {
            if (errs < 10) printf("DIFF key [%d %s] oracle=(%d,%d) vs native=(%d,%d)\n", id, p1, o_ak, o_ck, n_ak, n_ck);
            ++errs;
        }
        ++checked;
    }
    fclose(f);
    printf("%s weapon_keys (%d checked, errs=%d)\n", errs ? "FAIL" : "PASS", checked, errs);
    return errs ? 1 : 0;
}

typedef struct {
    char weap[64];
    char clip[64];
    int  min_slot;
} anim_expect_t;

static int test_anims(const char *path)
{
    FILE *f = fopen(path, "rb");
    char line[512];
    int cap = 32768, n = 0, i, errs = 0;
    anim_expect_t *ex;
    if (!f) { printf("SKIP anims (missing %s)\n", path); return 0; }
    ex = (anim_expect_t *)calloc((size_t)cap, sizeof(*ex));
    while (fgets(line, sizeof(line), f)) {
        char *s = strchr(line, '\t'), *c, *e;
        int slot, found = -1;
        if (!s) continue;
        *s++ = 0;
        c = strchr(s, '\t'); if (!c) continue;
        *c++ = 0;
        e = strpbrk(c, "\r\n"); if (e) *e = 0;
        slot = atoi(s);
        if (slot <= 0 || !c[0]) continue;
        for (i = n - 1; i >= 0 && strcmp(ex[i].weap, line) == 0; --i) {
            if (strcmp(ex[i].clip, c) == 0) { found = i; break; }
        }
        if (found >= 0) {
            if (slot < ex[found].min_slot) ex[found].min_slot = slot;
        } else {
            if (n == cap) { cap *= 2; ex = (anim_expect_t *)realloc(ex, (size_t)cap * sizeof(*ex)); }
            snprintf(ex[n].weap, sizeof(ex[n].weap), "%.*s", (int)sizeof(ex[n].weap) - 1, line);
            snprintf(ex[n].clip, sizeof(ex[n].clip), "%.*s", (int)sizeof(ex[n].clip) - 1, c);
            ex[n].min_slot = slot;
            ++n;
        }
    }
    fclose(f);
    for (i = 0; i < n; ++i) {
        int got = V461_WeaponAnimSlot(ex[i].weap, ex[i].clip);
        if (got != ex[i].min_slot) {
            if (errs < 10) printf("DIFF anim [%s '%s'] oracle=%d vs native=%d\n", ex[i].weap, ex[i].clip, ex[i].min_slot, got);
            ++errs;
        }
    }
    free(ex);
    printf("%s weapon_anims (%d pairs checked, errs=%d)\n", errs ? "FAIL" : "PASS", n, errs);
    return errs ? 1 : 0;
}

static int is_ptr_field(unsigned off)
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
    for (i = 0; i < (unsigned)(sizeof(fields) / sizeof(fields[0])); ++i) {
        if (off >= fields[i][0] && off < fields[i][0] + 4u * fields[i][1] && !((off - fields[i][0]) & 3u))
            return 1;
    }
    return 0;
}

static int is_runtime_or_strid(unsigned off)
{
    /* script string ids + runtime-computed ammo/clip/alt weapon indices */
    if ((off >= 60u && off < 124u) || (off >= 868u && off < 1028u) ||
        (off >= 1092u && off < 1124u) || (off >= 1252u && off < 1264u) ||
        (off >= 1284u && off < 1296u) || (off >= 1380u && off < 1384u))
        return 1;
    if (off == 2028u || off == 2036u || off == 2052u || off == 2996u || off == 3720u ||
        (off >= 3892u && off < 3904u))
        return 1;
    return 0;
}

static int test_raw_weapdefs(const char *path)
{
    FILE *f = fopen(path, "rb");
    char magic[4];
    uint32_t count = 0, i;
    int checked = 0, errs = 0;
    uint8_t *buf;
    if (!f) { printf("SKIP raw_weapdefs (missing %s)\n", path); return 0; }
    if (fread(magic, 1, 4, f) != 4 || memcmp(magic, "R1WR", 4) != 0 ||
        fread(&count, 4, 1, f) != 1 || count == 0 || count > 8192) {
        fclose(f);
        printf("FAIL raw_weapdefs: bad header\n");
        return 1;
    }
    buf = (uint8_t *)malloc(V461_WEAPDEF_SIZE);
    for (i = 0; i < count; ++i) {
        char wname[64];
        int wid;
        const uint8_t *nat;
        unsigned off;
        if (fread(wname, 1, 64, f) != 64 || fread(buf, 1, V461_WEAPDEF_SIZE, f) != V461_WEAPDEF_SIZE)
            break;
        wname[63] = 0;
        wid = V461_NcsWeaponId(wname);
        if (wid <= 0) continue;
        nat = V461_WeaponRawHeader((unsigned)wid);
        if (!nat) {
            if (errs < 10) printf("DIFF raw [%d %s] missing in native\n", wid, wname);
            ++errs;
            continue;
        }
        for (off = 0; off + 4u <= V461_WEAPDEF_SIZE; off += 4u) {
            if (is_ptr_field(off) || is_runtime_or_strid(off))
                continue;
            if (memcmp(nat + off, buf + off, 4u) != 0) {
                uint32_t nv, ov;
                memcpy(&nv, nat + off, 4);
                memcpy(&ov, buf + off, 4);
                if (errs < 10)
                    printf("DIFF raw [%d %s +0x%x] oracle=0x%08x vs native=0x%08x\n",
                           wid, wname, off, ov, nv);
                ++errs;
                break;
            }
        }
        ++checked;
    }
    free(buf);
    fclose(f);
    printf("%s raw_weapdefs (%d checked, errs=%d)\n", errs ? "FAIL" : "PASS", checked, errs);
    return errs ? 1 : 0;
}

int main(void)
{
    const char *exe = "D:/CODOL_v3.19.26.22/codoMP_client_shipRetail.exe";
    v461_ncs_paths_t p;
    int errs = 0;

    p.zone_dir      = "D:/r1xo-dev/r1xo-server/server/data/cache/zones";
    p.map_zone_dirs = "D:/r1xo-dev/r1xo-server/server/data/cache/zones;d:/r1-server-319/data/cache/zones;D:/r1-mod/private/zones319_ifs";
    p.usermap_dirs  = "D:/CODOL_v3.19.26.22/usermaps";
    p.client_exe    = (char *)exe;

    if (!V461_WeaponBuildFromPaths(&p, "mp", "mp_nuked")) {
        printf("FAIL: V461_WeaponBuildFromPaths(mp, mp_nuked)\n");
        return 1;
    }
    printf("PASS native V461_WeaponBuildFromPaths(mp, mp_nuked): %u weapons\n", V461_NcsWeaponTop());

    errs += test_keys("D:/CODOL_v3.19.26.22/r1-mod_weapon_keys319.tsv");
    errs += test_anims("D:/CODOL_v3.19.26.22/r1-mod_weapon_anims319.tsv");
    errs += test_raw_weapdefs("D:/CODOL_v3.19.26.22/r1-mod_weapdefs319_raw.bin");

    if (!V461_WeaponBuildFromPaths(&p, "zm", "zm_asylum_sh") || !V461_WeaponIsLoaded()) {
        printf("FAIL: V461_WeaponBuildFromPaths(zm, zm_asylum_sh)\n");
        return 1;
    }
    printf("PASS native V461_WeaponBuildFromPaths(zm, zm_asylum_sh): %u weapons\n", V461_NcsWeaponTop());
    return errs ? 1 : 0;
}
