// Clean-room Predator / remote missile killstreak for CoD Online 3.19.
// Uses native server CameraLinkTo, ControlsLinkTo, VisionSetMissilecamForPlayer,
// ThermalVisionFOFOverlayOn/Off, and codol_remote_missile.c steering/boost.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\_utility;
#include common_scripts\utility;

init()
{
	mapname = getDvar( "mapname" );
	if ( mapname == "mp_suburbia" || mapname == "mp_mainstreet" )
	{
		level.missileRemoteLaunchVert = 7000;
		level.missileRemoteLaunchHorz = 10000;
		level.missileRemoteLaunchTargetDist = 2000;
	}
	else
	{
		level.missileRemoteLaunchVert = 14000;
		level.missileRemoteLaunchHorz = 7000;
		level.missileRemoteLaunchTargetDist = 1500;
	}

	precacheItem( "remotemissile_projectile_mp" );
	precacheString( &"MP_CIVILIAN_AIR_TRAFFIC" );

	level.rockets = [];
	level.missilesForSightTraces = [];
	level.killstreakFuncs[ "predator_missile" ] = ::tryUsePredatorMissile;
}

tryUsePredatorMissile( lifeId )
{
	if ( isDefined( level.civilianJetFlyBy ) )
	{
		self iPrintLnBold( &"MP_CIVILIAN_AIR_TRAFFIC" );
		return false;
	}

	if ( self isUsingRemote() )
		return false;

	self setUsingRemote( "remotemissile" );
	result = self maps\mp\killstreaks\_killstreaks::initRideKillstreak();
	if ( result != "success" )
	{
		if ( result != "disconnect" )
			self clearUsingRemote();
		return false;
	}

	level thread launchPredatorMissile( lifeId, self );
	return true;
}

collectValidSpawns()
{
	rawSpawns = getEntArray( "remoteMissileSpawn", "targetname" );
	validSpawns = [];
	foreach ( spawn in rawSpawns )
	{
		if ( !isDefined( spawn.target ) )
			continue;
		targetEnt = getEnt( spawn.target, "targetname" );
		if ( !isDefined( targetEnt ) )
			continue;
		spawn.targetEnt = targetEnt;
		spawn.validPlayers = [];
		spawn.spawnScore = 0;
		validSpawns[ validSpawns.size ] = spawn;
	}
	return validSpawns;
}

scoreEnemyForSpawns( player, spawns )
{
	bestDist = 999999999;
	bestSpawn = undefined;
	foreach ( spawn in spawns )
	{
		spawn.validPlayers[ spawn.validPlayers.size ] = player;
		dist = distance2D( spawn.targetEnt.origin, player.origin );
		if ( dist <= bestDist )
		{
			bestDist = dist;
			bestSpawn = spawn;
		}
	}
	if ( isDefined( bestSpawn ) )
		bestSpawn.spawnScore += 2;
}

getBestSpawnPoint( spawns )
{
	foreach ( player in level.players )
	{
		if ( !isReallyAlive( player ) || player == self )
			continue;
		if ( player.team == "spectator" )
			continue;
		if ( level.teamBased && player.team == self.team )
			continue;
		if ( player _hasPerk( "specialty_coldblooded" ) || player HasAbilityModifier( "modNoHelicopter" ) )
			continue;
		scoreEnemyForSpawns( player, spawns );
	}

	best = spawns[ 0 ];
	foreach ( spawn in spawns )
	{
		foreach ( enemy in spawn.validPlayers )
		{
			if ( bulletTracePassed( enemy.origin + ( 0, 0, 32 ), spawn.origin, false, enemy ) )
				spawn.spawnScore += 3;
		}
		if ( spawn.spawnScore > best.spawnScore || ( spawn.spawnScore == best.spawnScore && coinToss() ) )
			best = spawn;
	}
	return best;
}

computeLaunchVectors( player )
{
	out = spawnStruct();
	spawns = collectValidSpawns();
	if ( spawns.size > 0 )
	{
		chosen = player getBestSpawnPoint( spawns );
		dir = vectorNormalize( chosen.origin - chosen.targetEnt.origin );
		out.targetPos = chosen.targetEnt.origin;
		out.startPos = vector_multiply( dir, 14000 ) + out.targetPos;
		return out;
	}

	upVec = ( 0, 0, level.missileRemoteLaunchVert );
	forward = anglesToForward( player.angles );
	out.startPos = player.origin + upVec - ( forward * level.missileRemoteLaunchHorz );
	out.targetPos = player.origin + ( forward * level.missileRemoteLaunchTargetDist );
	return out;
}

