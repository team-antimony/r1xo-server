// Clean-room bouncing betty proximity mine module for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	precacheEffects();
	level.r1xo_bettyMines = [];
	level thread watchConnections();
}

precacheEffects()
{
	if ( isDefined( level.r1xo_bettyPrecached ) )
		return;
	level.r1xo_bettyPrecached = true;
	level.r1xo_bettyBlastFx = loadfx( "explosions/grenadeExp_metal" );
	level.r1xo_bettyLaunchFx = loadfx( "dust/dust_spiral_runner" );
	level.r1xo_bettyGlowFx = loadfx( "misc/light_c4_blink" );
}

watchConnections()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread trackEquipmentThrows();
	}
}

trackEquipmentThrows()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "grenade_fire", proj, weaponName );
		if ( !isDefined( proj ) || !isDefined( weaponName ) )
			continue;
		if ( !isBettyWeapon( weaponName ) )
			continue;
		self thread armThrownMine( proj, weaponName );
	}
}

isBettyWeapon( weaponName )
{
	return weaponName == "bouncingbetty_mp" || isSubStr( weaponName, "bouncingbetty" );
}

armThrownMine( proj, weaponName )
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	proj endon( "death" );

	proj waittill( "missile_stuck" );
	if ( !isDefined( proj ) )
		return;

	mine = proj spawnMine( "weapon_bouncing_betty" );
	mine.owner = self;
	mine.team = self.pers[ "team" ];
	mine.weaponName = weaponName;
	mine.explosionRadius = 220;
	mine.explosionInnerDamage = 180;
	mine.explosionOuterDamage = 55;
	mine.isBettyMine = true;

	registerOwnerMine( self, mine );
	mine thread monitorDamage();
	mine thread monitorOwnerState();
	mine thread monitorProximity();
}

spawnMine( modelName )
{
	pos = self.origin;
	ang = self.angles;
	mine = spawn( "script_model", pos );
	if ( isDefined( modelName ) && modelName != "" )
		mine setModel( modelName );
	mine.angles = ( 0, ang[ 1 ], 0 );
	mine.origin = pos;
	mine.health = 100;
	mine setCanDamage( true );
	if ( isDefined( self ) && self != mine )
		self delete();
	return mine;
}

registerOwnerMine( owner, mine )
{
	if ( !isDefined( owner.r1xo_betties ) )
		owner.r1xo_betties = [];

	kept = [];
	for ( i = 0; i < owner.r1xo_betties.size; i++ )
	{
		if ( isDefined( owner.r1xo_betties[ i ] ) )
			kept[ kept.size ] = owner.r1xo_betties[ i ];
	}
	while ( kept.size >= 2 )
	{
		oldest = kept[ 0 ];
		destroy( oldest );
		nextKept = [];
		for ( j = 1; j < kept.size; j++ )
			nextKept[ nextKept.size ] = kept[ j ];
		kept = nextKept;
	}
	kept[ kept.size ] = mine;
	owner.r1xo_betties = kept;
	level.r1xo_bettyMines[ level.r1xo_bettyMines.size ] = mine;
}

monitorOwnerState()
{
	self endon( "death" );
	self endon( "betty_removed" );
	owner = self.owner;
	if ( !isDefined( owner ) )
		return;
	owner waittill_any( "disconnect", "joined_team", "joined_spectators" );
	destroy( self );
}

monitorDamage()
{
	self endon( "death" );
	self endon( "betty_removed" );
	for ( ;; )
	{
		self waittill( "damage", amount, attacker, dir, point, mod );
		if ( !isDefined( self ) )
			return;
		if ( isDefined( self.owner ) && isDefined( attacker ) && attacker != self.owner )
		{
			if ( level.teamBased && isDefined( attacker.pers ) && isDefined( attacker.pers[ "team" ] ) )
			{
				if ( attacker.pers[ "team" ] == self.team )
					continue;
			}
		}
		if ( isDefined( mod ) && mod == "MOD_MELEE" )
		{
			destroy( self );
			return;
		}
		self thread blastMine( attacker );
		return;
	}
}

