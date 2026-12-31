#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	Sticks and Stones (engine gametype name "sas", 3.19 row 26 MPUI_SAS)

	Objective:  OBJECTIVES_SAS: free-for-all with a crossbow, a ballistic knife and a throwing hatchet.
	            A hatchet kill bankrupts the victim (score back to 0, OBJECTIVES_SAS_SHORT_2 "demoted");
	            so does a suicide.
	Map ends:   Score limit (scr_sas_scorelimit, 20) or time limit (scr_sas_timelimit, 10).
	Scoring:    1 point a kill, 2 for a hatchet kill (BO2's wager defaults scaled to kills).
	Weapons:    3.19 crossbow_nonexplosive_mp (3 + 3 bolts), knifeballistic_mp (1 + 2), throwinghatchett_mp
	            (1 throw, back on every spawn). All three are in 3.19's common_mp.ff.

	Rules from BO2's sas.gsc (COD-GSC-Source BO2-GSC): same weapons and counts, bankrupt on the setback weapon
	(setbacks 0 = score to 0). The wager HUD and score events are T6-only and left out.
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 10, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 20, 0, 500 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = false;
	level.killstreakRewards = false;
	level.blockWeaponDrops = true;

	list = [];
	list[0] = "crossbow_nonexplosive_mp";
	list[1] = "knifeballistic_mp";
	list[2] = "throwinghatchett_mp";
	r1m_filterWeapons( list );

	level.onStartGameType = ::onStartGameType;
	level.onSpawnPlayer = ::onSpawnPlayer;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onPlayerKilled = ::onPlayerKilled;
	level.onTimeLimit = ::onTimeLimit;

	game["dialog"]["gametype"] = "freeforall";
}

onStartGameType()
{
	setClientNameMode( "auto_change" );

	setObjectiveText( "allies", &"OBJECTIVES_SAS" );
	setObjectiveText( "axis", &"OBJECTIVES_SAS" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_SAS" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_SAS" );
	setObjectiveHintText( "allies", &"OBJECTIVES_SAS_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_SAS_HINT" );

	r1m_setupDMSpawns();

	allowed[0] = "dm";
	maps\mp\gametypes\_gameobjects::main( allowed );

	maps\mp\gametypes\_rank::registerScoreInfo( "kill", 1 );
	maps\mp\gametypes\_rank::registerScoreInfo( "headshot", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "assist", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "suicide", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "teamkill", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "sas_hatchet", 1 );

	level.QuickMessageToAll = true;
}

getSpawnPoint()
{
	return r1m_getSpawnPointDM();
}

onSpawnPlayer()
{
	self r1m_afterLoadout( ::sas_give );
}

sas_give()
{
	self r1m_giveOnly( "crossbow_nonexplosive_mp", undefined, 3, 3 );
	if ( codol_isWeaponMounted( "knifeballistic_mp" ) )
	{
		self giveWeapon( "knifeballistic_mp" );
		self setWeaponAmmoClip( "knifeballistic_mp", 1 );
		self setWeaponAmmoStock( "knifeballistic_mp", 2 );
	}
	self r1m_giveLethal( "throwinghatchett_mp", 1 );
}

sas_bankrupt()
{
	if ( !isDefined( self.pers["score"] ) || self.pers["score"] <= 0 )
		return;
	maps\mp\gametypes\_gamescore::_setPlayerScore( self, 0 );
	self playLocalSound( "mp_war_objective_lost" );
}

onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration, lifeId )
{
	if ( !isDefined( attacker ) || !isPlayer( attacker ) || attacker == self )
	{
		self sas_bankrupt();
		return;
	}
	if ( isSubStr( sWeapon, "throwinghatchett" ) )
	{
		maps\mp\gametypes\_gamescore::givePlayerScore( "sas_hatchet", attacker, self );
		self sas_bankrupt();
		attacker playLocalSound( "mp_war_objective_taken" );
	}
}

onTimeLimit()
{
	r1m_endFFAByScore( game["strings"]["time_limit_reached"] );
}
