// Portable Radar (portable_radar_mp) & Pulse Radar Grenade (radar_grenade_mp).
// Re-engineered from IW5 _portable_radar.gsc and BO2 _sensor_grenade.gsc for CoDOL 3.19.
#include maps\mp\_utility;
#include common_scripts\utility;

init()
{
	if ( isDefined( level.portableRadars ) )
		return;
	level.portableRadars = [];

	level.portableRadarModel = pickMountedModel( "weapon_radar weapon_jammer com_plasticcase_friendly" );
	if ( isDefined( level.portableRadarModel ) )
		precacheModel( level.portableRadarModel );
	precacheShader( "compassping_enemy" );

	setDvarIfUninitialized( "scr_portableRadarRadius", 512 );
	setDvarIfUninitialized( "scr_portableRadarDuration", 45 );
	setDvarIfUninitialized( "scr_radarGrenadeRadius", 750 );
	setDvarIfUninitialized( "scr_radarGrenadeDuration", 10 );

	level thread onConnect();
}

pickMountedModel( list )
{
	models = strTok( list, " " );
	for ( i = 0; i < models.size; i++ )
	{
		if ( codol_isModelMounted( models[i] ) )
			return models[i];
	}
	return "com_plasticcase_friendly";
}

onConnect()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread monitorUse();
	}
}

monitorUse()
{
	self notify( "codol_radar_monitor" );
	self endon( "codol_radar_monitor" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	for ( ;; )
	{
		self waittill( "grenade_fire", missile, weapon );
		if ( !isDefined( missile ) || !isDefined( weapon ) )
			continue;
		family = maps\mp\gametypes\_weapons::equipmentFamily( weapon );
		if ( family == "portable_radar_mp" || weapon == "portable_radar" )
			missile thread deployPortableRadar( self, weapon );
		else if ( family == "radar_grenade_mp" )
			missile thread deployRadarGrenade( self );
	}
}

deployPortableRadar( owner, weapon )
{
	self endon( "death" );
	level endon( "game_ended" );
	self waittill( "stationary" );
	if ( !isDefined( owner ) || !isAlive( owner ) )
	{
		self delete();
		return;
	}

	trace = bulletTrace( self.origin + ( 0, 0, 8 ), self.origin - ( 0, 0, 48 ), false, self );
	origin = self.origin;
	if ( trace["fraction"] < 1.0 )
		origin = trace["position"];

	if ( isDefined( owner.deployedPortableRadar ) )
		destroyRadar( owner.deployedPortableRadar );

	device = spawn( "script_model", origin );
	device setModel( level.portableRadarModel );
	device.owner = owner;
	device.team = owner.pers["team"];
	device.weaponName = weapon;
	device.health = 999999;
	device.maxhealth = 100;
	device.damageTaken = 0;
	device setCanDamage( 1 );

	owner.deployedPortableRadar = device;
	level.portableRadars[level.portableRadars.size] = device;

	device thread radarSweepLoop();
	device thread radarDamageLoop();
	device thread radarPickupLoop();
	device thread radarLifetime( getDvarInt( "scr_portableRadarDuration" ) );
	owner thread radarWatchOwner( device );
	level thread radarWatchEnd( device );
	self delete();
}

radarSweepLoop()
{
	self endon( "death" );
	level endon( "game_ended" );

	radius = getDvarInt( "scr_portableRadarRadius" );
	if ( radius <= 0 )
		radius = 512;
	radiusSq = radius * radius;

	for ( ;; )
	{
		self playSound( "sentry_gun_beep" );
		pulseRadarAt( self.origin, self.owner, self.team, radiusSq, false, 1.15 );
		wait 1.25;
	}
}

pulseRadarAt( origin, owner, team, radiusSq, requireLOS, pingDuration )
{
	if ( !isDefined( owner ) )
		return;

	foreach ( player in level.players )
	{
		if ( !isDefined( player ) || !isAlive( player ) || player == owner )
			continue;
		if ( level.teamBased && player.pers["team"] == team )
			continue;
		if ( player _hasPerk( "specialty_coldblooded" ) || player _hasPerk( "specialty_gpsjammer" ) )
			continue;
		if ( distanceSquared( origin, player.origin ) > radiusSq )
			continue;
		if ( requireLOS && !sightTracePassed( origin + ( 0, 0, 12 ), player.origin + ( 0, 0, 32 ), false, player ) )
			continue;

		level thread spawnTempPing( player.origin, owner, team, pingDuration );
	}
}

spawnTempPing( pos, owner, team, duration )
{
	if ( level.teamBased )
	{
		name = "pradar_" + getTime() + "_" + randomInt( 99999 );
		obj = maps\mp\gametypes\_objpoints::createTeamObjpoint( name, pos, team, "compassping_enemy", 0.9, 1.0 );
		if ( !isDefined( obj ) )
			return;
		level waittill_any_timeout( duration, "game_ended" );
		if ( isDefined( obj ) )
			maps\mp\gametypes\_objpoints::deleteObjPoint( obj );
		return;
	}

	if ( !isDefined( owner ) )
		return;
	owner thread spawnClientRadarPing( pos, duration );
}

spawnClientRadarPing( pos, duration )
{
	self endon( "disconnect" );
	elem = newClientHudElem( self );
	elem.x = pos[0];
	elem.y = pos[1];
	elem.z = pos[2];
	elem.alpha = 0.9;
	elem.archived = false;
	elem setShader( "compassping_enemy", level.objPointSize, level.objPointSize );
	elem setWayPoint( true, true );
	level waittill_any_timeout( duration, "game_ended" );
	if ( isDefined( elem ) )
		elem destroy();
}

radarDamageLoop()
{
	self endon( "death" );
	for ( ;; )
	{
		self waittill( "damage", amount, attacker, direction, point, mod, model, tag, part, flags, weapon );
		if ( isDefined( attacker ) && !maps\mp\gametypes\_weapons::friendlyFireCheck( self.owner, attacker ) )
			continue;
		if ( mod == "MOD_MELEE" )
			self.damageTaken += self.maxhealth;
		self.damageTaken += amount;
		if ( isDefined( attacker ) && isPlayer( attacker ) )
			attacker maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "standard" );
		if ( self.damageTaken >= self.maxhealth )
		{
			destroyRadar( self );
			return;
		}
	}
}

