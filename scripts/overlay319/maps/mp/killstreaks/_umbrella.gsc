// Umbrella system (3.19 catalogue row 30 "umbrella_system", activation weapon umbrella_system_mp in common_gametype_mp;
// KILLSTREAKS_UMBRELLA_SYSTEM_DESC: placed on the ground, it blocks surface-to-air missiles and mortar strikes within a
// radius).
//
// Placement follows Ember Forge's _umbrella.gsc (native-scripts.zip, project licence
// LicenseRef-CODOL-Ember-NonCommercial-1.0, attribution kept): the device (3.19 mp_umbrella_system2_large) stands in
// front of the owner for scr_umbrellaSeconds (90) or scr_umbrellaCharges (4) blocks. EF intercepts the munitions in
// native code (codol_enableUmbrella, not in this server); here the block happens at damage time instead: damage to
// the owner's side from an enemy air or artillery killstreak (mortar, precision / stealth / harrier airstrike,
// predator missile, AC-130, helicopters) inside scr_umbrellaRadius (1024) of the device is cancelled and uses one
// charge. The explosion still shows; only its damage to the protected side is blocked.
#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	if ( !codol_isWeaponMounted( "umbrella_system_mp" ) )
		return;
	level.umbrellaModel = "com_plasticcase_friendly";
	if ( codol_isModelMounted( "mp_umbrella_system2_large" ) )
		level.umbrellaModel = "mp_umbrella_system2_large";
	precacheModel( level.umbrellaModel );
	setDvarIfUninitialized( "scr_umbrellaSeconds", 90 );
	setDvarIfUninitialized( "scr_umbrellaCharges", 4 );
	setDvarIfUninitialized( "scr_umbrellaRadius", 1024 );
	level.umbrellas = [];
	level.killstreakFuncs["umbrella_system"] = ::tryUseUmbrella;
}

tryUseUmbrella( lifeId )
{
	if ( !isAlive( self ) || !self isOnGround() || level.gameEnded )
		return false;
	forward = anglesToForward( ( 0, self.angles[1], 0 ) );
	target = self.origin + forward * 64;
	path = bulletTrace( self.origin + ( 0, 0, 24 ), target + ( 0, 0, 24 ), false, self );
	if ( path["fraction"] < 1 )
		return false;
	ground = bulletTrace( target + ( 0, 0, 24 ), target - ( 0, 0, 64 ), false, self );
	if ( ground["fraction"] >= 1 || ground["normal"][2] < 0.7 )
		return false;

	device = spawn( "script_model", ground["position"] + ( 0, 0, 2 ) );
	device setModel( level.umbrellaModel );
	device.angles = ( 0, self.angles[1], 0 );
	device.owner = self;
	device.team = self.pers["team"];
	device.charges = getDvarInt( "scr_umbrellaCharges" );
	device.radius = getDvarInt( "scr_umbrellaRadius" );
	level.umbrellas[ level.umbrellas.size ] = device;
	umbrellaHookDamage();
	device thread umbrellaLifetime( getDvarInt( "scr_umbrellaSeconds" ) );
	self thread umbrellaOwner( device );
	return true;
}

// chain into the damage callback once (a game mode may have wrapped it already; this keeps that wrapper)
umbrellaHookDamage()
{
	if ( isDefined( level.umbrellaBaseDamage ) )
		return;
	level.umbrellaBaseDamage = level.callbackPlayerDamage;
	level.callbackPlayerDamage = ::umbrellaDamage;
}

umbrellaWeapon( sWeapon )
{
	if ( !isDefined( sWeapon ) )
		return false;
	foreach ( key in strTok( "mortar artillery airstrike stealth harrier remotemissile predator ac130 heli cobra pavelow littlebird", " " ) )
	{
		if ( isSubStr( sWeapon, key ) )
			return true;
	}
	return false;
}

umbrellaDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( umbrellaWeapon( sWeapon ) && isDefined( self.pers["team"] ) )
	{
		foreach ( device in level.umbrellas )
		{
			if ( !isDefined( device ) || device.charges <= 0 )
				continue;
			if ( level.teamBased && self.pers["team"] != device.team )
				continue;
			if ( !level.teamBased && self != device.owner )
				continue;
			if ( isDefined( eAttacker ) && isPlayer( eAttacker ) && level.teamBased && eAttacker.pers["team"] == device.team )
				continue;
			if ( distanceSquared( self.origin, device.origin ) > device.radius * device.radius )
				continue;
			device.charges--;
			if ( device.charges <= 0 )
				device thread umbrellaRemove();
			return;
		}
	}
	self [[ level.umbrellaBaseDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

umbrellaLifetime( seconds )
{
	self endon( "death" );
	level endon( "game_ended" );
	wait seconds;
	self umbrellaRemove();
}

umbrellaOwner( device )
{
	device endon( "death" );
	self waittill_any( "death", "disconnect", "joined_team", "joined_spectators" );
	device umbrellaRemove();
}

umbrellaRemove()
{
	if ( isDefined( self.r1Removed ) )
		return;
	self.r1Removed = true;
	kept = [];
	foreach ( device in level.umbrellas )
	{
		if ( isDefined( device ) && device != self )
			kept[ kept.size ] = device;
	}
	level.umbrellas = kept;
	self delete();
}
