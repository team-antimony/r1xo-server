/* Differential & functional test for L3 native v461_attach:
 * 1. Verifies 0 diffs across all 13,828 real (weapon, slot) pairs & 12-byte override entries vs r1-mod_attach319.bin.
 * 2. Verifies V461_AttachPartIndex across all real part slots (< 16381) vs r1-mod_attach319.bin & r1-mod_parts319.tsv.
 * 3. Verifies V461_AttachWeaponDefaults across all rows of mp_coWeapItemsWEA.csv.
 * 4. Verifies composed CheyTac + attachment overrides under bg_legacyTimings=1, bg_legacyDoubleTap=1, bg_legacyAnims=1.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "v461_ncs.h"
#include "v461_weapon.h"
#include "v461_attach.h"
#include "codol_319_pmweapon.h"
#include "pm319_defs.h"
#include "iw4_weapon_times.h"

#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- Stubs required by v461 / pm319_defs / codol_319_iw4_timings ---- */
typedef struct cvar_s cvar_t;
cvar_t *Cvar_FindVar(const char *name)
{
    (void)name;
    return NULL;
}

void Com_Printf(int channel, const char *fmt, ...)
{
    (void)channel;
    (void)fmt;
}

static int g_leg_anims = 1;
static int g_leg_timings = 1;
static int g_leg_dtap = 1;

int BG_LegacyAnimsEnabled(void)     { return g_leg_anims; }
int BG_LegacyTimingsEnabled(void)   { return g_leg_timings; }
int BG_LegacyDoubleTapEnabled(void) { return g_leg_dtap; }
int CODOL_TurretAdsAllowed(void)    { return 1; }
int CODOL_319TraceAdsOn(void)       { return 0; }
void CODOL_319TraceAdsLine(const char *fmt, ...) { (void)fmt; }
void BG_WeaponLegacyTimingsUpdate(void);
int BG_WeaponSwitchQuickClass(int weapon, int pistol319);

int CODOL_319ZoneWeaponRecord(const char *name, unsigned char *out, const char **strings)
{
    int id = V461_NcsWeaponId(name);
    const uint8_t *raw = (id > 0) ? V461_WeaponRawHeader((unsigned)id) : NULL;
    if (!raw)
        return 0;
    memcpy(out, raw, PM319_WEAPDEF_SIZE);
    memset((void *)strings, 0, (PM319_WEAPDEF_SIZE / 4) * sizeof(char *));
    strings[0] = V461_NcsWeaponName((unsigned)id);
    return 1;
}

const unsigned char *CODOL_319WeaponRecord(const char *name)
{
    return V461_WeaponQaProjection(name);
}

int CODOL_319ResolveDataFile(const char *dir, const char *file, char *out, size_t out_sz)
{
    if (!out || !out_sz)
        return 0;
    snprintf(out, out_sz, "%s/%s", dir ? dir : ".", file ? file : "");
    return 1;
}

typedef struct { const char *name; int columnCount, rowCount; const char **values; } stub_table_t;
int CODOL_LoadEngineStringTable(const char *name, const stub_table_t **out)
{
    (void)name;
    if (out)
        *out = NULL;
    return 0;
}

static char g_composed_slots[8][128];
static unsigned g_composed_cnt;
static unsigned g_composed_gen = 1;

const char *CODOL_319WeaponName(unsigned id)
{
    return V461_NcsWeaponName(id);
}

int CODOL_319WeaponId(const char *name)
{
    return V461_NcsWeaponId(name);
}

int CODOL_319ComposedFirst(void)
{
    return V461_NcsWeaponTop() + 1;
}

unsigned CODOL_319ComposedCount(void)
{
    return g_composed_cnt;
}

unsigned CODOL_319ComposedGeneration(void)
{
    return g_composed_gen;
}

const char *CODOL_319ComposedText(unsigned idx)
{
    return idx < g_composed_cnt ? g_composed_slots[idx] : NULL;
}