radarPickupLoop()
{
	pickedUp = self maps\mp\equipment\_pickup::waitForPickup( self, self.owner, self.weaponName, &"MP_PICKUP_PORTABLE_RADAR" );
	if ( isDefined( pickedUp ) && pickedUp )
		destroyRadar( self );
}

radarLifetime( seconds )
{
	self endon( "death" );
	level endon( "game_ended" );
	if ( seconds <= 0 )
		seconds = 45;
	wait seconds;
	destroyRadar( self );
}

radarWatchOwner( device )
{
	device endon( "death" );
	self waittill_any( "disconnect", "joined_team", "joined_spectators", "spawned_player" );
	destroyRadar( device );
}

radarWatchEnd( device )
{
	device endon( "death" );
	level waittill( "game_ended" );
	destroyRadar( device );
}

destroyRadar( device )
{
	if ( !isDefined( device ) || isDefined( device.r1Destroying ) )
		return;
	device.r1Destroying = true;
	device maps\mp\equipment\_pickup::close();
	level thread destroyRadarDetached( device );
}

destroyRadarDetached( device )
{
	if ( !isDefined( device ) )
		return;
	if ( isDefined( device.owner ) && isDefined( device.owner.deployedPortableRadar ) && device.owner.deployedPortableRadar == device )
		device.owner.deployedPortableRadar = undefined;
	device notify( "death" );
	device delete();

	remaining = [];
	foreach ( item in level.portableRadars )
	{
		if ( isDefined( item ) )
			remaining[remaining.size] = item;
	}
	level.portableRadars = remaining;
}

deployRadarGrenade( owner )
{
	self endon( "death" );
	level endon( "game_ended" );

	result = self waittill_any_return( "stationary", "explode" );
	if ( !isDefined( owner ) )
		return;
	pos = self.origin;
	team = owner.pers["team"];

	radius = getDvarInt( "scr_radarGrenadeRadius" );
	if ( radius <= 0 )
		radius = 750;
	duration = getDvarInt( "scr_radarGrenadeDuration" );
	if ( duration <= 0 )
		duration = 10;

	level thread runRadarGrenadePulse( pos, owner, team, radius * radius, duration );
}

runRadarGrenadePulse( pos, owner, team, radiusSq, duration )
{
	level endon( "game_ended" );
	endTime = getTime() + duration * 1000;
	while ( getTime() < endTime && isDefined( owner ) )
	{
		if ( level.teamBased && owner.pers["team"] != team )
			break;
		if ( owner.sessionteam == "spectator" )
			break;
		pulseRadarAt( pos, owner, team, radiusSq, true, 1.15 );
		wait 1.25;
	}
}
