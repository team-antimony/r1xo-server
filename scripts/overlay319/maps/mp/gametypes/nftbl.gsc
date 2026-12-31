#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	Nuclear Football (engine gametype name "nftbl", 3.19 row 20 MPUI_NFTBL)

	Objective:  OBJECTIVES_NFTBL: "get the ball into the enemy goal before it explodes". First team to the score
	            limit wins (OBJECTIVES_NFTBL_SCORE); in overtime the first goal wins (OBJECTIVES_NFTBL_OVERTIME).
	Ball:       Spawns at the middle of the map (the "_b" domination flag when the map has one, else halfway between
	            the goals). Walk over it to take it. Once taken its fuse runs (scr_nftbl_fuse, 20 s) and keeps
	            running while it changes hands; when it runs out the ball explodes on whoever holds it (or where it
	            lies) and goes back to the middle. A dropped ball goes back after scr_nftbl_returnTime (15 s).
	            The carrier keeps their weapons (3.19's passing, waypoint_nftbl_pass, is not ported).
	Goals:      3.19 maps carry no nftbl entities (checked on 37 map zones); the goals are the maps' Capture the
	            Flag zones (trigger_radius ctf_zone_allies / ctf_zone_axis): a team scores in the other team's zone.
	Score:      1 point a goal (scr_nftbl_scorelimit 5), time scr_nftbl_timelimit 10. A tie at the time limit goes to
	            overtime (scr_nftbl_overtime 1): one more period, first goal wins.
	Models:     3.19's nuclear_football (common_gametype_mp), else prop_suitcase_bomb, else the dogtag model.

	Pattern from S1X/IW8 ball.gsc (COD-GSC-Source, Uplink): carried objective, scored by entering the enemy goal,
	reset to the middle. Uplink's throw/pass physics and drone ball are not in this library.
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 10, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 5, 0, 100 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = true;
	level.nftblFuse = r1m_dvarInt( "scr_nftbl_fuse", 20 );
	level.nftblReturn = r1m_dvarInt( "scr_nftbl_returnTime", 15 );
	level.nftblOvertime = r1m_dvarInt( "scr_nftbl_overtime", 1 );

	level.nftblModel = "prop_dogtags_friend";
	if ( codol_isModelMounted( "nuclear_football" ) )
		level.nftblModel = "nuclear_football";
	else if ( codol_isModelMounted( "prop_suitcase_bomb" ) )
		level.nftblModel = "prop_suitcase_bomb";
	precacheModel( level.nftblModel );
	// set during the game (overtime); strings must be precached at load
	precacheString( &"OBJECTIVES_NFTBL_OVERTIME" );

	level.onStartGameType = ::onStartGameType;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onNormalDeath = ::onNormalDeath;
	level.onPlayerKilled = ::onPlayerKilled;
	level.onTimeLimit = ::onTimeLimit;

	game["dialog"]["gametype"] = "tm_death";
}

