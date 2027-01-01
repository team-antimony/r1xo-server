// Clean-room multiplayer spawn point placement & selection module.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\_utility;

init()
{
	level.spawnlogic_deaths = [];
	level.spawnlogic_spawnkills = [];
	level.players = [];
	level.grenades = [];
	level.pipebombs = [];
	level.turrets = [];
	level.teamSpawnPoints[ "axis" ] = [];
	level.teamSpawnPoints[ "allies" ] = [];
	level.spawnPoints = [];
}

addSpawnPoints( team, spawnPointName )
{
	newSpawnPoints = getSpawnpointArray( spawnPointName );
	if ( !newSpawnPoints.size )
		return;

	if ( !isDefined( level.teamSpawnPoints[ team ] ) )
		level.teamSpawnPoints[ team ] = [];

	for ( i = 0; i < newSpawnPoints.size; i++ )
	{
		sp = newSpawnPoints[ i ];
		if ( !isDefined( sp.inited ) )
		{
			sp spawnPointInit();
			level.spawnPoints[ level.spawnPoints.size ] = sp;
		}
		level.teamSpawnPoints[ team ][ level.teamSpawnPoints[ team ].size ] = sp;
	}
}

placeSpawnPoints( spawnPointName )
{
	spawnPoints = getSpawnpointArray( spawnPointName );
	for ( i = 0; i < spawnPoints.size; i++ )
		spawnPoints[ i ] spawnPointInit();
}

spawnPointInit()
{
	self.inited = true;
	if ( !isDefined( self.angles ) )
		self.angles = ( 0, 0, 0 );
	self.forward = anglesToForward( self.angles );
	self.sightTracePoint = self.origin + ( 0, 0, 50 );

	pos = playerPhysicsTrace( self.origin + ( 0, 0, 16 ), self.origin - ( 0, 0, 2000 ) );
	if ( isDefined( pos ) )
		self.origin = pos;

	self populateSpawnAlternates();

	if ( isDefined( level.spawnMins ) && isDefined( level.spawnMaxs ) )
	{
		if ( level.spawnMins == ( 0, 0, 0 ) && level.spawnMaxs == ( 0, 0, 0 ) )
		{
			level.spawnMins = self.origin;
			level.spawnMaxs = self.origin;
		}
		else
		{
			level.spawnMins = expandMins( level.spawnMins, self.origin );
			level.spawnMaxs = expandMaxs( level.spawnMaxs, self.origin );
		}
	}
}

populateSpawnAlternates()
{
	self.alternates = [];
	offsets = [];
	offsets[ 0 ] = ( 48, 0, 0 );
	offsets[ 1 ] = ( -48, 0, 0 );
	offsets[ 2 ] = ( 0, 48, 0 );
	offsets[ 3 ] = ( 0, -48, 0 );

	for ( i = 0; i < offsets.size; i++ )
	{
		candidate = self.origin + offsets[ i ];
		horiz = playerPhysicsTrace( self.origin + ( 0, 0, 16 ), candidate + ( 0, 0, 16 ) );
		if ( !isDefined( horiz ) || distanceSquared( horiz, candidate + ( 0, 0, 16 ) ) > 64 )
			continue;
		ground = playerPhysicsTrace( candidate + ( 0, 0, 16 ), candidate - ( 0, 0, 64 ) );
		if ( isDefined( ground ) && abs( ground[ 2 ] - self.origin[ 2 ] ) <= 32 )
			self.alternates[ self.alternates.size ] = ground;
	}
}

expandMins( mins, point )
{
	x = mins[ 0 ];
	y = mins[ 1 ];
	z = mins[ 2 ];
	if ( point[ 0 ] < x ) x = point[ 0 ];
	if ( point[ 1 ] < y ) y = point[ 1 ];
	if ( point[ 2 ] < z ) z = point[ 2 ];
	return ( x, y, z );
}

expandMaxs( maxs, point )
{
	x = maxs[ 0 ];
	y = maxs[ 1 ];
	z = maxs[ 2 ];
	if ( point[ 0 ] > x ) x = point[ 0 ];
	if ( point[ 1 ] > y ) y = point[ 1 ];
	if ( point[ 2 ] > z ) z = point[ 2 ];
	return ( x, y, z );
}

findBoxCenter( mins, maxs )
{
	return ( ( mins[ 0 ] + maxs[ 0 ] ) * 0.5, ( mins[ 1 ] + maxs[ 1 ] ) * 0.5, ( mins[ 2 ] + maxs[ 2 ] ) * 0.5 );
}

setMapCenterForReflections()
{
	if ( isDefined( level.mapCenter ) )
		setMapCenter( level.mapCenter );
}

getSpawnpointArray( classname )
{
	spawnPoints = getEntArray( classname, "classname" );
	if ( !isDefined( spawnPoints ) )
		return [];
	return spawnPoints;
}