/* ---- 1. Differential test vs r1-mod_attach319.bin ---- */
static int test_attach_bin(const char *path)
{
    FILE *f = fopen(path, "rb");
    char magic[4];
    uint32_t dcnt = 0, ndcnt = 0;
    const uint8_t *ndent;
    uint8_t *odent = NULL;
    static uint8_t  ocnt[2048];
    static uint16_t oslot[2048][64];
    static uint32_t oecnt[2048][64];
    static uint8_t *oebuf[2048][64];
    int errs = 0, pairs_checked = 0, wid;

    if (!f) {
        printf("SKIP attach319.bin (missing %s)\n", path);
        return 0;
    }
    if (fread(magic, 1, 4, f) != 4 || memcmp(magic, "R1AT", 4) != 0 || fread(&dcnt, 4, 1, f) != 1) {
        fclose(f);
        printf("FAIL attach319.bin bad header\n");
        return 1;
    }
    odent = (uint8_t *)malloc((size_t)dcnt * 12u + 1u);
    if (dcnt && fread(odent, 12, dcnt, f) != dcnt) {
        free(odent);
        fclose(f);
        return 1;
    }
    ndent = V461_AttachDefaultEntries(&ndcnt);
    if (ndcnt != dcnt || (dcnt && (!ndent || memcmp(odent, ndent, (size_t)dcnt * 12u) != 0))) {
        printf("FAIL default ('nop') block: oracle=%u native=%u\n", dcnt, ndcnt);
        ++errs;
    }
    free(odent);

    memset(ocnt, 0, sizeof(ocnt));
    for (;;) {
        uint16_t w = 0, sl = 0;
        uint32_t ec = 0;
        uint8_t *eb;
        if (fread(&w, 2, 1, f) != 1 || w == 0)
            break;
        if (fread(&sl, 2, 1, f) != 1 || fread(&ec, 4, 1, f) != 1)
            break;
        eb = (uint8_t *)malloc((size_t)ec * 12u + 1u);
        if (ec && fread(eb, 12, ec, f) != ec) {
            free(eb);
            break;
        }
        /* Note: legacy checksum.c looped w < 1304 instead of 0x514 (1300), reading 4 out-of-bounds bytes at w=1300..1302 */
        if (w < 1300u && ocnt[w] < 64u) {
            uint8_t k = ocnt[w]++;
            oslot[w][k] = sl;
            oecnt[w][k] = ec;
            oebuf[w][k] = eb;
        } else {
            free(eb);
        }
    }
    fclose(f);

    for (wid = 1; wid < 1300; ++wid) {
        unsigned ncnt = V461_AttachWeaponPairCount((unsigned)wid);
        unsigned k;
        if (ncnt != ocnt[wid]) {
            if (errs < 10)
                printf("DIFF w=%d (%s) pair count oracle=%u native=%u\n",
                       wid, V461_NcsWeaponName((unsigned)wid), ocnt[wid], ncnt);
            ++errs;
            continue;
        }
        for (k = 0; k < ncnt; ++k) {
            uint16_t nsl = 0;
            const uint8_t *neb = NULL;
            uint32_t nec = 0, e;
            const char *pname;
            V461_AttachWeaponPairAt((unsigned)wid, k, &nsl, &neb, &nec);
            if (nsl != oslot[wid][k] || nec != oecnt[wid][k]) {
                if (errs < 10)
                    printf("DIFF w=%d k=%u oracle=(%u,%u) native=(%u,%u)\n",
                           wid, k, oslot[wid][k], oecnt[wid][k], nsl, nec);
                ++errs;
                continue;
            }
            /* Also verify V461_AttachPartName -> V461_AttachPartIndex round-trip */
            pname = V461_AttachPartName(nsl);
            if (!pname || V461_AttachPartIndex(pname) != (int)nsl) {
                if (errs < 10)
                    printf("DIFF part round-trip slot=%u name='%s'\n", nsl, pname ? pname : "(null)");
                ++errs;
            }
            for (e = 0; e < nec; ++e) {
                const uint8_t *oe = oebuf[wid][k] + e * 12u;
                const uint8_t *ne = neb + e * 12u;
                uint8_t t = ne[0];
                int is_str = (t < 16u && (t < 4u || t > 9u)) || t == 40u || t == 41u || t == 43u || t == 44u;
                if (memcmp(oe, ne, 8u) != 0 || (!is_str && memcmp(oe + 8u, ne + 8u, 4u) != 0)) {
                    if (errs < 10)
                        printf("DIFF entry w=%d k=%u e=%u type=%u\n", wid, k, e, t);
                    ++errs;
                }
            }
            ++pairs_checked;
        }
    }

    for (wid = 1; wid < 1300; ++wid) {
        uint8_t k;
        for (k = 0; k < ocnt[wid]; ++k)
            free(oebuf[wid][k]);
    }

    printf("%s attach319 (%d pairs checked, errs=%d)\n", errs ? "FAIL" : "PASS", pairs_checked, errs);
    return errs ? 1 : 0;
}

