// 3.19 CHA (charge) team deathmatch: fixed team spawn sets, a short respawn
// shield, and score for a kill. Independent overlay implementation from the
// mode's catalogue row and observable rules.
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
	maps\mp\gametypes\_cha_protection::init();
	registerRoundSwitchDvar( level.gameType, 0, 0, 9 );
	registerTimeLimitDvar( level.gameType, 20, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 150, 0, 100000 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );
	level.teamBased = true;
	level.onStartGameType = ::onStartGameType;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onNormalDeath = ::onNormalDeath;
	game["dialog"]["gametype"] = "charge";
	if ( getDvarInt( "g_hardcore" ) )
		game["dialog"]["gametype"] = "hc_charge";
}

onStartGameType()
{
	setClientNameMode( "auto_change" );
	if ( !isDefined( game["switchedsides"] ) )
		game["switchedsides"] = false;
	setObjectiveText( "allies", &"OBJECTIVES_CHA" );
	setObjectiveText( "axis", &"OBJECTIVES_CHA" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_CHA" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_CHA" );
	setObjectiveHintText( "allies", &"OBJECTIVES_CHA_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_CHA_HINT" );
	level.spawnMins = ( 0, 0, 0 );
	level.spawnMaxs = ( 0, 0, 0 );
	level.chaSpawnSet = [];
	level.chaStartSet = [];
	teams = [];
	teams[0] = "allies";
	teams[1] = "axis";
	foreach ( team in teams )
	{
		spawnClass = "mp_cha_spawn_" + team;
		spawns = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( spawnClass );
		if ( !spawns.size )
		{
			spawnClass = "mp_tdm_spawn_" + team;
			spawns = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( spawnClass );
		}
		if ( !spawns.size )
			spawnClass = "mp_tdm_spawn_" + team + "_start";
		maps\mp\gametypes\_spawnlogic::addSpawnPoints( team, spawnClass );
		level.chaSpawnSet[team] = spawnClass;

		startClass = "mp_cha_spawn_" + team + "_start";
		starts = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( startClass );
		if ( !starts.size )
		{
			startClass = "mp_tdm_spawn_" + team + "_start";
			starts = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( startClass );
		}
		if ( !starts.size )
			startClass = spawnClass;
		maps\mp\gametypes\_spawnlogic::placeSpawnPoints( startClass );
		level.chaStartSet[team] = startClass;
		logPrint( "CHA;spawns;" + team + ";" + spawnClass + ";" + startClass + "\n" );
	}
	level.mapCenter = maps\mp\gametypes\_spawnlogic::findBoxCenter( level.spawnMins, level.spawnMaxs );
	setMapCenter( level.mapCenter );
	allowed[0] = level.gameType;
	allowed[1] = "airdrop_pallet";
	maps\mp\gametypes\_gameobjects::main( allowed );
}

getSpawnPoint()
{
	team = self.pers["team"];
	if ( game["switchedsides"] )
		team = getOtherTeam( team );
	spawnClass = level.chaSpawnSet[team];
	if ( level.inGracePeriod || !self.hasSpawned )
		spawnClass = level.chaStartSet[team];
	return maps\mp\gametypes\_spawnlogic::getSpawnpoint_Random(
		maps\mp\gametypes\_spawnlogic::getSpawnpointArray( spawnClass ) );
}

onNormalDeath( victim, attacker, lifeId )
{
	if ( !isDefined( attacker ) || !isDefined( attacker.pers["team"] ) )
		return;
	attacker maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( attacker.pers["team"], 1 );
	if ( game["state"] == "postgame" &&
	     game["teamScores"][attacker.team] > game["teamScores"][level.otherTeam[attacker.team]] )
		attacker.finalKill = true;
}