monitorProximity()
{
	self endon( "death" );
	self endon( "betty_removed" );
	level endon( "game_ended" );

	wait 0.65;
	for ( ;; )
	{
		wait 0.05;
		if ( !isDefined( self ) )
			return;
		if ( isDefined( self.triggered ) && self.triggered )
			return;
		if ( hasHostileNearby( self ) )
		{
			self.triggered = true;
			self playSound( "mine_betty_click" );
			wait 0.25;
			if ( !isDefined( self ) )
				return;
			self jumpMine();
			if ( !isDefined( self ) )
				return;
			self blastMine( self.owner );
			return;
		}
	}
}

hasHostileNearby( mine )
{
	players = level.players;
	if ( !isDefined( players ) )
		return false;
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( !isDefined( p ) || !isAlive( p ) )
			continue;
		if ( isDefined( p.sessionstate ) && p.sessionstate != "playing" )
			continue;
		if ( isDefined( mine.owner ) && p == mine.owner )
			continue;
		if ( level.teamBased && isDefined( mine.team ) && isDefined( p.pers ) && isDefined( p.pers[ "team" ] ) )
		{
			if ( p.pers[ "team" ] == mine.team )
				continue;
		}
		if ( distanceSquared( mine.origin, p.origin ) <= 14400 )
			return true;
	}
	return false;
}

jumpMine()
{
	self endon( "death" );
	self endon( "betty_removed" );
	precacheEffects();
	if ( isDefined( level.r1xo_bettyLaunchFx ) )
		playFX( level.r1xo_bettyLaunchFx, self.origin );
	self playSound( "mine_betty_spin" );
	self moveZ( 58, 0.35, 0.05, 0.15 );
	self rotateYaw( 540, 0.35 );
	wait 0.35;
}

blastMine( attacker )
{
	if ( !isDefined( self ) )
		return;
	precacheEffects();
	origin = self.origin;
	radius = 220;
	innerDmg = 180;
	outerDmg = 55;
	if ( isDefined( self.explosionRadius ) )
		radius = self.explosionRadius;
	if ( isDefined( self.explosionInnerDamage ) )
		innerDmg = self.explosionInnerDamage;
	if ( isDefined( self.explosionOuterDamage ) )
		outerDmg = self.explosionOuterDamage;
	if ( !isDefined( attacker ) )
		attacker = self.owner;

	if ( isDefined( level.r1xo_bettyBlastFx ) )
		playFX( level.r1xo_bettyBlastFx, origin );
	self playSound( "grenade_explode_metal" );
	if ( isDefined( attacker ) )
		self radiusDamage( origin, radius, innerDmg, outerDmg, attacker, "MOD_EXPLOSIVE", "bouncingbetty_mp" );
	else
		self radiusDamage( origin, radius, innerDmg, outerDmg );
	destroy( self );
}

takeOver( newOwner )
{
	if ( !isDefined( self ) || !isDefined( newOwner ) )
		return;
	self.owner = newOwner;
	if ( isDefined( newOwner.pers ) && isDefined( newOwner.pers[ "team" ] ) )
		self.team = newOwner.pers[ "team" ];
}

destroy( mine )
{
	if ( !isDefined( mine ) )
		return;
	mine notify( "betty_removed" );
	mine delete();
}

damageHeightPassed( inflictor, victim )
{
	if ( !isDefined( inflictor ) || !isDefined( victim ) )
		return true;
	if ( !isDefined( inflictor.isBettyMine ) || !inflictor.isBettyMine )
		return true;
	stance = victim getStance();
	if ( stance == "prone" )
	{
		dz = inflictor.origin[ 2 ] - victim.origin[ 2 ];
		if ( dz > 24 )
			return false;
	}
	return true;
}
