#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	Team Juggernaut / "protect the leader" (engine gametype name "tjugg", 3.19 row 17 MPUI_TJUGG)

	Objective:  OBJECTIVES_TJUGG "protect the leader". Each team has one leader, a juggernaut (the overlay's 3.19
	            juggernaut: mg4juggernaut_mp + deserteagle_mp, armour vest, scr_juggernaut_health). Scores follow
	            3.19's two score columns, OBJECTIVES_TJUGG_SHORT (leader kills) and _SHORT_2 (kills by a leader):
	            a kill 1 point, killing the enemy leader 5 more, a kill by a leader 1 more.
	Leader:     Chosen at random from the team's living players once the grace period ends, and again a few seconds
	            after the leader dies (the next player of that team to be alive). Highlighted for both teams on the
	            compass through the juggernaut's own perk set.
	Map ends:   Score limit (scr_tjugg_scorelimit, 150) or time limit (scr_tjugg_timelimit, 10).
	Spawns:     tdm.

	Structure from IW8/S4 tjugg.gsc (COD-GSC-Source), one juggernaut per team, re-picked on death; those games'
	agent juggernaut, HUD omnvars and match rules are not in this library.
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 10, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 150, 0, 5000 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = true;
	level.tjuggLeader = [];

	level.onStartGameType = ::onStartGameType;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onNormalDeath = ::onNormalDeath;
	level.onPlayerKilled = ::onPlayerKilled;

	game["dialog"]["gametype"] = "tm_death";
}

onStartGameType()
{
	setClientNameMode( "auto_change" );
	if ( !isDefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	setObjectiveText( "allies", &"OBJECTIVES_TJUGG" );
	setObjectiveText( "axis", &"OBJECTIVES_TJUGG" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_TJUGG" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_TJUGG" );
	setObjectiveHintText( "allies", &"OBJECTIVES_TJUGG_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_TJUGG_HINT" );

	r1m_setupTDMSpawns();

	allowed[0] = "war";
	maps\mp\gametypes\_gameobjects::main( allowed );

	level thread tjugg_leaderWatch( "allies" );
	level thread tjugg_leaderWatch( "axis" );
}

getSpawnPoint()
{
	return r1m_getSpawnPointTDM();
}

tjugg_leaderWatch( team )
{
	level endon( "game_ended" );
	gameFlagWait( "prematch_done" );
	while ( level.inGracePeriod )
		wait 0.5;

	for ( ;; )
	{
		if ( !isDefined( level.tjuggLeader[ team ] ) || !isAlive( level.tjuggLeader[ team ] ) )
		{
			candidates = [];
			foreach ( player in level.players )
			{
				if ( isAlive( player ) && player.sessionstate == "playing" && isDefined( player.pers["team"] ) && player.pers["team"] == team )
					candidates[ candidates.size ] = player;
			}
			if ( candidates.size )
				tjugg_makeLeader( candidates[ randomInt( candidates.size ) ], team );
		}
		wait 1;
	}
}

tjugg_makeLeader( player, team )
{
	level.tjuggLeader[ team ] = player;
	player.tjuggIsLeader = true;
	player thread maps\mp\killstreaks\_juggernaut::giveJuggernaut();
	playSoundOnPlayers( "mp_war_objective_taken", team );
	playSoundOnPlayers( "mp_war_objective_lost", getOtherTeam( team ) );
}

onNormalDeath( victim, attacker, lifeId )
{
	if ( !isDefined( attacker ) || !isPlayer( attacker ) || attacker == victim )
		return;
	if ( !isDefined( attacker.pers["team"] ) || attacker.pers["team"] == victim.pers["team"] )
		return;

	points = 1;
	if ( isDefined( victim.tjuggIsLeader ) && victim.tjuggIsLeader )
		points += 5;
	if ( isDefined( attacker.tjuggIsLeader ) && attacker.tjuggIsLeader )
		points += 1;
	maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( attacker.pers["team"], points );
}

onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration, lifeId )
{
	if ( isDefined( self.tjuggIsLeader ) && self.tjuggIsLeader )
	{
		self.tjuggIsLeader = false;
		if ( isDefined( self.pers["team"] ) && isDefined( level.tjuggLeader[ self.pers["team"] ] ) && level.tjuggLeader[ self.pers["team"] ] == self )
			level.tjuggLeader[ self.pers["team"] ] = undefined;
	}
}
