#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	Shared core of mugger.gsc (free-for-all) and collect.gsc (teams). Both 3.19 rows carry the same text:
	OBJECTIVES_MUGGER / OBJECTIVES_COLLECT "Kill enemy players for dogtags - knife them to steal their collected tags."

	Rules (IW6 mugger.gsc, COD-GSC-Source IW6-GSC, without its jackpot drops, agents and match-rules data):
	- A player carries tags. Killed by a gun, the victim drops a pile: the tags they carried plus their own one.
	  Killed by melee, the killer takes all of them at once (the mugging).
	- Anyone walking over a pile picks it up. Piles vanish after scr_<gt>_pileTime seconds (30).
	- Carried tags are banked (scored) once a player holds scr_<gt>_bankLimit (10) or more; banked tags are safe.
	  In collect the bank goes to the team score as well.
	- Score = banked tags. Score limit scr_<gt>_scorelimit (50), time scr_<gt>_timelimit (7, as IW6).
*/

mugger_main( teamBased )
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 7, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 50, 0, 5000 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = teamBased;
	level.muggerBankLimit = r1m_dvarInt( "scr_" + level.gameType + "_bankLimit", 10 );
	level.muggerPileTime = r1m_dvarInt( "scr_" + level.gameType + "_pileTime", 30 );
	level.muggerModel = "prop_dogtags_friend";
	level.muggerPiles = [];
	precacheModel( level.muggerModel );

	level.onStartGameType = ::mugger_onStartGameType;
	level.getSpawnPoint = ::mugger_getSpawnPoint;
	level.onPlayerKilled = ::mugger_onPlayerKilled;
	level.onTimeLimit = ::mugger_onTimeLimit;

	if ( teamBased )
		game["dialog"]["gametype"] = "tm_death";
	else
		game["dialog"]["gametype"] = "freeforall";
}

mugger_onStartGameType()
{
	setClientNameMode( "auto_change" );
	if ( !isDefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	if ( level.gameType == "collect" )
	{
		setObjectiveText( "allies", &"OBJECTIVES_COLLECT" );
		setObjectiveText( "axis", &"OBJECTIVES_COLLECT" );
		setObjectiveScoreText( "allies", &"OBJECTIVES_COLLECT" );
		setObjectiveScoreText( "axis", &"OBJECTIVES_COLLECT" );
		setObjectiveHintText( "allies", &"OBJECTIVES_COLLECT" );
		setObjectiveHintText( "axis", &"OBJECTIVES_COLLECT" );
	}
	else
	{
		setObjectiveText( "allies", &"OBJECTIVES_MUGGER" );
		setObjectiveText( "axis", &"OBJECTIVES_MUGGER" );
		setObjectiveScoreText( "allies", &"OBJECTIVES_MUGGER" );
		setObjectiveScoreText( "axis", &"OBJECTIVES_MUGGER" );
		setObjectiveHintText( "allies", &"OBJECTIVES_MUGGER" );
		setObjectiveHintText( "axis", &"OBJECTIVES_MUGGER" );
	}

	if ( level.teamBased )
	{
		r1m_setupTDMSpawns();
		allowed[0] = "war";
	}
	else
	{
		r1m_setupDMSpawns();
		allowed[0] = "dm";
	}
	maps\mp\gametypes\_gameobjects::main( allowed );

	// score is banked tags only
	maps\mp\gametypes\_rank::registerScoreInfo( "kill", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "headshot", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "assist", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "suicide", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "teamkill", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "mugger_tag", 1 );

	level thread mugger_onPlayerConnect();
}

mugger_onPlayerConnect()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		if ( !isDefined( player.muggerTags ) )
			player.muggerTags = 0;
		player.muggerHud = player r1m_hudLine( 5 );
		player mugger_updateHud();
	}
}

mugger_getSpawnPoint()
{
	if ( level.teamBased )
		return r1m_getSpawnPointTDM();
	return r1m_getSpawnPointDM();
}

