/* 3.19 weaponstate -> the engine's (retained IW3 + CoDOL states), for the
 * engine code that still reads it (sprint and ADS gates,
 * isreloading/isswitchingweapon, bots, GSC). The inverse of
 * CODOL_TranslateEngineWeaponState / CODOL_ResolveEngineWeaponState
 * (codol_engine_state.c), which Ember Forge's codol_dedrun.exe uses in the same
 * form (its weapon-phase check 0x4C14F2 and table 0x857DF0; logic credited to
 * Ember Forge's codol_dedrun.exe, whose distribution carries mixed AGPLv3 and
 * non-commercial PROJECT-LICENSE.txt notices; compatibility pending review,
 * see NOTICE.md). It is not "one lower": the offhand run is reordered,
 * 3.19 inserts the offhand detonation at 20, and night vision / DTP sit higher.
 *
 * Verified against the 3.19 binary (build 1649370): state writers 0x42A443
 * (23), 0x42A4AC (24), 0x42A550 (25), 0x42AC53 (26), 0x42AD4C (27), 0x42ADE3
 * (28), 0x42A613 (31), 0x42A7C5 (32), 0x42A6F3 (33), 0x42A893 (34).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_weapon_state_map.h"
#include "codol_weapon_state.h"

int BG_WeaponStateToEngine(int st, int previous) {
  switch (st) {
  case 0:
  case 1:
  case 2:
  case 3:
  case 4:
    return st;
  case 5:
    return CODOL_WEAPONSTATE_DROPPING; /* dropping the alt weapon: drop + anim
                                          17 */
  case 6:
  case 7:
  case 8:
  case 9:
  case 10:
  case 11:
  case 12:
  case 13:
  case 14:
  case 15:
  case 16:
  case 17:
    return st - 1; /* fire .. melee end, offhand init/prepare */
  case 18:
    return 18; /* offhand fire */
  /* C1 merges the engine's offhand hold (17) and post-fire (19) into 19:
   * after the fire it is post-fire. */
  case 19:
    return previous == 18 || previous == 19 ? 19 : 17;
  case 20:
    return CODOL_WEAPONSTATE_OFFHAND_DETONATE;
  case 21:
    return 20; /* offhand end */
  case 22:
    return 21; /* shield deploy end */
  case 23:
  case 24:
  case 25:
    return st - 1; /* sprint raise / loop / out */
  /* 3.19's 26..28 are night vision wear / wear loop / remove. The retained
   * engine has no night-vision weapon state: its 25/26 jump-table entries
   * (PM_Weapon_2420) have no producer. Publish the engine's NV wear for
   * 26/27 and NV remove for 28 so the sprint/ADS gates see a non-idle
   * weapon. */
  case 26:
  case 27:
    return 25;
  case 28:
    return 26;
  case 31:
    return CODOL_WEAPONSTATE_DTP_IN;
  case 32:
    return CODOL_WEAPONSTATE_DTP_LOOP;
  case 33:
    return CODOL_WEAPONSTATE_DTP_OUT;
  /* 29/30 are handled by 3.19's dispatcher but have no producer; 34 is
   * inspect and has no engine state. Both are idle to the engine. */
  default:
    return CODOL_WEAPONSTATE_READY;
  }
}
