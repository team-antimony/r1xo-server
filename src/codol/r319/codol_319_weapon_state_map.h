/* 3.19 weaponstate -> the retained engine's weaponstate, pure and standalone so
 * it can be tested without the pmove/asset stack.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_319_WEAPON_STATE_MAP_H
#define CODOL_319_WEAPON_STATE_MAP_H

#ifdef __cplusplus
extern "C" {
#endif

/* st: 3.19's weapState[].weaponState (0..34).
 * previous: the engine state published for this hand on the previous frame
 * (only 3.19's offhand hold/post-fire split at 19 reads it). */
int BG_WeaponStateToEngine(int st, int previous);

#ifdef __cplusplus
}
#endif
#endif
