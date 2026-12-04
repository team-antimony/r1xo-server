/* Golden test: 3.19 weaponstate -> engine weaponstate.
 * Verified against the 3.19 writers at 0x42A443 (23), 0x42A4AC (24),
 * 0x42A550 (25), 0x42AC53 (26), 0x42AD4C (27), 0x42ADE3 (28), 0x42A613 (31),
 * 0x42A7C5 (32), 0x42A6F3 (33), 0x42A893 (34).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_weapon_state_map.h"
#include "codol_weapon_state.h"
#include <stdio.h>

static int errs;

static void expect(int st, int previous, int want) {
  int got = BG_WeaponStateToEngine(st, previous);
  if (got != want) {
    printf("FAIL: state %d (prev %d) -> %d, want %d\n", st, previous, got,
           want);
    ++errs;
  }
}

int main(void) {
  int i;

  /* 0..4 identity */
  for (i = 0; i <= 4; ++i)
    expect(i, 0, i);
  /* alternate drop: engine drop + anim 17 */
  expect(5, 0, CODOL_WEAPONSTATE_DROPPING);
  if (CODOL_WEAPONSTATE_DROPPING != 3) {
    printf("FAIL: engine drop is %d\n", CODOL_WEAPONSTATE_DROPPING);
    ++errs;
  }
  /* fire .. melee end, offhand init/prepare: one lower */
  for (i = 6; i <= 17; ++i)
    expect(i, 0, i - 1);
  /* offhand fire */
  expect(18, 0, 18);
  /* offhand hold vs post-fire */
  expect(19, 0, 17);
  expect(19, 18, 19);
  expect(19, 19, 19);
  /* offhand detonation has no native phase; engine 27 is CoDOL's */
  expect(20, 0, CODOL_WEAPONSTATE_OFFHAND_DETONATE);
  if (CODOL_WEAPONSTATE_OFFHAND_DETONATE != 27) {
    printf("FAIL: offhand detonate state is %d\n",
           CODOL_WEAPONSTATE_OFFHAND_DETONATE);
    ++errs;
  }
  expect(21, 0, 20);
  expect(22, 0, 21);
  /* sprint raise / loop / out */
  expect(23, 0, 22);
  expect(24, 0, 23);
  expect(25, 0, 24);
  /* night vision wear / wear loop / remove (NOT IW4's stunned trio) */
  expect(26, 0, 25);
  expect(27, 0, 25);
  expect(28, 0, 26);
  /* 29/30 are handled by 3.19 but have no producer: must read idle */
  expect(29, 0, CODOL_WEAPONSTATE_READY);
  expect(30, 0, CODOL_WEAPONSTATE_READY);
  /* DTP in / loop / out */
  expect(31, 0, 28);
  expect(32, 0, 29);
  expect(33, 0, 30);
  /* inspect has no engine state */
  expect(34, 0, CODOL_WEAPONSTATE_READY);
  /* out-of-range still maps to idle, never a stale phase */
  expect(35, 0, CODOL_WEAPONSTATE_READY);
  expect(-1, 0, CODOL_WEAPONSTATE_READY);

  if (errs == 0) {
    printf("PASS: test_codol_319_weapon_state_map (%d errors)\n", errs);
    return 0;
  }
  printf("FAIL: test_codol_319_weapon_state_map (%d errors)\n", errs);
  return 1;
}
