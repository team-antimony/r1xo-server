/* Smoke test: 3.19's PM_Weapon (generated) runs on a zeroed 3.19 pmove/playerState without faulting, with every
 * weapon definition a zeroed 4,124-byte record. SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_pmweapon.h"
#include <stdio.h>
#include <string.h>
extern int r319_dword_1988B50[];
extern int r319_dword_827F738;
static unsigned char def[4124 + 256];
static unsigned char ps[CODOL_319_PS_SIZE], pm[CODOL_319_PM_SIZE], pml[0x200];
int main(void)
{
    int i, ok, frames = 0;
    for (i = 0; i < 2048; ++i) r319_dword_1988B50[i] = (int)def;
    r319_dword_827F738 = 1;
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
