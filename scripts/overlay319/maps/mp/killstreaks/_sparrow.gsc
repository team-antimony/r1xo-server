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
	if ( isDefined( self.r1SparrowActive ) && self.r1SparrowActive )
		return false;
	self thread sparrowRun();
	return true;
}

sparrowRun()
{
	self notify( "sparrow_run" );
	self endon( "sparrow_run" );
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "joined_team" );
	self endon( "joined_spectators" );
	self endon( "sparrow_done" );
	level endon( "game_ended" );

	self.r1SparrowActive = true;
	self thread sparrowDeathCleanup();
	self thread sparrowGameEndCleanup();

	// The killstreak layer switches away from the activation weapon first.
	wait 0.25;

	prev = self getCurrentWeapon();
	if ( !isDefined( prev ) || prev == "none" || prev == "sparrow_mp" )
		prev = self.codolRewardReturnWeapon;
	self.r1SparrowPrevWeapon = prev;

	self giveWeapon( "sparrow_mp" );
	self giveStartAmmo( "sparrow_mp" );
	self switchToWeapon( "sparrow_mp" );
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
	self notify( "sparrow_done" );
	self.r1SparrowActive = undefined;
	self.r1SparrowPrevWeapon = undefined;
	if ( self hasWeapon( "sparrow_mp" ) )
		self takeWeapon( "sparrow_mp" );
}

sparrowGameEndCleanup()
{
	self endon( "disconnect" );
	self endon( "sparrow_done" );
	level waittill( "game_ended" );
	self notify( "sparrow_done" );
	self.r1SparrowActive = undefined;
	self.r1SparrowPrevWeapon = undefined;
}

sparrowFinish()
{
	self notify( "sparrow_done" );
	self.r1SparrowActive = undefined;
	held = ( isAlive( self ) && self getCurrentWeapon() == "sparrow_mp" );
	if ( self hasWeapon( "sparrow_mp" ) )
		self takeWeapon( "sparrow_mp" );
	prev = self.r1SparrowPrevWeapon;
	self.r1SparrowPrevWeapon = undefined;
	if ( !held )
		return;
	if ( isDefined( prev ) && prev != "none" && prev != "sparrow_mp" && self hasWeapon( prev ) )
	{
		self switchToWeapon( prev );
		return;
	}
	fallback = self maps\mp\killstreaks\_killstreaks::getFirstPrimaryWeapon();
	if ( isDefined( fallback ) && self hasWeapon( fallback ) )
		self switchToWeapon( fallback );
}
