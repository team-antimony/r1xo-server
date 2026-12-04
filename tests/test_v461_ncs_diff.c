/* Differential test: native v461_ncs vs dumped r1-mod_ncs319_<map>.tsv and r1-mod_cstypes319.bin.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "v461_ncs.h"
#include "codol_assets.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    int  idx;
    char cat[32];
    char str[256];
    char src[128];
} oracle_row_t;

static int load_oracle_tsv(const char *path, oracle_row_t **out_rows, int *out_n)
{
    FILE *f = fopen(path, "rb");
    char line[1024];
    int n = 0, cap = 8192;
    oracle_row_t *rows;
    if (!f) return 0;
    rows = (oracle_row_t *)calloc((size_t)cap, sizeof(*rows));
    while (fgets(line, sizeof(line), f)) {
        char *p1 = strchr(line, '\t');
        char *p2, *p3, *e;
        if (!p1) continue;
        *p1++ = 0;
        p2 = strchr(p1, '\t');
        if (!p2) continue;
        *p2++ = 0;
        p3 = strchr(p2, '\t');
        if (p3) {
            *p3++ = 0;
            e = strpbrk(p3, "\r\n");
            if (e) *e = 0;
        } else {
            e = strpbrk(p2, "\r\n");
            if (e) *e = 0;
        }
        if (n == cap) {
            cap *= 2;
            rows = (oracle_row_t *)realloc(rows, (size_t)cap * sizeof(*rows));
        }
        rows[n].idx = atoi(line);
        snprintf(rows[n].cat, sizeof(rows[n].cat), "%s", p1);
        snprintf(rows[n].str, sizeof(rows[n].str), "%s", p2);
        snprintf(rows[n].src, sizeof(rows[n].src), "%s", p3 ? p3 : "");
        ++n;
    }
    fclose(f);
    *out_rows = rows;
    *out_n = n;
    return 1;
}

static int compare_map(const v461_ncs_paths_t *paths, const char *zone_type, const char *mapname,
                       const char *tsv_path, const char *cstypes_path)
{
    oracle_row_t *orows = NULL;
    int on = 0, i, errs = 0;
    int orac_wep_top = 0;
    static const char *const check_cats[] = { "mdl", "mat", "veh", "vfx", "shk", "mnu", "tag", "wep", "ani" };
    unsigned c;

    if (!load_oracle_tsv(tsv_path, &orows, &on)) {
        printf("SKIP %s (missing oracle %s)\n", mapname, tsv_path);
        return 0;
    }
    if (!V461_NcsBuild(paths, zone_type, mapname)) {
        printf("FAIL %s: V461_NcsBuild failed\n", mapname);
        free(orows);
        return 1;
    }

    for (c = 0; c < (unsigned)(sizeof(check_cats) / sizeof(check_cats[0])); ++c) {
        const char *cname = check_cats[c];
        unsigned cid = 0;
        int nat_n, orac_n = 0;
        const v461_ncs_layout_t *lay;
        while (cid < V461_NCS_CAT_COUNT && strcmp(V461_NcsLayout(cid)->name, cname) != 0)
            ++cid;
        lay = V461_NcsLayout(cid);
        nat_n = V461_NcsCategoryCount(cid);
        for (i = 0; i < on; ++i) {
            if (strcmp(orows[i].cat, cname) != 0) continue;
            if (strcmp(cname, "wep") == 0 && orows[i].idx > 0) {
                int wslot = orows[i].idx - (int)lay->base;
                if (wslot > orac_wep_top) orac_wep_top = wslot;
            }
            if (orac_n < nat_n) {
                int ncs_idx = 0;
                const char *nstr = V461_NcsCategoryString(cid, (unsigned)orac_n, &ncs_idx);
                if (!nstr || strcmp(nstr, orows[i].str) != 0 || ncs_idx != orows[i].idx) {
                    if (errs < 10) {
                        printf("DIFF [%s %s #%d] oracle=(%d '%s' src=%s) vs native=(%d '%s')\n",
                               mapname, cname, orac_n, orows[i].idx, orows[i].str, orows[i].src,
                               ncs_idx, nstr ? nstr : "(null)");
                    }
                    ++errs;
                }
            }
            ++orac_n;
        }
        if (nat_n != orac_n) {
            printf("DIFF [%s %s] count oracle=%d vs native=%d\n", mapname, cname, orac_n, nat_n);
            ++errs;
        }
    }

    if (V461_NcsWeaponTop() != orac_wep_top) {
        printf("DIFF [%s] weapon_top oracle=%d vs native=%d\n", mapname, orac_wep_top, V461_NcsWeaponTop());
        ++errs;
    }

    if (cstypes_path) {
        FILE *cf = fopen(cstypes_path, "rb");
        if (cf) {
            uint8_t obin[V461_CS_COUNT];
            const uint8_t *nbin = V461_NcsTypes();
            if (fread(obin, 1, sizeof(obin), cf) == sizeof(obin) && nbin) {
                for (i = 0; i < (int)V461_CS_COUNT; ++i) {
                    if (obin[i] != nbin[i]) {
                        if (errs < 20)
                            printf("DIFF [%s cstypes[%d]] oracle=%u vs native=%u\n", mapname, i, obin[i], nbin[i]);
                        ++errs;
                    }
                }
            }
            fclose(cf);
        }
    }

    printf("%s %-18s (wep_top=%d, errs=%d)\n", errs ? "FAIL" : "PASS", mapname, V461_NcsWeaponTop(), errs);
    free(orows);
    return errs ? 1 : 0;
}

int main(void)
{
    v461_ncs_paths_t p;
    int errs = 0;
    p.zone_dir      = "D:/r1xo-dev/r1xo-server/server/data/cache/zones";
    p.map_zone_dirs = "D:/r1xo-dev/r1xo-server/server/data/cache/zones;d:/r1-server-319/data/cache/zones;D:/r1-mod/private/zones319_ifs";
    p.usermap_dirs  = "D:/CODOL_v3.19.26.22/usermaps";
    p.client_exe    = "D:/CODOL_v3.19.26.22/codoMP_client_shipRetail.exe";

    /* Native v461 smoke checks for MP + ZM even when optional client TSV dumps are absent */
    if (!V461_NcsBuild(&p, "mp", "mp_nuked") || V461_NcsWeaponTop() < 10) {
        printf("FAIL native V461_NcsBuild(mp, mp_nuked) weapons=%u\n", V461_NcsWeaponTop());
        return 1;
    }
    printf("PASS native V461_NcsBuild(mp, mp_nuked): %u weapons\n", V461_NcsWeaponTop());
    if (!V461_NcsBuild(&p, "zm", "zm_asylum_sh") || V461_NcsWeaponTop() < 10) {
        printf("FAIL native V461_NcsBuild(zm, zm_asylum_sh) weapons=%u\n", V461_NcsWeaponTop());
        return 1;
    }
    printf("PASS native V461_NcsBuild(zm, zm_asylum_sh): %u weapons\n", V461_NcsWeaponTop());

    errs += compare_map(&p, "mp", "mp_nuked",        "D:/CODOL_v3.19.26.22/r1-mod_ncs319_mp_nuked.tsv", NULL);
    errs += compare_map(&p, "mp", "mp_nightshift_sh","D:/CODOL_v3.19.26.22/r1-mod_ncs319_mp_nightshift_sh.tsv", NULL);
    errs += compare_map(&p, "mp", "mp_ambush_sh",    "D:/CODOL_v3.19.26.22/r1-mod_ncs319_mp_ambush_sh.tsv", NULL);
    errs += compare_map(&p, "mp", "mp_overgrown",    "D:/CODOL_v3.19.26.22/r1-mod_ncs319_mp_overgrown.tsv", NULL);
    errs += compare_map(&p, "mp", "mp_killhouse_sh", "D:/CODOL_v3.19.26.22/r1-mod_ncs319_mp_killhouse_sh.tsv", NULL);
    errs += compare_map(&p, "mp", "mp_citystreets",  "D:/CODOL_v3.19.26.22/r1-mod_ncs319_mp_citystreets.tsv", NULL);
    errs += compare_map(&p, "mp", "mp_brony",        "D:/CODOL_v3.19.26.22/r1-mod_ncs319_mp_brony.tsv", NULL);
    errs += compare_map(&p, "zm", "zm_asylum_sh",    "D:/CODOL_v3.19.26.22/r1-mod_ncs319_zm_asylum_sh.tsv",
                        "D:/CODOL_v3.19.26.22/r1-mod_cstypes319.bin");
    errs += compare_map(&p, "zm", "zm_factory_sh",   "d:/r1-server-319/data/zm/category-tables/zm_factory_sh/r1-mod_ncs319.tsv", NULL);
    errs += compare_map(&p, "zm", "zm_prototype_sh", "d:/r1-server-319/data/zm/category-tables/zm_prototype_sh/r1-mod_ncs319.tsv", NULL);
    errs += compare_map(&p, "zm", "zm_sumpf_sh",     "d:/r1-server-319/data/zm/category-tables/zm_sumpf_sh/r1-mod_ncs319.tsv", NULL);

    return errs ? 1 : 0;
}
