// Umbrella system (3.19 catalogue row 30). The device is placed in front of
// the owner and blocks damage from air/artillery killstreaks for the owner's
// side inside its radius, consuming one charge per blocked hit.
//
// Independent overlay implementation; the interception is done at the damage
// callback because this server has no native umbrella interceptor.
// SPDX-License-Identifier: AGPL-3.0-or-later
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
	level.umbrellaWeaponKeys = strTok( "mortar artillery airstrike stealth harrier remotemissile predator ac130 heli cobra pavelow littlebird missile_drone sam_projectile", " " );
	level.umbrellaDevices = [];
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

	charges = getDvarInt( "scr_umbrellaCharges" );
	if ( charges <= 0 )
		charges = 4;
	radius = getDvarInt( "scr_umbrellaRadius" );
	if ( radius <= 0 )
		radius = 1024;
	seconds = getDvarInt( "scr_umbrellaSeconds" );
	if ( seconds <= 0 )
		seconds = 90;

	device = spawn( "script_model", ground["position"] + ( 0, 0, 2 ) );
	device setModel( level.umbrellaModel );
	device.angles = ( 0, self.angles[1], 0 );
	device.owner = self;
	device.team = self.pers["team"];
	device.charges = charges;
	device.radius = radius;
	level.umbrellaDevices[ level.umbrellaDevices.size ] = device;
	hookUmbrellaDamage();
	device thread umbrellaLifetime( seconds );
	device thread umbrellaGameEnd();
	self thread watchUmbrellaOwner( device );
	return true;
}

// Preserve any earlier damage callback by chaining to it once.
hookUmbrellaDamage()
{
	if ( isDefined( level.umbrellaPriorDamage ) )
		return;
	level.umbrellaPriorDamage = level.callbackPlayerDamage;
	level.callbackPlayerDamage = ::umbrellaDamage;
}

umbrellaWeapon( sWeapon )
{
	if ( !isDefined( sWeapon ) )
		return false;
	foreach ( key in level.umbrellaWeaponKeys )
	{
		if ( isSubStr( sWeapon, key ) )
			return true;
	}
	return false;
}

umbrellaDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( level.umbrellaDevices.size && iDamage > 0 && isAlive( self ) && !level.gameEnded &&
	     !( iDFlags & level.iDFLAGS_NO_PROTECTION ) && isDefined( self.pers["team"] ) && umbrellaWeapon( sWeapon ) )
	{
		foreach ( device in level.umbrellaDevices )
		{
			if ( !isDefined( device ) || device.charges <= 0 )
				continue;
			if ( level.teamBased && self.pers["team"] != device.team )
				continue;
			if ( !level.teamBased && ( !isDefined( device.owner ) || self != device.owner ) )
				continue;
			if ( isDefined( eAttacker ) && isPlayer( eAttacker ) )
			{
				if ( level.teamBased && isDefined( eAttacker.pers["team"] ) && eAttacker.pers["team"] == device.team )
					continue;
				if ( !level.teamBased && isDefined( device.owner ) && eAttacker == device.owner )
					continue;
			}
			if ( distanceSquared( self.origin, device.origin ) > device.radius * device.radius )
				continue;
			device.charges--;
			if ( device.charges <= 0 )
				device thread umbrellaRemove();
			return;
		}
	}
	self [[ level.umbrellaPriorDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

umbrellaLifetime( seconds )
{
	self endon( "death" );
	level endon( "game_ended" );
	wait seconds;
	self umbrellaRemove();
}

umbrellaGameEnd()
{
	self endon( "death" );
	level waittill( "game_ended" );
	self umbrellaRemove();
}

watchUmbrellaOwner( device )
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
	foreach ( device in level.umbrellaDevices )
	{
		if ( isDefined( device ) && device != self )
			kept[ kept.size ] = device;
	}
	level.umbrellaDevices = kept;
	self delete();
}
