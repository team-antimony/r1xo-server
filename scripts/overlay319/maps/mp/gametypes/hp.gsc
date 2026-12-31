#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	Hardpoint (engine gametype name "hp", 3.19 row 10 MPUI_HARDPOINT)

	Objective:  OBJECTIVES_HP: hold the hardpoint. A team scores 1 point a second while it has players in the zone
	            and the other team has none; a zone with both teams in it is contested and scores for nobody.
	Map ends:   Score limit (scr_hp_scorelimit, 250) or time limit (scr_hp_timelimit, 10).
	Zones:      The map's own 3.19 hardpoint entities: trigger_multiple "hp_trigger" (script_index = order, target =
	            the "hp_lines_<n>" outline brush), plus the "hp_hardpoint" laptop models. Every zone is up for
	            scr_hp_zoneDuration seconds (60), in script_index order; scr_hp_random 1 picks them at random.
	            A map with no hp_trigger falls back to its koth "radiotrigger" triggers, and one with neither ends
	            the game with an error message in the log (no zones are made up).
	Spawns:     tdm spawns (3.19 maps carry no mp_hp_spawn), chosen away from the zone owner's enemies.

	Written for this library rather than ported line by line: H1's hp.gsc (COD-GSC-Source H1-GSC, the IW-family
	reference) drives its HUD through omnvars and gameobject features (canContestClaim, onUncontested,
	ui_hardpoint) this server does not have. The rules (1 point a second, 60 s zones, contested = no score, fixed
	order unless random) follow it. Touches are counted twice a second, not every frame.
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 10, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 250, 0, 5000 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = true;
	level.hpZoneDuration = r1m_dvarInt( "scr_hp_zoneDuration", 60 );
	level.hpRandom = r1m_dvarInt( "scr_hp_random", 0 );

	level.onPrecacheGameType = ::onPrecacheGameType;
	level.onStartGameType = ::onStartGameType;
	level.getSpawnPoint = ::getSpawnPoint;

	game["dialog"]["gametype"] = "headquarters";
}

onPrecacheGameType()
{
	precacheShader( "waypoint_captureneutral" );
	precacheShader( "waypoint_capture" );
	precacheShader( "waypoint_defend" );
	precacheShader( "waypoint_targetneutral" );
}

