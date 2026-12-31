#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	One in the Chamber (engine gametype name "oic", 3.19 row 24 MPUI_OIC)

	Objective:  OBJECTIVES_OIC: everyone has a pistol with one bullet and a knife. A kill gives one more bullet.
	            Respawns are unlimited (3.19's text says so; BO2 gave 3 lives). First to the score limit wins.
	Map ends:   Score limit (scr_oic_scorelimit, 20 kills) or time limit (scr_oic_timelimit, 10).
	Rules:      A bullet that hits kills; melee kills as usual. Bullets are not kept through death: every spawn
	            starts with one. scr_oic_weapon picks the pistol (default deserteagle_mp; 3.19's own choice is in a
	            table cell the decoder could not resolve).

	Rules follow BO2's oic.gsc (COD-GSC-Source BO2-GSC): one bullet, +1 per kill, bullets one-shot; the T6 wager,
	score-event and scoreboard-column calls are not in this library and are left out.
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

	level.oicWeapon = getDvar( "scr_oic_weapon" );
	if ( level.oicWeapon == "" )
		level.oicWeapon = "deserteagle_mp";
	list[0] = level.oicWeapon;
	list = r1m_filterWeapons( list );
	if ( !list.size )
	{
		level.oicWeapon = "usp_mp";
		precacheItem( level.oicWeapon );
	}

	level.onStartGameType = ::onStartGameType;
	level.onSpawnPlayer = ::onSpawnPlayer;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onPlayerKilled = ::onPlayerKilled;
	level.onTimeLimit = ::onTimeLimit;
	r1m_wrapDamage( ::oic_damage );

	game["dialog"]["gametype"] = "freeforall";
}

onStartGameType()
{
	setClientNameMode( "auto_change" );

	setObjectiveText( "allies", &"OBJECTIVES_OIC" );
	setObjectiveText( "axis", &"OBJECTIVES_OIC" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_OIC" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_OIC" );
	setObjectiveHintText( "allies", &"OBJECTIVES_OIC_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_OIC_HINT" );

	r1m_setupDMSpawns();

	allowed[0] = "dm";
	maps\mp\gametypes\_gameobjects::main( allowed );

	// score = kills
	maps\mp\gametypes\_rank::registerScoreInfo( "kill", 1 );
	maps\mp\gametypes\_rank::registerScoreInfo( "headshot", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "assist", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "suicide", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "teamkill", 0 );

	level.QuickMessageToAll = true;
}

getSpawnPoint()
{
	return r1m_getSpawnPointDM();
}

onSpawnPlayer()
{
	self r1m_afterLoadout( ::oic_give );
}

oic_give()
{
	self r1m_giveOnly( level.oicWeapon, undefined, 1, 0 );
}

oic_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc )
{
	// a bullet from the oic pistol always kills; everything else is unchanged
	if ( isDefined( eAttacker ) && isPlayer( eAttacker ) && eAttacker != self && r1m_isBulletKill( sMeansOfDeath ) )
		return self.health + 1000;
	return iDamage;
}

onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration, lifeId )
{
	if ( !isDefined( attacker ) || !isPlayer( attacker ) || attacker == self || !isAlive( attacker ) )
		return;
	if ( !attacker hasWeapon( level.oicWeapon ) )
		return;
	clip = attacker getWeaponAmmoClip( level.oicWeapon );
	stock = attacker getWeaponAmmoStock( level.oicWeapon );
	// the extra bullet goes in the clip; once the clip is full it goes to the stock
	attacker setWeaponAmmoClip( level.oicWeapon, clip + 1 );
	if ( attacker getWeaponAmmoClip( level.oicWeapon ) == clip )
		attacker setWeaponAmmoStock( level.oicWeapon, stock + 1 );
}

onTimeLimit()
{
	r1m_endFFAByScore( game["strings"]["time_limit_reached"] );
}
