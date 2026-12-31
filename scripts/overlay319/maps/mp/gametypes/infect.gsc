#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
/*
	Infected (engine gametype name "infect", 3.19 row 11 MPUI_INFECTION)

	3.19 overlay copy of the 1.1.1.13 infect.gsc. The team rules (forced teams, first infected, conversion on any
	death, disconnect handling, team scores = team sizes) are in _r1xo_infect319.gsc, shared with borg.gsc.
	Time limit 10 is 3.19's default_mp_gamesettings.cfg scr_infect_timelimit (rounds 1, wins 1, unlimited lives).

	Objective:  One player starts infected. An infected player who kills a
	            survivor converts them. Survivors win if any of them are still
	            alive when the time runs out.
	Map ends:   When every survivor has been converted, or the time limit is
	            reached.
	Respawning: No wait, near teammates.
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 10, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 0, 0, 5000 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 0 );

	level.teamBased = true;
	level.onStartGameType = ::onStartGameType;
	maps\mp\gametypes\_r1xo_infect319::inf_setup();

	game["dialog"]["gametype"] = "tm_death";
}


onStartGameType()
{
	setClientNameMode( "auto_change" );

	if ( !isdefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	// 3.19 has no OBJECTIVES_INFECT strings; the WAR texts are the base file's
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

	allowed[0] = level.gameType;
	maps\mp\gametypes\_gameobjects::main( allowed );

	maps\mp\gametypes\_r1xo_infect319::inf_start();
}