launchPredatorMissile( lifeId, player )
{
	if ( !isDefined( player ) )
		return;

	vecs = computeLaunchVectors( player );
	rocket = magicBullet( "remotemissile_projectile_mp", vecs.startPos, vecs.targetPos, player );
	if ( !isDefined( rocket ) )
	{
		player clearUsingRemote();
		return;
	}

	rocket thread maps\mp\gametypes\_weapons::AddMissileToSightTraces( player.team );
	rocket thread watchRocketDamage();
	rocket.lifeId = lifeId;
	rocket.type = "remote";
	rocket.owner = player;

	ridePredatorMissile( player, rocket );
}

watchRocketDamage()
{
	self endon( "death" );
	self endon( "deleted" );
	self setCanDamage( true );
	for ( ;; )
		self waittill( "damage" );
}

ridePredatorMissile( player, rocket )
{
	player endon( "joined_team" );
	player endon( "joined_spectators" );
	player endon( "disconnect" );
	level endon( "game_ended" );

	if ( !isDefined( rocket ) )
	{
		player clearUsingRemote();
		return;
	}

	rocket thread cleanupRocketOnDeath();
	player thread cleanupOnGameEnded( rocket );
	player thread cleanupOnTeamChange( rocket );

	player visionSetMissilecamForPlayer( "black_bw", 0 );

	vision = "thermal_mp";
	if ( isDefined( game[ "thermal_vision" ] ) && game[ "thermal_vision" ] != "" )
		vision = game[ "thermal_vision" ];
	player visionSetMissilecamForPlayer( vision, 1.0 );
	player thread delayedFOFOverlay();
	player cameraLinkTo( rocket, "tag_origin" );
	player controlsLinkTo( rocket );

	if ( getDvarInt( "camera_thirdPerson" ) )
		player setThirdPersonDOF( false );

	rocket waittill( "death" );

	if ( isDefined( rocket ) )
		player maps\mp\_matchdata::logKillstreakEvent( "predator_missile", rocket.origin );

	player controlsUnlink();
	player freezeControlsWrapper( true );

	if ( !level.gameEnded || isDefined( player.finalKill ) )
		player thread staticFlash( 0.5 );

	wait( 0.5 );

	player thermalVisionFOFOverlayOff();
	player cameraUnlink();

	if ( getDvarInt( "camera_thirdPerson" ) )
		player setThirdPersonDOF( true );

	player clearUsingRemote();
}

delayedFOFOverlay()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "stopped_using_remote" );
	self endon( "joined_team" );
	self endon( "joined_spectators" );
	level endon( "game_ended" );
	wait( 0.15 );
	self thermalVisionFOFOverlayOn();
}

staticFlash( duration )
{
	self endon( "disconnect" );
	flash = newClientHudElem( self );
	flash.horzAlign = "fullscreen";
	flash.vertAlign = "fullscreen";
	flash setShader( "white", 640, 480 );
	flash.alpha = 0.65;
	flash.archived = true;
	flash.sort = 10;
	wait( duration );
	if ( isDefined( flash ) )
		flash destroy();
}

cleanupOnTeamChange( rocket )
{
	self endon( "stopped_using_remote" );
	self endon( "disconnect" );
	self waittill_any( "joined_team", "joined_spectators" );

	self thermalVisionFOFOverlayOff();
	self controlsUnlink();
	self cameraUnlink();
	if ( getDvarInt( "camera_thirdPerson" ) )
		self setThirdPersonDOF( true );
	self clearUsingRemote();
}

cleanupOnGameEnded( rocket )
{
	self endon( "stopped_using_remote" );
	self endon( "disconnect" );
	level waittill( "game_ended" );

	self thermalVisionFOFOverlayOff();
	self controlsUnlink();
	self cameraUnlink();
	if ( getDvarInt( "camera_thirdPerson" ) )
		self setThirdPersonDOF( true );
	self clearUsingRemote();
}

cleanupRocketOnDeath()
{
	entityNumber = self getEntityNumber();
	level.rockets[ entityNumber ] = self;
	self waittill( "death" );
	level.rockets[ entityNumber ] = undefined;
}
