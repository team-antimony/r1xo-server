/* Tests for the QA weapon scalar builder. With arguments, also builds every raw 0xE28-byte QA weapon blob given
 * (extracted from common_mp.ff) and prints the key fields; any rejection fails the run. */
#include "codol_qa_weapon_native.h"
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { ++failures; printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #cond); } } while (0)

static void put32(uint8_t *w, unsigned o, uint32_t v) { memcpy(w + o, &v, 4); }
static void putf(uint8_t *w, unsigned o, float v) { memcpy(w + o, &v, 4); }

static int build_file(const char *path)
{
    static uint8_t qa[CODOL_QA_WEAPON_SIZE];
    struct WeaponDef def; codol_qa_weapon_extras_t ext; const char *name = strrchr(path, '/');
    FILE *f = fopen(path, "rb"); size_t got;
    if (!f) { printf("FAIL cannot open %s\n", path); return 0; }
    got = fread(qa, 1, sizeof(qa), f); fclose(f);
    memset(&def, 0, sizeof(def)); memset(&ext, 0, sizeof(ext));
    name = name ? name + 1 : path;
    if (got != sizeof(qa) || !CODOL_ApplyQANativeWeaponScalars(qa, got, &def, &ext)) {
        printf("REJECT %s at +%#x\n", name, CODOL_QANativeWeaponFailureOffset());
        return 0;
    }
    printf("%-44s type %d class %2d fire %d clip %3d max %4d start %4d shots %d fireTime %4d reload %4d ads %d "
           "dmg %d..%d over %g..%g (%u pts)\n", name, def.weapType, def.weapClass, def.fireType, def.iClipSize,
           def.iMaxAmmo, def.iStartAmmo, def.shotCount, def.iFireTime, def.iReloadTime, def.aimDownSight,
           def.damage, def.minDamage, def.fMaxDamageRange, def.fMinDamageRange, ext.damage_curve.count);
    return 1;
}

int main(int argc, char **argv)
{
    static uint8_t qa[CODOL_QA_WEAPON_SIZE];
    struct WeaponDef def, before; codol_qa_weapon_extras_t ext, ext_before; int i, rejected = 0;

    /* An m4-like gun: fields at their QA offsets, everything else zero. */
    memset(qa, 0, sizeof(qa));
    put32(qa, 0x47c, 0); put32(qa, 0x480, 0); put32(qa, 0x488, 0); put32(qa, 0x48c, 0); put32(qa, 0x484, 2);
    put32(qa, 0xd10, 75); put32(qa, 0x71c, 2000); put32(qa, 0x6f0, 0); put32(qa, 0xd4c, 1100);
    put32(qa, 0xd08, 30); put32(qa, 0x6c4, 6); put32(qa, 0x6ac, 4); qa[0xdac] = 1; put32(qa, 0x6c8, 1);
    putf(qa, 0xbac, 0.004f); putf(qa, 0xbb0, 0.004f); put32(qa, 0xad0, 250); qa[0xd76] = 1; qa[0xd72] = 1;
    putf(qa, 0x7c8, 1.0f); putf(qa, 0x810, 3.0f); putf(qa, 0xac0, 0.5f);
    put32(qa, 0xbb4, 33); put32(qa, 0xbb8, 33); put32(qa, 0xbbc, 33); put32(qa, 0xbc8, 24);
    putf(qa, 0xbcc, 500); putf(qa, 0xbd0, 501); putf(qa, 0xbd4, 1600); putf(qa, 0xbe0, 1601);
    putf(qa, 0xbf0, 1.0f); putf(qa, 0xbf4, 1.2f);
    memset(&def, 0, sizeof(def)); memset(&ext, 0, sizeof(ext));
    CHECK(CODOL_ApplyQANativeWeaponScalars(qa, sizeof(qa), &def, &ext) == 1);
    CHECK(def.weapType == WEAPTYPE_BULLET && def.weapClass == WEAPCLASS_RIFLE && def.penetrateType == PENETRATE_TYPE_MEDIUM);
    CHECK(def.iFireTime == 75 && def.iReloadTime == 2000 && def.iFirstRaiseTime == 1100 && def.iAdsTransInTime == 250);
    CHECK(def.iClipSize == 30 && def.iMaxAmmo == 180 && def.iStartAmmo == 120 && ext.max_magazines == 6);
    CHECK(def.aimDownSight == 1 && def.bRifleBullet == 1 && def.fOOPosAnimLength[0] == 0.004f);
    CHECK(def.moveSpeedScale == 1.0f && def.fHipSpreadStandMin == 3.0f && def.fAdsSpread == 0.5f);
    CHECK(ext.damage_curve.count == 4 && def.damage == 33 && def.minDamage == 24);
    CHECK(def.fMaxDamageRange == 500.0f && def.fMinDamageRange == 1601.0f);
    CHECK(def.locationDamageMultipliers[1] == 1.2f);

    /* Without the magazine flag the counts are rounds. */
    qa[0xdac] = 0;
    CHECK(CODOL_ApplyQANativeWeaponScalars(qa, sizeof(qa), &def, &ext) == 1);
    CHECK(def.iMaxAmmo == 6 && def.iStartAmmo == 4);

    /* Rejections leave both outputs untouched and name the offset. */
    before = def; ext_before = ext;
    qa[0xd76] = 2;
    CHECK(CODOL_ApplyQANativeWeaponScalars(qa, sizeof(qa), &def, &ext) == 0);
    CHECK(CODOL_QANativeWeaponFailureOffset() == 0xd76);
    CHECK(!memcmp(&def, &before, sizeof(def)) && !memcmp(&ext, &ext_before, sizeof(ext)));
    qa[0xd76] = 1; put32(qa, 0x47c, 6);                    /* QA types end at 5 (melee) */
    CHECK(CODOL_ApplyQANativeWeaponScalars(qa, sizeof(qa), &def, &ext) == 0 && CODOL_QANativeWeaponFailureOffset() == 0x47c);
    put32(qa, 0x47c, 0); put32(qa, 0x71c, 0x80000000u);
    CHECK(CODOL_ApplyQANativeWeaponScalars(qa, sizeof(qa), &def, &ext) == 0 && CODOL_QANativeWeaponFailureOffset() == 0x71c);
    put32(qa, 0x71c, 2000);
    CHECK(CODOL_ApplyQANativeWeaponScalars(qa, 0xE24, &def, &ext) == 0);
    CHECK(!memcmp(&def, &before, sizeof(def)));

    for (i = 1; i < argc; ++i) if (!build_file(argv[i])) ++rejected;
    if (argc > 1) printf("%d of %d QA weapons built\n", argc - 1 - rejected, argc - 1);
    printf("%s (%d failure%s)\n", failures || rejected ? "FAILED" : "OK", failures, failures == 1 ? "" : "s");
    return failures || rejected;
}
