#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
/*
	Borg / "machine legion" (engine gametype name "borg", 3.19 row 16 MPUI_BORG)

	OBJECTIVES_BORG: humans hold out against the machine legion; a human who is killed is assimilated and respawns
	as a machine (OBJECTIVES_BORG_SHORT "assimilate", _SHORT_2 "human time"). These are Infected's rules, so this
	file is this server's infect.gsc with the BORG texts: axis = the machines, allies = the humans. 3.19 gives the
	row the asym zone (common_gametype_asym: cyborg looks and powers, mp/asym*.csv); those are not used here, the
	machines play with their own class. Human time is not tracked (no score column for it in this library).
	The team rules (forced teams, first infected, conversion on any death, disconnects) are _r1_infect319.gsc's.
	infect.gsc's own description follows.

	Infected (engine gametype name "infect")

	Objective:  One player starts infected. An infected player who kills a
	            survivor converts them. Survivors win if any of them are still
	            alive when the time runs out.
	Map ends:   When every survivor has been converted, or the time limit is
	            reached.
	Respawning: No wait, near teammates.

	Why this file exists
	--------------------
	The client offers "infect" and the playlists carry 14 rows of it, but the
	IW4 gametype library this server runs has no infect.gsc, so the loader fell
	back to "dm". This is a native adaptation built on the same helpers war.gsc
	uses, so the spawn logic, the score and round dvars and the callback wiring
	are inherited rather than reimplemented.

	Teams: axis are the infected, allies the survivors. Using the team-based
	path rather than free-for-all is what gives the mode its team scores, its
	spawn selection and its end conditions for free.

	Conversion moves the player between teams the way _menus.gsc addToTeam
	does, which is the only place team, pers["team"] and sessionteam are all
	kept in step. Doing it by hand in one place here would drift from that.
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 5, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 0, 0, 5000 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 0 );

	level.teamBased = true;
	level.onStartGameType = ::onStartGameType;
	maps\mp\gametypes\_r1_infect319::inf_setup();

	game["dialog"]["gametype"] = "tm_death";
}


onStartGameType()
{
	setClientNameMode( "auto_change" );

	if ( !isdefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	setObjectiveText( "allies", &"OBJECTIVES_BORG" );
	setObjectiveText( "axis", &"OBJECTIVES_BORG" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_BORG" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_BORG" );
	setObjectiveHintText( "allies", &"OBJECTIVES_BORG_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_BORG_HINT" );

	level.spawnMins = ( 0, 0, 0 );
	level.spawnMaxs = ( 0, 0, 0 );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_allies_start" );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_axis_start" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "allies", "mp_tdm_spawn" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "axis", "mp_tdm_spawn" );

	level.mapCenter = maps\mp\gametypes\_spawnlogic::findBoxCenter( level.spawnMins, level.spawnMaxs );
	setMapCenter( level.mapCenter );

	allowed[0] = level.gameType;
	maps\mp\gametypes\_gameobjects::main( allowed );

	maps\mp\gametypes\_r1_infect319::inf_start();
}
