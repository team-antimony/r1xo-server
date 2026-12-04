/* Offline check of codol_319_iw4_timings.c on the client's real 3.19 records (r1-mod_weapdefs319_raw.bin):
 * mode 1 writes MW2's times into MW2 guns only (skins and an attachment build included), mode 0 gives every record
 * back byte for byte. Build (msys mingw32):
 *   gcc -m32 -std=gnu11 -Isrc -Isrc/codol/r319 -Isrc/codol/snapshot -DTEST_IW4T tests/test_codol_319_iw4_timings.c
 *       src/codol/r319/codol_319_iw4_timings.c -o build/test_iw4t.exe
 *   build/test_iw4t.exe D:/CODOL_v3.19.26.22/r1-mod_weapdefs319_raw.bin */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include "iw4_weapon_times.h"
#include "v461_ncs.h"
#include "v461_weapon.h"

int CODOL_319ZoneWeaponRecord(const char *name, uint8_t *out, const char **strings)
{
    (void)name; (void)out; (void)strings;
    return 0;
}
typedef struct cvar_s cvar_t;
cvar_t *Cvar_FindVar(const char *name) { (void)name; return NULL; }

#define N 2048
#define SIZE 4124
#define FIRST 1224
int r319_dword_1988B50[N];
unsigned char *BG_WeaponDefMut(int id)
{
    return id >= 0 && id < N ? (unsigned char *)(size_t)r319_dword_1988B50[id] : NULL;
}
static char names[N][64];
static unsigned char *orig[N];
static int mode;
static const char *composed[4] = {"*a 0 0 0 9321", ""};   /* base filled in main */
static char composed0[64];

const char *CODOL_319WeaponName(unsigned id) { return id < N && names[id][0] ? names[id] : NULL; }
unsigned CODOL_319ComposedFirst(void) { return FIRST; }
unsigned CODOL_319ComposedCount(void) { return 2; }
const char *CODOL_319ComposedText(unsigned i) { return i < 2 ? composed[i] : NULL; }
int BG_LegacyTimingsEnabled(void) { return mode; }
int BG_LegacyAnimsEnabled(void) { return 0; }
int BG_WeaponSwitchQuickClass(int weapon, int pistol319);
void Com_Printf(int ch, const char *fmt, ...)
{
    va_list a;
    (void)ch;
    va_start(a, fmt);
    vprintf(fmt, a);
    va_end(a);
}
void BG_WeaponLegacyTimingsUpdate(void);
void BG_WeaponLegacyTimingsStatus(void);

static int field(int id, int f)
{
    int v;
    memcpy(&v, (unsigned char *)(size_t)r319_dword_1988B50[id] + iw4t_off319[f], 4);
    return v;
}

