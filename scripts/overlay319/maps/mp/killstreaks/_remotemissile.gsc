// Clean-room Predator / remote missile killstreak hook.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.killstreakFuncs[ "predator_missile" ] = ::tryUsePredatorMissile;
}

tryUsePredatorMissile( lifeId )
{
	return false;
}