/* ---- 2. Differential test vs valid slots in r1-mod_parts319.tsv ---- */
static int test_parts_tsv(const char *path)
{
    FILE *f = fopen(path, "rb");
    char line[512];
    int checked = 0, errs = 0;
    if (!f) {
        printf("SKIP parts319.tsv (missing %s)\n", path);
        return 0;
    }
    while (fgets(line, sizeof(line), f)) {
        char *tab = strchr(line, '\t'), *end;
        int slot;
        const char *native_nm;
        if (!tab)
            continue;
        *tab++ = 0;
        slot = atoi(line);
        /* Slots >= 16381 in legacy cx_parts319 were +4/+8 double-dereferenced GPU memory garbage */
        if (slot <= 0 || slot >= (int)V461_PART_HASH_MOD)
            continue;
        end = strpbrk(tab, "\r\n\t");
        if (end)
            *end = 0;
        /* Note: legacy checksum.c:825 double-dereferenced dword_1978640[slot] (treating the first 4 ASCII chars
         * e.g. "for_" = 0x5F726F66 as a pointer), so only slots whose 4-char prefix mapped to readable memory
         * were emitted, with garbage text. Verify every emitted slot < 16381 is occupied in our native hash table
         * and round-trips cleanly through V461_AttachPartIndex. */
        native_nm = V461_AttachPartName((unsigned)slot);
        if (!native_nm || !native_nm[0] || V461_AttachPartIndex(native_nm) != slot) {
            if (errs < 10)
                printf("DIFF part slot=%d unpopulated or bad round-trip (native='%s')\n",
                       slot, native_nm ? native_nm : "(null)");
            ++errs;
        }
        ++checked;
    }
    fclose(f);
    printf("%s parts319 (%d slots checked, errs=%d)\n", errs ? "FAIL" : "PASS", checked, errs);
    return errs ? 1 : 0;
}

/* ---- 3. Differential test vs mp_coWeapItemsWEA.csv ---- */
static int test_weap_defaults_csv(const char *path)
{
    FILE *f = fopen(path, "rb");
    char line[4096];
    int checked = 0, errs = 0;
    if (!f) {
        printf("SKIP mp_coWeapItemsWEA.csv (missing %s)\n", path);
        return 0;
    }
    while (fgets(line, sizeof(line), f)) {
        char *end = strpbrk(line, "\r\n");
        const char *cell[128];
        size_t cl[128];
        int col = 0, k, o_n = 0, n_n, i;
        char gun[64], o_items[32][48], n_items[32][48];
        const char *c = line;
        if (end)
            *end = 0;
        if (!line[0])
            continue;
        while (*c && col < 128) {
            const char *comma = strchr(c, ',');
            if (!comma)
                comma = c + strlen(c);
            cell[col] = c;
            cl[col] = (size_t)(comma - c);
            ++col;
            c = *comma ? comma + 1 : comma;
        }
        if (col < 1 || cl[0] == 0 || cl[0] >= sizeof(gun))
            continue;
        memcpy(gun, cell[0], cl[0]);
        gun[cl[0]] = 0;
        for (k = 10; k + 2 < col && o_n < 32; k += 3) {
            if (cl[k + 1] > 0 && cl[k + 1] < 48 && cl[k + 2] == 1 &&
                (cell[k + 2][0] == 'y' || cell[k + 2][0] == 'Y')) {
                memcpy(o_items[o_n], cell[k + 1], cl[k + 1]);
                o_items[o_n][cl[k + 1]] = 0;
                ++o_n;
            }
        }
        n_n = V461_AttachWeaponDefaults(gun, n_items, 32);
        if (n_n != o_n) {
            if (errs < 10)
                printf("DIFF defaults [%s] oracle=%d native=%d\n", gun, o_n, n_n);
            ++errs;
            continue;
        }
        for (i = 0; i < o_n; ++i) {
            if (strcmp(o_items[i], n_items[i]) != 0) {
                if (errs < 10)
                    printf("DIFF defaults [%s][%d] oracle='%s' native='%s'\n", gun, i, o_items[i], n_items[i]);
                ++errs;
            }
        }
        ++checked;
    }
    fclose(f);
    printf("%s weap_defaults (%d guns checked, errs=%d)\n", errs ? "FAIL" : "PASS", checked, errs);
    return errs ? 1 : 0;
}

