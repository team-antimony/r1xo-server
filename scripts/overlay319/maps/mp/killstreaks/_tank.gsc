// Clean-room tank killstreak hook.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.killstreakFuncs[ "tank" ] = ::tryUseTank;
}

tryUseTank( lifeId )
{
	self iPrintLnBold( "Killstreak not implemented: tank" );
	return false;
}
