// Sparrow (3.19 catalogue row 46 "sparrow_mp", 5 kills). The reward is the bow
// itself: sparrow_mp ships in common_mp with its own ammunition. Hand it back
// as a normal weapon after the activation weapon is consumed, then reclaim it
// when the arrows run out, the bow is replaced, or the player dies.
//
// Independent overlay implementation; no native reward-session hooks are used
// here (the server's killstreak layer owns activation and slot state).
// SPDX-License-Identifier: AGPL-3.0-or-later
#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	if ( !codol_isWeaponMounted( "sparrow_mp" ) )
		return;
	level.killstreakFuncs["sparrow_mp"] = ::useSparrow;
}

useSparrow( lifeId )
{
	if ( !isAlive( self ) || level.gameEnded )
		return false;
	self thread sparrowRun();
	return true;
}

sparrowRun()
{
	self endon( "disconnect" );
	self endon( "death" );
	// The killstreak layer switches away from the activation weapon first.
	wait 0.25;
	self giveWeapon( "sparrow_mp" );
	self giveStartAmmo( "sparrow_mp" );
	self switchToWeapon( "sparrow_mp" );
	self.r1SparrowActive = true;
	self thread sparrowDeathCleanup();
	for ( ;; )
	{
		wait 0.25;
		if ( !self hasWeapon( "sparrow_mp" ) )
			break;
		if ( self getAmmoCount( "sparrow_mp" ) <= 0 )
			break;
	}
	self sparrowFinish();
}

sparrowDeathCleanup()
{
	self endon( "disconnect" );
	self endon( "sparrow_done" );
	self waittill_any( "death", "joined_team", "joined_spectators" );
	self.r1SparrowActive = undefined;
	if ( self hasWeapon( "sparrow_mp" ) )
		self takeWeapon( "sparrow_mp" );
}

sparrowFinish()
{
	self notify( "sparrow_done" );
	self.r1SparrowActive = undefined;
	held = ( self getCurrentWeapon() == "sparrow_mp" );
	self takeWeapon( "sparrow_mp" );
	if ( !held )
		return;
	primaries = self getWeaponsListPrimaries();
	if ( primaries.size )
		self switchToWeapon( primaries[0] );
}
