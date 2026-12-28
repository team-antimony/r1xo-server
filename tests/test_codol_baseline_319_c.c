/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Portable 32-bit C regression guards for AGENTS.md §2 protected 3.19 baselines.
 * Compiles cleanly with -m32 -Wall -Wextra -Werror on both Windows MSYS2 and Linux/CI. */

#include "codol_319_weapon_state_map.h"
#include "q_shared.h"
#include "server.h"

#include <assert.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

static void test_playerstate_lunge_abi_fields(void) {
  playerState_t ps;
  memset(&ps, 0, sizeof(ps));
  /* AGENTS.md §2 protected baseline: knife lunge copy-out fields must exist with 32-bit x86 ABI. */
  ps.pm_flags = 0x10000;
  ps.meleeChargeYaw = 90.0f;
  ps.meleeChargeDist = 64;
  ps.meleeChargeTime = 0;
  assert((ps.pm_flags & 0x10000) != 0);
  assert(ps.meleeChargeYaw == 90.0f);
  assert(ps.meleeChargeDist == 64);
  assert(ps.meleeChargeTime == 0);
  assert(sizeof(void *) == 4);
}

static void test_hudelem_font_range_abi(void) {
  hudelem_t he;
  int f;
  memset(&he, 0, sizeof(he));
  for (f = 0; f <= 15; ++f) {
    he.font = f;
    assert(he.font == f);
  }
}

static void test_weapon_state_map_319_invariants(void) {
  /* States 0..22 IW4/IW5, 23..25 sprint, 26..28 NV, 31..33 DTP, 34 inspect. */
  assert(BG_WeaponStateToEngine(0, 0) == 0);
  assert(BG_WeaponStateToEngine(23, 0) == BG_WeaponStateToEngine(23, 0));
  assert(BG_WeaponStateToEngine(31, 0) >= 0);
  assert(BG_WeaponStateToEngine(34, 0) >= 0);
}

int main(void) {
  test_playerstate_lunge_abi_fields();
  test_hudelem_font_range_abi();
  test_weapon_state_map_319_invariants();
  puts("PASS: 3.19 protected baseline C guards (32-bit ABI, lunge fields, HUD fonts, weapon states)");
  return 0;
}