mugger_updateHud()
{
	if ( isDefined( self.muggerHud ) )
		self.muggerHud setValue( self.muggerTags );
}

mugger_addTags( n )
{
	if ( n <= 0 )
		return;
	self.muggerTags += n;
	if ( self.muggerTags >= level.muggerBankLimit )
		self mugger_bank();
	self mugger_updateHud();
}

mugger_bank()
{
	n = self.muggerTags;
	if ( n <= 0 )
		return;
	self.muggerTags = 0;
	self playLocalSound( "mp_war_objective_taken" );
	for ( i = 0; i < n; i++ )
		maps\mp\gametypes\_gamescore::givePlayerScore( "mugger_tag", self, undefined );
	if ( level.teamBased && isDefined( self.pers["team"] ) )
		maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( self.pers["team"], n );
}

mugger_onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration, lifeId )
{
	if ( game["state"] == "postgame" )
		return;
	if ( !isDefined( self.muggerTags ) )
		self.muggerTags = 0;
	n = self.muggerTags + 1;
	self.muggerTags = 0;
	self mugger_updateHud();

	validKiller = isDefined( attacker ) && isPlayer( attacker ) && attacker != self;
	if ( validKiller && level.teamBased && isDefined( attacker.pers["team"] ) && attacker.pers["team"] == self.pers["team"] )
		validKiller = false;

	if ( validKiller && sMeansOfDeath == "MOD_MELEE" )
	{
		// mugged: the knife takes everything at once
		attacker mugger_addTags( n );
		return;
	}
	mugger_dropPile( self.origin, n );
}

mugger_prunePiles()
{
	if ( !isDefined( level.muggerPiles ) )
	{
		level.muggerPiles = [];
		return;
	}
	kept = [];
	for ( i = 0; i < level.muggerPiles.size; i++ )
	{
		if ( isDefined( level.muggerPiles[i] ) )
			kept[kept.size] = level.muggerPiles[i];
	}
	level.muggerPiles = kept;
}

mugger_dropPile( origin, n )
{
	mugger_prunePiles();
	pile = spawn( "script_model", origin + ( 0, 0, 14 ) );
	pile setModel( level.muggerModel );
	pile.muggerCount = n;
	level.muggerPiles[level.muggerPiles.size] = pile;
	pile thread r1m_pollPickup( 48, undefined, ::mugger_takePile, level.muggerPileTime );
	pile thread mugger_pileCleanup();
}

mugger_takePile( player )
{
	player mugger_addTags( self.muggerCount );
	player playLocalSound( "mp_suitcase_pickup" );
	mugger_untrackPile( self );
	self delete();
}

mugger_pileCleanup()
{
	self endon( "death" );
	level waittill( "game_ended" );
	mugger_untrackPile( self );
	self delete();
}

// Bot objective AI (_bots_gametype_mugger.gsc) reads level.muggerPiles; keep it
// free of references to piles that were collected or expired.
mugger_untrackPile( pile )
{
	if ( !isDefined( level.muggerPiles ) )
		return;
	if ( level.muggerPiles.size == 0 )
		return;
	for ( i = 0; i < level.muggerPiles.size; i++ )
	{
		if ( level.muggerPiles[i] != pile )
			continue;
		for ( j = i; j < level.muggerPiles.size - 1; j++ )
			level.muggerPiles[j] = level.muggerPiles[j + 1];
		level.muggerPiles[level.muggerPiles.size - 1] = undefined;
		return;
	}
}

mugger_onTimeLimit()
{
	if ( level.teamBased )
	{
		winner = "tie";
		if ( game["teamScores"]["allies"] > game["teamScores"]["axis"] )
			winner = "allies";
		else if ( game["teamScores"]["axis"] > game["teamScores"]["allies"] )
			winner = "axis";
		thread maps\mp\gametypes\_gamelogic::endGame( winner, game["strings"]["time_limit_reached"] );
		return;
	}
	r1m_endFFAByScore( game["strings"]["time_limit_reached"] );
}