int main(int argc, char **argv)
{
    FILE *fp = (argc > 1 && argv[1][0]) ? fopen(argv[1], "rb") : NULL;
    unsigned char head[8], name[64];
    unsigned count, i, bad = 0, mw2 = 0, other = 0;
    int cheytac = 0, f, id;
    r319_dword_1988B50[0] = (int)(size_t)calloc(1, SIZE);
    if (fp) {
        fread(head, 1, 8, fp);
        memcpy(&count, head + 4, 4);
        for (i = 0; i < count && i + 1 < FIRST; ++i) {
            unsigned char *rec = malloc(SIZE);
            fread(name, 1, 64, fp);
            fread(rec, 1, SIZE, fp);
            strncpy(names[i + 1], (char *)name, 63);
            r319_dword_1988B50[i + 1] = (int)(size_t)rec;
            if (!strcmp((char *)name, "cheytac_mp")) cheytac = (int)i + 1;
        }
        fclose(fp);
    } else {
        v461_ncs_paths_t p = {
            "D:/CODOL_v3.19.26.22/client_shipRetail/chinese",
            "d:/r1-server-319/data/cache/zones;D:/r1-mod/private/zones319_ifs",
            "D:/CODOL_v3.19.26.22/usermaps",
            "D:/CODOL_v3.19.26.22/codoMP_client_shipRetail.exe"
        };
        int top;
        if (!V461_NcsBuild(&p, "mp", "mp_nuked") || !V461_WeaponBuildFromPaths(&p, "mp", "mp_nuked"))
            return 2;
        top = V461_NcsWeaponTop();
        for (id = 1; id <= top && id < FIRST; ++id) {
            const char *wn = V461_NcsWeaponName((unsigned)id);
            const uint8_t *raw = V461_WeaponRawHeader((unsigned)id);
            if (!wn || !wn[0] || !raw) continue;
            unsigned char *rec = malloc(SIZE);
            memcpy(rec, raw, SIZE);
            strncpy(names[id], wn, 63);
            r319_dword_1988B50[id] = (int)(size_t)rec;
            if (!strcmp(wn, "cheytac_mp")) cheytac = id;
        }
    }
    if (!cheytac) return 2;
    /* an attachment build of the CheyTac, its record copied from the base (as the glue does) */
    snprintf(composed0, sizeof(composed0), "*a %d 0 0 9321", cheytac);
    composed[0] = composed0;
    r319_dword_1988B50[FIRST] = (int)(size_t)malloc(SIZE);
    memcpy((void *)(size_t)r319_dword_1988B50[FIRST], (void *)(size_t)r319_dword_1988B50[cheytac], SIZE);
    for (id = 0; id < N; ++id)
        if (r319_dword_1988B50[id]) {
            orig[id] = malloc(SIZE);
            memcpy(orig[id], (void *)(size_t)r319_dword_1988B50[id], SIZE);
        }

    mode = 1;
    BG_WeaponLegacyTimingsUpdate();
    for (id = 1; id < N; ++id) {
        int gun;
        if (!r319_dword_1988B50[id]) continue;
        gun = id >= FIRST ? iw4t_find("cheytac_mp") : (names[id][0] ? iw4t_find(names[id]) : -1);
        if (id > FIRST) gun = -1;
        if (gun >= 0) {
            ++mw2;
            for (f = 0; f < IW4T_FIELDS; ++f)
                if (field(id, f) != iw4t_gun[gun].ms[f]) { ++bad; printf("not written: %d %s %s\n", id, names[id], iw4t_field[f]); }
        } else {
            ++other;
            if (memcmp(orig[id], (void *)(size_t)r319_dword_1988B50[id], SIZE)) { ++bad; printf("changed: %d %s\n", id, names[id]); }
        }
    }
    printf("cheytac %d quickRaise %d (MW2 250), attachment build quickRaise %d\n", cheytac,
           field(cheytac, 13), field(FIRST, 13));
    BG_WeaponLegacyTimingsStatus();
    /* the quick-drop class: 3.19 pistols that MW2 calls SMGs (tmp, g18, pp2000 and their skins) lose it, nothing gains */
    {
        unsigned flipped = 0, gained = 0;
        for (id = 1; id < FIRST; ++id) {
            int p319, cls;
            if (!r319_dword_1988B50[id]) continue;
            memcpy(&cls, (unsigned char *)(size_t)r319_dword_1988B50[id] + 1420, 4);
            p319 = cls == 5;
            if (BG_WeaponSwitchQuickClass(id, p319) != p319) {
                if (p319) { ++flipped; if (strncmp(names[id], "tmp", 3) && strncmp(names[id], "g18", 3) && strncmp(names[id], "pp2000", 6)) { ++bad; printf("unexpected: %s\n", names[id]); } }
                else { ++gained; ++bad; printf("gained pistol: %s\n", names[id]); }
            }
        }
        mode = 0;
        for (id = 1; id < FIRST; ++id)
            if (r319_dword_1988B50[id] && BG_WeaponSwitchQuickClass(id, 7) != 7) { ++bad; break; }
        mode = 1;
        printf("quick-drop class: %u 3.19 pistols are MW2 SMGs, %u gained\n", flipped, gained);
    }

    mode = 0;
    BG_WeaponLegacyTimingsUpdate();
    for (id = 0; id < N; ++id)
        if (r319_dword_1988B50[id] && memcmp(orig[id], (void *)(size_t)r319_dword_1988B50[id], SIZE)) {
            ++bad;
            printf("not restored: %d %s\n", id, names[id]);
        }
    BG_WeaponLegacyTimingsStatus();
    printf("%u MW2 records, %u others, %u problems\n", mw2, other, bad);
    return bad != 0;
}
