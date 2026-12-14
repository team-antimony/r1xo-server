// Molotov persistent fire area for multiplayer. The qualified native projectile
// owns the fuse and missile; this module owns the burning ground left after
// detonation.
//
// Independent overlay implementation. The defaults and dvar bounds are local
// server policy, not values recovered from a third-party script.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\mp\_utility;
#include common_scripts\utility;

init()
{
	if ( isDefined( level.molotovFields ) )
		return;
	level.molotovFields = [];
	level.molotovStopped = false;
	level.molotovFireFx = loadFx( "weapon/grenade/fx_molotov_mp" );
	level.molotovSeconds = max( 0, min( 60, getIntProperty( "scr_molotovDuration", 6 ) ) );
	level.molotovDamage = max( 0, min( 1000, getIntProperty( "scr_molotovDamage", 25 ) ) );
	level.molotovRadius = max( 0, min( 2048, getIntProperty( "scr_molotovRadius", 150 ) ) );
	level.molotovHeight = max( 0, min( 256, getIntProperty( "scr_molotovHeight", 72 ) ) );
	codolprintln( "codol_molotov stage=initialized duration=" + level.molotovSeconds +
		" damage=" + level.molotovDamage + " radius=" + level.molotovRadius +
		" height=" + level.molotovHeight );
	level thread watchPlayers();
	level thread watchGameEnd();
}

watchPlayers()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread watchThrows();
	}
}

watchThrows()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "grenade_fire", missile, weapon );
		codolprintln( "codol_molotov stage=grenade_fire time=" + getTime() + " weapon=" + weapon );
		if ( maps\mp\gametypes\_weapons::equipmentFamily( weapon ) != "molotovcocktail_mp" )
			continue;
		codolprintln( "codol_molotov stage=launched time=" + getTime() + " weapon=" + weapon );
		level thread trackMissile( missile, self, weapon );
	}
}

trackMissile( missile, owner, weapon )
{
	level endon( "game_ended" );
	// A queued explosion and a missile death can both be delivered in one
	// frame. Resolve the explosion attempt first; a death without an explosion
	// retires the pending waiter after a scheduling turn.
	pending = spawnStruct();
	pending endon( "cancelled" );
	level thread discardMissile( missile, pending );
	missile waittill( "explode", position );
	pending notify( "resolved" );
	codolprintln( "codol_molotov stage=exploded time=" + getTime() + " position=" + position );

	if ( !isDefined( position ) || !isDefined( owner ) || !isDefined( owner.team ) ||
	     level.molotovStopped || codol_isPointInWater( position ) ||
	     level.molotovSeconds == 0 || level.molotovRadius == 0 || level.molotovHeight == 0 )
	{
		codolprintln( "codol_molotov stage=area_rejected" );
		return;
	}

	field = spawnStruct();
	field.owner = owner;
	field.team = owner.team;
	field.weapon = weapon;
	field.origin = position;
	field.expires = getTime() + 1000 * level.molotovSeconds;
	field.inflictor = spawn( "script_model", position );
	field.inflictor.startTime = getTime();
	field.inflictor.birthtime = field.inflictor.startTime;
	field.fx = spawnFx( level.molotovFireFx, position );
	triggerFx( field.fx );
	level.molotovFields[ level.molotovFields.size ] = field;
	codolprintln( "codol_molotov stage=area_created time=" + getTime() + " position=" + position );
	level thread burnField( field );
}

discardMissile( missile, pending )
{
	level endon( "game_ended" );
	pending endon( "resolved" );
	missile waittill( "death" );
	wait .05;
	codolprintln( "codol_molotov stage=death_without_explosion time=" + getTime() );
	pending notify( "cancelled" );
}

burnField( field )
{
	nextTick = getTime();
	while ( !level.molotovStopped && !isDefined( field.removed ) &&
	        getTime() < field.expires && isDefined( field.owner ) &&
	        field.owner.team == field.team )
	{
		if ( getTime() >= nextTick )
		{
			nextTick = getTime() + 1000;
			foreach ( player in getEntArray( "player", "classname" ) )
			{
				if ( !isAlive( player ) || player.sessionstate != "playing" ||
				     abs( player.origin[2] - field.origin[2] ) > level.molotovHeight ||
				     distanceSquared( player.origin, field.origin ) > level.molotovRadius * level.molotovRadius )
					continue;
				if ( level.friendlyfire == 0 && player != field.owner && level.teambased && player.team == field.team )
					continue;
				if ( !bulletTracePassed( field.origin + ( 0, 0, 8 ), player.origin + ( 0, 0, 40 ), false, player ) )
					continue;
				if ( level.molotovDamage > 0 )
					player DoDamage( level.molotovDamage, field.origin, field.owner,
						field.inflictor, 0, "MOD_EXPLOSIVE", 0, field.weapon );
			}
		}
		wait .1;
	}
	closeField( field );
}

closeField( field )
{
	if ( isDefined( field.removed ) )
		return;
	field.removed = true;
	codolprintln( "codol_molotov stage=area_removed time=" + getTime() + " deadline=" + field.expires );
	if ( isDefined( field.fx ) )
		field.fx delete();
	if ( isDefined( field.inflictor ) )
		field.inflictor delete();
	remaining = [];
	foreach ( other in level.molotovFields )
		if ( other != field )
			remaining[ remaining.size ] = other;
	level.molotovFields = remaining;
}

watchGameEnd()
{
	level waittill( "game_ended" );
	level.molotovStopped = true;
	fields = level.molotovFields;
	foreach ( field in fields )
		closeField( field );
}
