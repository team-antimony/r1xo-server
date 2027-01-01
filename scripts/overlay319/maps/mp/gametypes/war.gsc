// Clean-room Team Deathmatch (war) gametype.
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
	registerScoreLimitDvar( level.gameType, 75, 0, 50000 );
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
	if ( getDvarInt( "g_hardcore" ) )
		game[ "dialog" ][ "gametype" ] = "hc_" + game[ "dialog" ][ "gametype" ];
}

onStartGameType()
{
	setClientNameMode( "auto_change" );

	if ( !isDefined( game[ "switchedsides" ] ) )
		game[ "switchedsides" ] = false;

	if ( game[ "switchedsides" ] )
	{
		oldAttackers = game[ "attackers" ];
		oldDefenders = game[ "defenders" ];
		game[ "attackers" ] = oldDefenders;
		game[ "defenders" ] = oldAttackers;
	}

	setObjectiveText( "allies", &"OBJECTIVES_WAR" );
	setObjectiveText( "axis", &"OBJECTIVES_WAR" );

	if ( level.splitscreen )
	{
		setObjectiveScoreText( "allies", &"OBJECTIVES_WAR" );
		setObjectiveScoreText( "axis", &"OBJECTIVES_WAR" );
	}
	else
	{
		setObjectiveScoreText( "allies", &"OBJECTIVES_WAR_SCORE" );
		setObjectiveScoreText( "axis", &"OBJECTIVES_WAR_SCORE" );
	}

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

	allowed[ 0 ] = "war";
	allowed[ 1 ] = "airdrop_pallet";
	maps\mp\gametypes\_gameobjects::main( allowed );
}

getSpawnPoint()
{
	spawnteam = self.pers[ "team" ];
	if ( game[ "switchedsides" ] )
		spawnteam = getOtherTeam( spawnteam );

	if ( level.inGracePeriod )
	{
		spawnPoints = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( "mp_tdm_spawn_" + spawnteam + "_start" );
		spawnPoint = maps\mp\gametypes\_spawnlogic::getSpawnpoint_Random( spawnPoints );
		if ( !isDefined( spawnPoint ) )
		{
			spawnPoints = maps\mp\gametypes\_spawnlogic::getTeamSpawnPoints( spawnteam );
			spawnPoint = maps\mp\gametypes\_spawnlogic::getSpawnpoint_NearTeam( spawnPoints );
		}
	}
	else
	{
		spawnPoints = maps\mp\gametypes\_spawnlogic::getTeamSpawnPoints( spawnteam );
		spawnPoint = maps\mp\gametypes\_spawnlogic::getSpawnpoint_NearTeam( spawnPoints );
	}

	if ( !isDefined( spawnPoint ) )
		spawnPoint = maps\mp\gametypes\_spawnlogic::getSpawnpoint_Fallback( spawnteam );

	return spawnPoint;
}

onNormalDeath( victim, attacker, lifeId )
{
	// one point per kill, the unit the lobby's score limit uses
	attacker maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( attacker.pers[ "team" ], 1 );

	if ( game[ "state" ] == "postgame" && game[ "teamScores" ][ attacker.team ] > game[ "teamScores" ][ level.otherTeam[ attacker.team ] ] )
		attacker.finalKill = true;
}

onTimeLimit()
{
	if ( game[ "teamScores" ][ "allies" ] == game[ "teamScores" ][ "axis" ] )
		thread maps\mp\gametypes\_gamelogic::endGame( "tie", game[ "strings" ][ "time_limit_reached" ] );
	else if ( game[ "teamScores" ][ "allies" ] > game[ "teamScores" ][ "axis" ] )
		thread maps\mp\gametypes\_gamelogic::endGame( "allies", game[ "strings" ][ "time_limit_reached" ] );
	else
		thread maps\mp\gametypes\_gamelogic::endGame( "axis", game[ "strings" ][ "time_limit_reached" ] );
}
