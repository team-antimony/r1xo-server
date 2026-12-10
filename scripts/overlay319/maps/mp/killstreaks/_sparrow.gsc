// Sparrow (3.19 catalogue row 46 "sparrow_mp", 5 kills; SF_WEAPON_SPARROW_MP_DESC: an explosive bow that kills
// everything in front of you). The activation weapon is the bow itself (sparrow_mp, common_mp), so the reward is
// the bow with its own authored ammunition: once the overlay consumes the activation, the bow is given back as a
// normal weapon until its arrows are spent or the player dies, then the player is switched back to a primary.
// Shape from Ember Forge's _sparrow.gsc (native-scripts.zip, project licence LicenseRef-CODOL-Ember-NonCommercial-1.0,
// attribution kept); EF's hooks into its own _killstreaks (keepsWeapon / activeForSlot) are not in this overlay.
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
	self thread sparrowGive();
	return true;
}

sparrowGive()
{
	self endon( "disconnect" );
	self endon( "death" );
	// let the reward code put the activation weapon away first
	wait 0.25;
	self giveWeapon( "sparrow_mp" );
	self giveStartAmmo( "sparrow_mp" );
	self switchToWeapon( "sparrow_mp" );
	self.r1SparrowActive = true;
	self thread sparrowCleanupOnDeath();
	for ( ;; )
	{
		wait 0.25;
		if ( !self hasWeapon( "sparrow_mp" ) )
			break;
		if ( self getAmmoCount( "sparrow_mp" ) <= 0 )
			break;
	}
	self sparrowTake();
}

sparrowCleanupOnDeath()
{
	self endon( "disconnect" );
	self endon( "sparrow_done" );
	self waittill_any( "death", "joined_team", "joined_spectators" );
	self.r1SparrowActive = undefined;
	if ( self hasWeapon( "sparrow_mp" ) )
		self takeWeapon( "sparrow_mp" );
}

sparrowTake()
{
	self notify( "sparrow_done" );
	self.r1SparrowActive = undefined;
	wasHeld = ( self getCurrentWeapon() == "sparrow_mp" );
	self takeWeapon( "sparrow_mp" );
	if ( wasHeld )
	{
		primaries = self getWeaponsListPrimaries();
		if ( primaries.size )
			self switchToWeapon( primaries[0] );
	}
}
