// Clean-room Chaos Team Deathmatch (cha) gametype for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\_utility;
#include maps\mp\gametypes\_hud_util;

main()
{
	if ( getDvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerRoundSwitchDvar( level.gameType, 0, 0, 9 );
	registerTimeLimitDvar( level.gameType, 10, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 100, 0, 50000 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = true;
	level.onStartGameType = ::onStartGameType;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onNormalDeath = ::onNormalDeath;
	level.onTimeLimit = ::onTimeLimit;

	game[ "dialog" ][ "gametype" ] = "tm_death";
}

onStartGameType()
{
	setClientNameMode( "auto_change" );

	if ( !isDefined( game[ "switchedsides" ] ) )
		game[ "switchedsides" ] = false;

	setObjectiveText( "allies", &"OBJECTIVES_WAR" );
	setObjectiveText( "axis", &"OBJECTIVES_WAR" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_WAR_SCORE" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_WAR_SCORE" );
	setObjectiveHintText( "allies", &"OBJECTIVES_WAR_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_WAR_HINT" );

	level.spawnMins = ( 0, 0, 0 );
	level.spawnMaxs = ( 0, 0, 0 );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_allies_start" );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_axis_start" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "allies", "mp_tdm_spawn" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "axis", "mp_tdm_spawn" );
	level.mapCenter = maps\mp\gametypes\_spawnlogic::findBoxCenter( level.spawnMins, level.spawnMaxs );
	setMapCenter( level.mapCenter );

	allowed = [];
	allowed[ allowed.size ] = "war";
	allowed[ allowed.size ] = "tdm";
	maps\mp\gametypes\_gameobjects::main( allowed );
}

getSpawnPoint()
{
	team = self.pers[ "team" ];
	if ( game[ "switchedsides" ] )
		team = getOtherTeam( team );

	if ( level.inGracePeriod )
	{
		starts = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( "mp_tdm_spawn_" + team + "_start" );
		if ( isDefined( starts ) && starts.size > 0 )
			return maps\mp\gametypes\_spawnlogic::getSpawnpoint_Random( starts );
	}

	points = maps\mp\gametypes\_spawnlogic::getTeamSpawnPoints( team );
	return maps\mp\gametypes\_spawnlogic::getSpawnpoint_NearTeam( points );
}

onNormalDeath( victim, attacker, lifeId )
{
	if ( !isDefined( attacker ) || !isPlayer( attacker ) )
		return;
	if ( !isDefined( attacker.pers ) || !isDefined( attacker.pers[ "team" ] ) )
		return;
	if ( isDefined( victim ) && isDefined( victim.pers ) && isDefined( victim.pers[ "team" ] ) )
	{
		if ( attacker.pers[ "team" ] == victim.pers[ "team" ] )
			return;
	}
	maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( attacker.pers[ "team" ], 1 );
}

onTimeLimit()
{
	allies = game[ "teamScores" ][ "allies" ];
	axis = game[ "teamScores" ][ "axis" ];
	if ( allies > axis )
		winner = "allies";
	else if ( axis > allies )
		winner = "axis";
	else
		winner = "tie";
	thread maps\mp\gametypes\_gamelogic::endGame( winner, game[ "strings" ][ "time_limit_reached" ] );
}
