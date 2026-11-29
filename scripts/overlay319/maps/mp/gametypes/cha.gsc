// From Ember Forge (EmberForge\managed\program\native\native-scripts.zip, maps/mp/gametypes/cha.gsc).
// Ember Forge project licence: LicenseRef-CODOL-Ember-NonCommercial-1.0 (this file carries no SPDX tag of its own);
// kept with attribution per the r1 Ember Forge reuse decision. Copied unchanged 2026-11-27.
// 3.19 row 15 cha / MPUI_CHA: "charge" team deathmatch on fixed team spawn sets with a spawn shield.
#include maps\mp\_utility;
#include maps\mp\gametypes\_hud_util;

// Ordinary Build164 CHA. Fixed team spawn sets and a bounded spawn shield;
// bot population and training policies remain owned by their separate modes.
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
	game["dialog"]["gametype"] = "tm_death";
	if ( getDvarInt( "g_hardcore" ) )
		game["dialog"]["gametype"] = "hc_" + game["dialog"]["gametype"];
	else if ( getDvarInt( "camera_thirdPerson" ) )
		game["dialog"]["gametype"] = "thirdp_" + game["dialog"]["gametype"];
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
	level.chaSpawnClass = [];
	level.chaStartClass = [];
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
		// addSpawnPoints rejects an empty required set. Never fall back to
		// both teams' dynamic NearTeam set when a fixed set is unavailable.
		maps\mp\gametypes\_spawnlogic::addSpawnPoints( team, spawnClass );
		level.chaSpawnClass[team] = spawnClass;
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
		level.chaStartClass[team] = startClass;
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
	spawnClass = level.chaSpawnClass[team];
	if ( level.inGracePeriod || !self.hasSpawned )
		spawnClass = level.chaStartClass[team];
	spawns = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( spawnClass );
	return maps\mp\gametypes\_spawnlogic::getSpawnpoint_Random( spawns );
}

onNormalDeath( victim, attacker, lifeId )
{
	attacker maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( attacker.pers["team"], 1 );
	if ( game["state"] == "postgame" && game["teamScores"][attacker.team] > game["teamScores"][level.otherTeam[attacker.team]] )
		attacker.finalKill = true;
}