onStartGameType()
{
	setClientNameMode( "auto_change" );
	if ( !isDefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	setObjectiveText( "allies", &"OBJECTIVES_NFTBL" );
	setObjectiveText( "axis", &"OBJECTIVES_NFTBL" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_NFTBL" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_NFTBL" );
	setObjectiveHintText( "allies", &"OBJECTIVES_NFTBL_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_NFTBL_HINT" );

	r1m_setupTDMSpawns();

	// the goals and the middle flag must survive gameobjects' clean-up
	allowed[0] = "ctf";
	allowed[1] = "dom";
	maps\mp\gametypes\_gameobjects::main( allowed );

	maps\mp\gametypes\_rank::registerScoreInfo( "nftbl_goal", 100 );
	maps\mp\gametypes\_rank::registerScoreInfo( "nftbl_take", 25 );

	level thread nftbl_main();
}

getSpawnPoint()
{
	return r1m_getSpawnPointTDM();
}

nftbl_goal( team )
{
	// a team scores in the zone the other team defends
	other = getOtherTeam( team );
	if ( game["switchedsides"] )
		other = team;
	ents = getEntArray( "ctf_zone_" + other, "targetname" );
	if ( ents.size )
		return ents[0];
	return undefined;
}

nftbl_middle()
{
	flags = getEntArray( "flag_primary", "targetname" );
	foreach ( f in flags )
	{
		if ( isDefined( f.script_label ) && f.script_label == "_b" )
			return f.origin;
	}
	a = nftbl_goal( "allies" );
	b = nftbl_goal( "axis" );
	if ( isDefined( a ) && isDefined( b ) )
	{
		mid = ( a.origin + b.origin ) * 0.5;
		trace = bulletTrace( mid + ( 0, 0, 512 ), mid - ( 0, 0, 2048 ), false, undefined );
		return trace["position"];
	}
	return level.mapCenter;
}

nftbl_main()
{
	level endon( "game_ended" );

	level.nftblGoal["allies"] = nftbl_goal( "allies" );
	level.nftblGoal["axis"] = nftbl_goal( "axis" );
	if ( !isDefined( level.nftblGoal["allies"] ) || !isDefined( level.nftblGoal["axis"] ) )
	{
		codolPrintLn( "nftbl: map " + getDvar( "mapname" ) + " has no ctf_zone_allies / ctf_zone_axis, ending the game" );
		gameFlagWait( "prematch_done" );
		thread maps\mp\gametypes\_gamelogic::endGame( "tie", game["strings"]["time_limit_reached"] );
		return;
	}
	level.nftblHome = nftbl_middle();

	level.nftblBall = spawn( "script_model", level.nftblHome + ( 0, 0, 24 ) );
	level.nftblBall setModel( level.nftblModel );
	level.nftblCarrier = undefined;
	level.nftblFuseEnd = undefined;
	level.nftblDropTime = undefined;

	gameFlagWait( "prematch_done" );
	playSoundOnPlayers( "mp_suitcase_pickup" );

	while ( !( isDefined( level.gameEnded ) && level.gameEnded ) )
	{
		wait 0.25;
		ball = level.nftblBall;

		// fuse
		if ( isDefined( level.nftblFuseEnd ) && getTime() >= level.nftblFuseEnd )
		{
			nftbl_explode();
			continue;
		}

		if ( isDefined( level.nftblCarrier ) )
		{
			carrier = level.nftblCarrier;
			if ( !isAlive( carrier ) )
			{
				nftbl_drop( ball.origin );
				continue;
			}
			ball.origin = carrier.origin + ( 0, 0, 80 );
			team = carrier.pers["team"];
			if ( isDefined( team ) && ( team == "allies" || team == "axis" ) && carrier isTouching( level.nftblGoal[ team ] ) )
				nftbl_score( carrier, team );
			continue;
		}

		// loose ball: back to the middle after a while, else anyone may take it
		if ( isDefined( level.nftblDropTime ) && getTime() - level.nftblDropTime > level.nftblReturn * 1000 )
		{
			nftbl_reset();
			continue;
		}
		foreach ( player in level.players )
		{
			if ( !isAlive( player ) || player.sessionstate != "playing" )
				continue;
			if ( distanceSquared( player.origin, ball.origin ) < 64 * 64 )
			{
				nftbl_take( player );
				break;
			}
		}
	}
}

nftbl_take( player )
{
	level.nftblCarrier = player;
	level.nftblDropTime = undefined;
	if ( !isDefined( level.nftblFuseEnd ) )
		level.nftblFuseEnd = getTime() + level.nftblFuse * 1000;
	player playLocalSound( "mp_suitcase_pickup" );
	maps\mp\gametypes\_gamescore::givePlayerScore( "nftbl_take", player, undefined );
	team = player.pers["team"];
	playSoundOnPlayers( "mp_war_objective_taken", team );
	playSoundOnPlayers( "mp_war_objective_lost", getOtherTeam( team ) );
}

nftbl_drop( origin )
{
	level.nftblCarrier = undefined;
	level.nftblDropTime = getTime();
	trace = bulletTrace( origin + ( 0, 0, 32 ), origin - ( 0, 0, 512 ), false, undefined );
	level.nftblBall.origin = trace["position"] + ( 0, 0, 16 );
}

nftbl_reset()
{
	level.nftblCarrier = undefined;
	level.nftblDropTime = undefined;
	level.nftblFuseEnd = undefined;
	level.nftblBall.origin = level.nftblHome + ( 0, 0, 24 );
	playSoundOnPlayers( "mp_suitcase_pickup" );
}

nftbl_explode()
{
	origin = level.nftblBall.origin;
	attacker = undefined;
	if ( isDefined( level.nftblCarrier ) && isAlive( level.nftblCarrier ) )
	{
		attacker = level.nftblCarrier;
		origin = attacker.origin + ( 0, 0, 40 );
	}
	thread playSoundinSpace( "exp_suitcase_bomb_main", origin );
	radiusDamage( origin, 256, 300, 50 );
	nftbl_reset();
}

nftbl_score( carrier, team )
{
	maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( team, 1 );
	maps\mp\gametypes\_gamescore::givePlayerScore( "nftbl_goal", carrier, undefined );
	playSoundOnPlayers( "mp_enemy_obj_captured" );
	nftbl_reset();
	if ( isDefined( level.nftblInOvertime ) && level.nftblInOvertime )
		thread maps\mp\gametypes\_gamelogic::endGame( team, game["strings"]["score_limit_reached"] );
}

onNormalDeath( victim, attacker, lifeId )
{
	// OBJECTIVES_NFTBL_KILL_ENEMY_BALL_CARRIER: killing the carrier is worth a point of personal score
	if ( isDefined( level.nftblCarrier ) && victim == level.nftblCarrier && isDefined( attacker ) && isPlayer( attacker ) )
		maps\mp\gametypes\_gamescore::givePlayerScore( "nftbl_take", attacker, victim );
}

onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration, lifeId )
{
	if ( isDefined( level.nftblCarrier ) && level.nftblCarrier == self )
		nftbl_drop( self.origin );
}

onTimeLimit()
{
	// in overtime the clock is nftbl_overtimeTimer's; the library may call this again every check
	if ( isDefined( level.nftblInOvertime ) )
		return;
	a = game["teamScores"]["allies"];
	b = game["teamScores"]["axis"];
	if ( a == b && level.nftblOvertime && !isDefined( level.nftblInOvertime ) )
	{
		// one more period; the first goal ends it
		level.nftblInOvertime = true;
		game["status"] = "overtime";
		// setObjectiveHintText precaches its string itself, which is refused after the first wait; tell players directly
		foreach ( player in level.players )
			player iPrintLnBold( &"OBJECTIVES_NFTBL_OVERTIME" );
		level thread nftbl_overtimeTimer();
		return;
	}
	winner = "tie";
	if ( a > b )
		winner = "allies";
	else if ( b > a )
		winner = "axis";
	thread maps\mp\gametypes\_gamelogic::endGame( winner, game["strings"]["time_limit_reached"] );
}

nftbl_overtimeTimer()
{
	level endon( "game_ended" );
	wait ( getWatchedDvar( "timelimit" ) * 60 );
	thread maps\mp\gametypes\_gamelogic::endGame( "tie", game["strings"]["time_limit_reached"] );
}
