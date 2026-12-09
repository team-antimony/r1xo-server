// Clean-room multiplayer global logic bootstrap.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.splitscreen = isSplitScreen();
	level.ps3 = ( getDvar( "ps3Game" ) == "true" );
	level.xenon = ( getDvar( "xenonGame" ) == "true" );
	level.console = ( level.ps3 || level.xenon );

	level.onlineGame = getDvarInt( "onlinegame" );
	level.rankedMatch = ( !level.onlineGame || !getDvarInt( "xblive_privatematch" ) );

	level.script = toLower( getDvar( "mapname" ) );
	level.gametype = toLower( getDvar( "g_gametype" ) );

	level.otherTeam[ "allies" ] = "axis";
	level.otherTeam[ "axis" ] = "allies";

	level.teamBased = false;
	level.objectiveBased = false;
	level.endGameOnTimeLimit = true;
	level.showingFinalKillcam = false;
	level.tiSpawnDelay = getDvarInt( "scr_tispawndelay" );

	if ( !isDefined( level.tweakablesInitialized ) )
		maps\mp\gametypes\_tweakables::init();

	precacheString( &"MP_HALFTIME" );
	precacheString( &"MP_OVERTIME" );
	precacheString( &"MP_ROUNDEND" );
	precacheString( &"MP_INTERMISSION" );
	precacheString( &"MP_SWITCHING_SIDES" );
	precacheString( &"MP_FRIENDLY_FIRE_WILL_NOT" );
	precacheString( &"PLATFORM_REVIVE" );
	precacheString( &"MP_OBITUARY_NEUTRAL" );
	precacheString( &"MP_OBITUARY_FRIENDLY" );
	precacheString( &"MP_OBITUARY_ENEMY" );

	if ( level.splitscreen )
		precacheString( &"MP_ENDED_GAME" );
	else
		precacheString( &"MP_HOST_ENDED_GAME" );

	level.halftimeType = "halftime";
	level.halftimeSubCaption = &"MP_SWITCHING_SIDES";
	level.lastStatusTime = 0;
	level.wasWinning = "none";
	level.lastSlowProcessFrame = 0;

	level.placement[ "allies" ] = [];
	level.placement[ "axis" ] = [];
	level.placement[ "all" ] = [];

	level.postRoundTime = 5.0;
	level.playersLookingForSafeSpawn = [];

	registerDvars();

	precacheModel( "vehicle_mig29_desert" );
	precacheModel( "projectile_cbu97_clusterbomb" );
	precacheModel( "tag_origin" );

	level.fx_airstrike_afterburner = loadFx( "fire/jet_afterburner" );
	level.fx_airstrike_contrail = loadFx( "smoke/jet_contrail" );

	level.teamCount[ "allies" ] = 0;
	level.teamCount[ "axis" ] = 0;
	level.teamCount[ "spectator" ] = 0;

	level.aliveCount[ "allies" ] = 0;
	level.aliveCount[ "axis" ] = 0;
	level.aliveCount[ "spectator" ] = 0;

	level.livesCount[ "allies" ] = 0;
	level.livesCount[ "axis" ] = 0;
	level.oneLeftTime = [];

	level.hasSpawned[ "allies" ] = 0;
	level.hasSpawned[ "axis" ] = 0;
}

registerDvars()
{
	makeDvarServerInfo( "ui_bomb_timer", 0 );
	makeDvarServerInfo( "ui_danger_team", "" );
	// CoDOL: makeDvarServerInfo flags existing dvars without resetting prior match values.
	setDvar( "ui_bomb_timer", 0 );
	setDvar( "ui_danger_team", "" );
	makeDvarServerInfo( "camera_thirdPerson", getDvarInt( "scr_thirdPerson" ) );
}

SetupCallbacks()
{
	level.onXPEvent = ::onXPEvent;

	level.getSpawnPoint = ::blank;
	level.onSpawnPlayer = ::blank;
	level.onRespawnDelay = ::blank;

	level.onTimeLimit = maps\mp\gametypes\_gamelogic::default_onTimeLimit;
	level.onHalfTime = maps\mp\gametypes\_gamelogic::default_onHalfTime;
	level.onDeadEvent = maps\mp\gametypes\_gamelogic::default_onDeadEvent;
	level.onOneLeftEvent = maps\mp\gametypes\_gamelogic::default_onOneLeftEvent;

	level.onPrecacheGametype = ::blank;
	level.onStartGameType = ::blank;
	level.onPlayerKilled = ::blank;

	level.autoassign = maps\mp\gametypes\_menus::menuAutoAssign;
	level.spectator = maps\mp\gametypes\_menus::menuSpectator;
	level.class = maps\mp\gametypes\_menus::menuClass;
	level.allies = maps\mp\gametypes\_menus::menuAllies;
	level.axis = maps\mp\gametypes\_menus::menuAxis;
}

blank( arg1, arg2, arg3, arg4, arg5, arg6, arg7, arg8, arg9, arg10 )
{
}

onXPEvent( event )
{
	self thread maps\mp\gametypes\_rank::giveRankXP( event );
}