onStartGameType()
{
	setClientNameMode( "auto_change" );

	if ( !isDefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	setObjectiveText( "allies", &"OBJECTIVES_HP" );
	setObjectiveText( "axis", &"OBJECTIVES_HP" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_HP" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_HP" );
	setObjectiveHintText( "allies", &"OBJECTIVES_HP_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_HP_HINT" );

	r1m_setupTDMSpawns();

	allowed[0] = "hp";
	maps\mp\gametypes\_gameobjects::main( allowed );

	maps\mp\gametypes\_rank::registerScoreInfo( "kill", 50 );
	maps\mp\gametypes\_rank::registerScoreInfo( "headshot", 50 );
	maps\mp\gametypes\_rank::registerScoreInfo( "assist", 10 );
	maps\mp\gametypes\_rank::registerScoreInfo( "hp_hold", 5 );

	level thread hp_main();
}

getSpawnPoint()
{
	return r1m_getSpawnPointTDM();
}

hp_findZones()
{
	zones = [];
	trigs = getEntArray( "hp_trigger", "targetname" );
	if ( !trigs.size )
		trigs = getEntArray( "radiotrigger", "targetname" );

	// order by script_index (missing = after the numbered ones, map order)
	sorted = [];
	foreach ( t in trigs )
	{
		idx = 1000 + sorted.size;
		if ( isDefined( t.script_index ) )
			idx = int( t.script_index );
		t.hpOrder = idx;
		pos = sorted.size;
		for ( i = 0; i < sorted.size; i++ )
		{
			if ( sorted[i].hpOrder > idx )
			{
				pos = i;
				break;
			}
		}
		for ( j = sorted.size; j > pos; j-- )
			sorted[j] = sorted[j - 1];
		sorted[pos] = t;
	}

	foreach ( t in sorted )
	{
		zone = spawnStruct();
		zone.trig = t;
		zone.origin = t.origin;
		zone.lines = undefined;
		if ( isDefined( t.target ) )
		{
			lines = getEntArray( t.target, "targetname" );
			if ( lines.size )
				zone.lines = lines[0];
		}
		if ( isDefined( zone.lines ) )
			zone.lines hide();
		visuals = [];
		zone.gameObject = maps\mp\gametypes\_gameobjects::createUseObject( "neutral", t, visuals, ( 0, 0, 72 ) );
		zone.gameObject maps\mp\gametypes\_gameobjects::allowUse( "none" );
		zone.gameObject maps\mp\gametypes\_gameobjects::disableObject();
		zones[ zones.size ] = zone;
	}
	return zones;
}

hp_setIcons( zone, owner, contested )
{
	obj = zone.gameObject;
	if ( contested || owner == "neutral" )
	{
		obj maps\mp\gametypes\_gameobjects::setOwnerTeam( "neutral" );
		obj maps\mp\gametypes\_gameobjects::set2DIcon( "friendly", "waypoint_captureneutral" );
		obj maps\mp\gametypes\_gameobjects::set3DIcon( "friendly", "waypoint_captureneutral" );
		obj maps\mp\gametypes\_gameobjects::set2DIcon( "enemy", "waypoint_captureneutral" );
		obj maps\mp\gametypes\_gameobjects::set3DIcon( "enemy", "waypoint_captureneutral" );
	}
	else
	{
		obj maps\mp\gametypes\_gameobjects::setOwnerTeam( owner );
		obj maps\mp\gametypes\_gameobjects::set2DIcon( "friendly", "waypoint_defend" );
		obj maps\mp\gametypes\_gameobjects::set3DIcon( "friendly", "waypoint_defend" );
		obj maps\mp\gametypes\_gameobjects::set2DIcon( "enemy", "waypoint_capture" );
		obj maps\mp\gametypes\_gameobjects::set3DIcon( "enemy", "waypoint_capture" );
	}
}

hp_main()
{
	level endon( "game_ended" );

	level.hpZones = hp_findZones();
	if ( !level.hpZones.size )
	{
		codolPrintLn( "hp: map " + getDvar( "mapname" ) + " has no hp_trigger or radiotrigger, ending the game" );
		gameFlagWait( "prematch_done" );
		thread maps\mp\gametypes\_gamelogic::endGame( "tie", game["strings"]["time_limit_reached"] );
		return;
	}

	gameFlagWait( "prematch_done" );

	next = 0;
	for ( ;; )
	{
		if ( level.hpRandom && level.hpZones.size > 1 )
		{
			pick = randomInt( level.hpZones.size );
			if ( isDefined( level.hpZone ) && level.hpZones[ pick ] == level.hpZone )
				pick = ( pick + 1 ) % level.hpZones.size;
			zone = level.hpZones[ pick ];
		}
		else
		{
			zone = level.hpZones[ next ];
			next = ( next + 1 ) % level.hpZones.size;
		}
		hp_runZone( zone );
	}
}

hp_runZone( zone )
{
	level endon( "game_ended" );
	level.hpZone = zone;

	if ( isDefined( zone.lines ) )
		zone.lines show();
	hp_setIcons( zone, "neutral", false );
	zone.gameObject maps\mp\gametypes\_gameobjects::enableObject();
	zone.gameObject maps\mp\gametypes\_gameobjects::setVisibleTeam( "any" );
	playSoundOnPlayers( "mp_suitcase_pickup" );

	owner = "neutral";
	contested = false;
	endTime = getTime() + level.hpZoneDuration * 1000;
	// Published for the bot objective AI (_bots_gametype_hp.gsc).
	level.hpZoneEndTime = endTime;
	zone.owner = owner;
	zone.contested = contested;
	tick = 0;
	while ( getTime() < endTime )
	{
		wait 0.5;
		tick++;

		n = [];
		n["allies"] = 0;
		n["axis"] = 0;
		foreach ( player in level.players )
		{
			if ( !isAlive( player ) || player.sessionstate != "playing" )
				continue;
			if ( !isDefined( player.pers["team"] ) || ( player.pers["team"] != "allies" && player.pers["team"] != "axis" ) )
				continue;
			if ( player isTouching( zone.trig ) )
				n[ player.pers["team"] ]++;
		}

		nowContested = ( n["allies"] > 0 && n["axis"] > 0 );
		nowOwner = "neutral";
		if ( n["allies"] > 0 && n["axis"] == 0 )
			nowOwner = "allies";
		else if ( n["axis"] > 0 && n["allies"] == 0 )
			nowOwner = "axis";
		else if ( nowContested )
			nowOwner = owner;

		if ( nowOwner != owner || nowContested != contested )
		{
			if ( nowOwner != owner && nowOwner != "neutral" )
			{
				playSoundOnPlayers( "mp_war_objective_taken", nowOwner );
				playSoundOnPlayers( "mp_war_objective_lost", getOtherTeam( nowOwner ) );
			}
			owner = nowOwner;
			contested = nowContested;
			zone.owner = owner;
			zone.contested = contested;
			hp_setIcons( zone, owner, contested );
		}

		// one point a second for the sole team in the zone
		if ( tick % 2 == 0 && !contested && owner != "neutral" && n[ owner ] > 0 )
		{
			maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( owner, 1 );
			foreach ( player in level.players )
			{
				if ( isAlive( player ) && isDefined( player.pers["team"] ) && player.pers["team"] == owner && player isTouching( zone.trig ) )
					maps\mp\gametypes\_gamescore::givePlayerScore( "hp_hold", player, undefined );
			}
		}
	}

	zone.gameObject maps\mp\gametypes\_gameobjects::disableObject();
	zone.gameObject maps\mp\gametypes\_gameobjects::setOwnerTeam( "neutral" );
	if ( isDefined( zone.lines ) )
		zone.lines hide();
}