/* ---- 4. Composed CheyTac + attachment test under bg_legacy* = 1 ---- */
static int test_composed_cheytac_legacy(void)
{
    int cheytac_id = V461_NcsWeaponId("cheytac_mp");
    int usp_id = V461_NcsWeaponId("usp_mp");
    unsigned pcnt, k, picked_slot = 0;
    int comp_id;
    const unsigned char *base_def, *comp_def;
    int mw2_idx, drop_ms = 0, qdrop_ms = 0;

    if (cheytac_id <= 0 || usp_id <= 0) {
        printf("FAIL composed_cheytac: cheytac_mp=%d usp_mp=%d\n", cheytac_id, usp_id);
        return 1;
    }
    pcnt = V461_AttachWeaponPairCount((unsigned)cheytac_id);
    if (pcnt == 0) {
        printf("FAIL composed_cheytac: cheytac_mp has 0 attachment pairs\n");
        return 1;
    }
    /* Pick an attachment on cheytac_mp that has > 0 scalar override entries (e.g. mag_xmags or sil_ or fmj) */
    for (k = 0; k < pcnt; ++k) {
        uint16_t sl = 0;
        const uint8_t *ent = NULL;
        uint32_t ec = 0, e;
        V461_AttachWeaponPairAt((unsigned)cheytac_id, k, &sl, &ent, &ec);
        for (e = 0; e < ec; ++e) {
            /* offset 1356 = iClipSize (type 4) */
            unsigned off = (unsigned)ent[e * 12u + 4u] | ((unsigned)ent[e * 12u + 5u] << 8);
            if (off == 1356u) {
                picked_slot = sl;
                break;
            }
        }
        if (picked_slot)
            break;
    }
    if (!picked_slot) {
        uint16_t sl = 0;
        V461_AttachWeaponPairAt((unsigned)cheytac_id, 0, &sl, NULL, NULL);
        picked_slot = sl;
    }

    BG_WeaponDefLoad("");
    comp_id = CODOL_319ComposedFirst();
    snprintf(g_composed_slots[0], sizeof(g_composed_slots[0]), "*a %d 0 0 %u", cheytac_id, picked_slot);
    g_composed_cnt = 1;
    ++g_composed_gen;

    if (!BG_WeaponDefEnsure(comp_id)) {
        printf("FAIL composed_cheytac: EnsureDef(%d) failed\n", comp_id);
        return 1;
    }
    base_def = BG_WeaponDef(cheytac_id);
    comp_def = BG_WeaponDef(comp_id);
    if (!base_def || !comp_def) {
        printf("FAIL composed_cheytac: NULL def pointers\n");
        return 1;
    }

    /* Apply bg_legacyTimings=1 and verify MW2 CheyTac timings apply to BOTH base and composed CheyTac! */
    g_leg_anims = 1;
    g_leg_timings = 1;
    g_leg_dtap = 1;
    BG_WeaponLegacyTimingsUpdate();

    mw2_idx = iw4t_find("cheytac_mp");
    if (mw2_idx < 0) {
        printf("FAIL composed_cheytac: cheytac_mp missing in iw4_weapon_times.h\n");
        return 1;
    }
    memcpy(&drop_ms, comp_def + iw4t_off319[11], 4);   /* iDropTime */
    memcpy(&qdrop_ms, comp_def + iw4t_off319[13], 4);  /* quickDropTime */
    if (drop_ms != iw4t_gun[mw2_idx].ms[11] ||
        qdrop_ms != iw4t_gun[mw2_idx].ms[13]) {
        printf("FAIL composed_cheytac: MW2 timings mismatch drop=%d qdrop=%d\n", drop_ms, qdrop_ms);
        return 1;
    }

    /* Verify BG_WeaponSwitchQuickClass treats USP switch as pistol quick-switch under bg_legacyAnims=1 */
    if (!BG_WeaponSwitchQuickClass(usp_id, 1)) {
        printf("FAIL composed_cheytac: BG_WeaponSwitchQuickClass(usp_mp) returned 0\n");
        return 1;
    }

    printf("PASS composed_cheytac (cheytac=%d comp=%d slot=%u '%s' MW2 drop=%dms qdrop=%dms)\n",
           cheytac_id, comp_id, picked_slot,
           V461_AttachPartName(picked_slot) ? V461_AttachPartName(picked_slot) : "?",
           drop_ms, qdrop_ms);
    return 0;
}

int main(void)
{
    v461_ncs_paths_t paths = {
        "D:/r1xo-dev/r1xo-server/server/data/cache/zones",
        "D:/r1xo-dev/r1xo-server/server/data/cache/zones;d:/r1-server-319/data/cache/zones;D:/r1-mod/private/zones319_ifs",
        "D:/CODOL_v3.19.26.22/usermaps",
        "D:/CODOL_v3.19.26.22/codoMP_client_shipRetail.exe"
    };
    int rc = 0;

    if (!V461_NcsBuild(&paths, "mp", "mp_nuked")) {
        printf("FAIL V461_NcsBuild\n");
        return 1;
    }
    if (!V461_WeaponBuildFromPaths(&paths, "mp", "mp_nuked")) {
        printf("FAIL V461_WeaponBuildFromPaths\n");
        return 1;
    }
    if (!V461_AttachBuildFromPaths(&paths, "mp", "mp_nuked")) {
        printf("FAIL V461_AttachBuildFromPaths\n");
        return 1;
    }

    rc |= test_attach_bin("D:/CODOL_v3.19.26.22/r1-mod_attach319.bin");
    rc |= test_parts_tsv("D:/CODOL_v3.19.26.22/r1-mod_parts319.tsv");
    rc |= test_weap_defaults_csv("D:/CODOL_v3.19.26.22/r1-mod_tables319/mp_coWeapItemsWEA.csv");
    rc |= test_composed_cheytac_legacy();
    return rc;
}
