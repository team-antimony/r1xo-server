#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	Destroyer (engine gametype name "des", 3.19 row 29 MPUI_DESTROYER)

	Objective:  OBJECTIVES_DESTROYER: "Survive as long as you can as the Destroyer, while every other player tries to
	            kill you." Free-for-all. One player at a time is the Destroyer (the overlay's 3.19 juggernaut: armour,
	            mg4juggernaut_mp, deserteagle_mp, scr_juggernaut_health). The Destroyer scores 1 point a second alive.
	            Whoever kills the Destroyer becomes the next one (a death to the world or a suicide passes it to a random
	            player); that hand-over rule and the scores are this file's choice, 3.19's text says no more than above.
	Map ends:   Score limit (scr_des_scorelimit, 120 seconds as Destroyer) or time (scr_des_timelimit, 10).
	Spawns:     dm.
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 10, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 120, 0, 5000 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = false;
	level.killstreakRewards = false;

	level.onStartGameType = ::onStartGameType;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onPlayerKilled = ::onPlayerKilled;
	level.onTimeLimit = ::onTimeLimit;

	game["dialog"]["gametype"] = "freeforall";
}

onStartGameType()
{
	setClientNameMode( "auto_change" );

	setObjectiveText( "allies", &"OBJECTIVES_DESTROYER" );
	setObjectiveText( "axis", &"OBJECTIVES_DESTROYER" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_DESTROYER" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_DESTROYER" );
	setObjectiveHintText( "allies", &"OBJECTIVES_DESTROYER" );
	setObjectiveHintText( "axis", &"OBJECTIVES_DESTROYER" );

	r1m_setupDMSpawns();
	allowed[0] = "dm";
	maps\mp\gametypes\_gameobjects::main( allowed );

	maps\mp\gametypes\_rank::registerScoreInfo( "kill", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "headshot", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "assist", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "suicide", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "des_second", 1 );

	level.desNext = undefined;
	level thread des_main();
}

getSpawnPoint()
{
	return r1m_getSpawnPointDM();
}

des_main()
{
	level endon( "game_ended" );
	gameFlagWait( "prematch_done" );
	while ( level.inGracePeriod )
		wait 0.5;

	for ( ;; )
	{
		wait 1;
		d = level.desDestroyer;
		if ( isDefined( d ) && isAlive( d ) )
		{
			maps\mp\gametypes\_gamescore::givePlayerScore( "des_second", d, undefined );
			continue;
		}
		// pick the next Destroyer: the killer of the last one if alive, else a random living player
		next = undefined;
		if ( isDefined( level.desNext ) && isAlive( level.desNext ) )
			next = level.desNext;
		else
		{
			alive = [];
			foreach ( player in level.players )
			{
				if ( isAlive( player ) && player.sessionstate == "playing" )
					alive[ alive.size ] = player;
			}
			if ( alive.size )
				next = alive[ randomInt( alive.size ) ];
		}
		level.desNext = undefined;
		if ( isDefined( next ) )
			des_make( next );
	}
}

des_make( player )
{
	level.desDestroyer = player;
	player.desIsDestroyer = true;
	player thread maps\mp\killstreaks\_juggernaut::giveJuggernaut();
	playSoundOnPlayers( "mp_enemy_obj_captured" );
}

onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration, lifeId )
{
	if ( !isDefined( self.desIsDestroyer ) || !self.desIsDestroyer )
		return;
	self.desIsDestroyer = false;
	level.desDestroyer = undefined;
	if ( isDefined( attacker ) && isPlayer( attacker ) && attacker != self )
		level.desNext = attacker;
}

onTimeLimit()
{
	r1m_endFFAByScore( game["strings"]["time_limit_reached"] );
}