getTeamSpawnPoints( team )
{
	if ( isDefined( level.teamSpawnPoints ) && isDefined( level.teamSpawnPoints[ team ] ) )
		return level.teamSpawnPoints[ team ];
	return [];
}

getSpawnpoint_Random( spawnpoints )
{
	if ( !isDefined( spawnpoints ) || !spawnpoints.size )
		return undefined;

	return spawnpoints[ randomInt( spawnpoints.size ) ];
}

getSpawnpoint_DM( spawnpoints )
{
	if ( !isDefined( spawnpoints ) || !spawnpoints.size )
		return undefined;

	best = spawnpoints[ 0 ];
	bestScore = -999999999;

	for ( i = 0; i < spawnpoints.size; i++ )
	{
		sp = spawnpoints[ i ];
		minEnemyDist = 999999999;
		foreach ( player in level.players )
		{
			if ( !isDefined( player ) || player == self || !isAlive( player ) )
				continue;
			d = distanceSquared( sp.origin, player.origin );
			if ( d < minEnemyDist )
				minEnemyDist = d;
		}
		score = minEnemyDist + randomFloat( 40000 );
		if ( isDefined( sp.lastSpawnTime ) && ( getTime() - sp.lastSpawnTime ) < 3000 )
			score -= 500000;

		if ( score > bestScore )
		{
			bestScore = score;
			best = sp;
		}
	}

	finalizeSpawnpointChoice( best );
	return best;
}

isFavoredSpawnpoint( sp, favoredspawnpoints )
{
	if ( !isDefined( favoredspawnpoints ) || !favoredspawnpoints.size )
		return false;
	for ( i = 0; i < favoredspawnpoints.size; i++ )
	{
		if ( favoredspawnpoints[ i ] == sp )
			return true;
	}
	return false;
}

getSpawnpoint_NearTeam( spawnpoints, favoredspawnpoints )
{
	if ( !isDefined( spawnpoints ) || !spawnpoints.size )
		return undefined;

	myTeam = self.pers[ "team" ];
	best = spawnpoints[ 0 ];
	bestScore = -999999999;

	for ( i = 0; i < spawnpoints.size; i++ )
	{
		sp = spawnpoints[ i ];
		minEnemyDist = 999999999;
		minFriendDist = 999999999;

		foreach ( player in level.players )
		{
			if ( !isDefined( player ) || player == self || !isAlive( player ) )
				continue;
			d = distanceSquared( sp.origin, player.origin );
			if ( level.teamBased && isDefined( player.pers[ "team" ] ) && player.pers[ "team" ] == myTeam )
			{
				if ( d < minFriendDist )
					minFriendDist = d;
			}
			else
			{
				if ( d < minEnemyDist )
					minEnemyDist = d;
			}
		}

		score = minEnemyDist - ( minFriendDist * 0.25 ) + randomFloat( 40000 );
		if ( isDefined( favoredspawnpoints ) && isFavoredSpawnpoint( sp, favoredspawnpoints ) )
			score += 2500000;
		if ( isDefined( sp.lastSpawnTime ) && ( getTime() - sp.lastSpawnTime ) < 3000 )
			score -= 500000;

		if ( score > bestScore )
		{
			bestScore = score;
			best = sp;
		}
	}

	finalizeSpawnpointChoice( best );
	return best;
}

getSpawnpoint_Fallback( team )
{
	if ( isDefined( team ) )
	{
		teamSpawns = getTeamSpawnPoints( team );
		if ( teamSpawns.size )
			return getSpawnpoint_Random( teamSpawns );
	}

	fallbacks = [];
	fallbacks[ 0 ] = "mp_tdm_spawn";
	fallbacks[ 1 ] = "mp_dm_spawn";
	fallbacks[ 2 ] = "mp_sd_spawn_attacker";
	fallbacks[ 3 ] = "mp_sd_spawn_defender";
	fallbacks[ 4 ] = "mp_cha_spawn_allies";
	fallbacks[ 5 ] = "mp_cha_spawn_axis";
	fallbacks[ 6 ] = "mp_clash_spawn";
	fallbacks[ 7 ] = "info_player_start";
	fallbacks[ 8 ] = "mp_global_intermission";

	for ( i = 0; i < fallbacks.size; i++ )
	{
		pts = getSpawnpointArray( fallbacks[ i ] );
		if ( pts.size )
		{
			sp = getSpawnpoint_Random( pts );
			if ( !isDefined( sp.inited ) )
				sp spawnPointInit();
			return sp;
		}
	}
	return undefined;
}

finalizeSpawnpointChoice( spawnpoint )
{
	if ( !isDefined( spawnpoint ) )
		return;

	time = getTime();
	self.lastSpawnPoint = spawnpoint;
	self.lastSpawnTime = time;
	spawnpoint.lastSpawnTime = time;
	spawnpoint.lastSpawnedPlayer = self;
}

spawnPerFrameUpdate()
{
}
