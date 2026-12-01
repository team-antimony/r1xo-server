/* Smoke test: 3.19's PM_Weapon runs on a zeroed 3.19 pmove/playerState without faulting.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_pmweapon.h"
#include <stdio.h>
#include <string.h>
int CODOL_LegacyAnimsMode(void) { return 0; }
int CODOL_LegacyDoubleTapMode(void) { return 0; }
int CODOL_319SwitchQuickClass(int weapon, int pistol319) { (void)weapon; return pistol319; }
int CODOL_TurretAdsAllowed(void) { return 1; }
int CODOL_319TraceAdsOn(void) { return 0; }
void CODOL_319TraceAdsLine(const char *fmt, ...) { (void)fmt; }
void Com_Printf(int ch, const char *fmt, ...) { (void)ch; (void)fmt; }
int CODOL_LoadEngineStringTable(const char *n, const void **out) { (void)n; if (out) *out = NULL; return 0; }
const char *CODOL_319WeaponName(unsigned id) { (void)id; return ""; }
unsigned CODOL_319WeaponId(const char *n) { (void)n; return 0; }
unsigned CODOL_319ComposedFirst(void) { return 1800; }
unsigned CODOL_319ComposedCount(void) { return 0; }
const char *CODOL_319ComposedText(unsigned i) { (void)i; return ""; }
unsigned CODOL_319ComposedGeneration(void) { return 0; }
int CODOL_319ZoneWeaponRecord(const char *n, unsigned char *o, const char **s) { (void)n; (void)o; (void)s; return 0; }
const unsigned char *CODOL_319WeaponRecord(const char *n) { (void)n; return NULL; }
int CODOL_319ResolveDataFile(const char *d, const char *f, char *o, int sz) { (void)d; (void)f; if (o && sz > 0) o[0] = 0; return 0; }
static unsigned char ps[CODOL_319_PS_SIZE], pm[CODOL_319_PM_SIZE], pml[0x200];
int main(void)
{
    int i, ok, frames = 0;
    CODOL_319PmWeaponLoadDefs(".");
    *(void **)(pm + CODOL_319_PM_PS) = ps;
    CODOL_319PmWeaponEncodeValue(ps);
    for (i = 0; i < 50; ++i) {
        CODOL_319PmWeaponSetTime(i * 16);
        *(int *)(pm + CODOL_319_PM_CMD) = i * 16;
        ok = CODOL_319PmWeaponRun(pm, pml);
        if (!ok) { printf("frame %d: %s\n", i, CODOL_319PmWeaponError()); break; }
        ++frames;
    }
    printf("ran %d frames, weaponstate %d\n", frames, *(int *)(ps + 716));
    return frames == 50 ? 0 : 1;
}
