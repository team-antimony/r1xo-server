#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	Blade Battlefield / Clash (engine gametype name "clash", 3.19 row 32 MPUI_CLASH)

	Objective:  OBJECTIVES_CLASH: melee only. Sub-mode from scr_clash_mode_flag, the one clash dvar 3.19's server
	            side knows (0 elimination, 1 free-for-all, 2 team deathmatch, 3 CTF, 4 hardcore; see
	            private\notes\clash_319.md). 3 and 4 play as team deathmatch here.
	Weapons:    Every player holds one weapon of mp/clashWeaponList.csv (3.19's 42 rows; the ones the client numbers,
	            codol_isWeaponMounted), the same one for the whole match (scr_clash_weapon names one for everyone).
	            A match uses scr_clash_weaponCount (8) of them at random: the server has 128 native ammo entries in all.
	            Only melee damage counts.
	Map ends:   Elimination: rounds (scr_clash_winlimit 4), a round ends when a team is out. Others: score limit
	            (scr_clash_scorelimit 30) or time (scr_clash_timelimit 3.5, the room default in the notes).
	Spawns:     mp_clash_spawn* when the map has them (they live in the clash_addon_<map> zones, which this server does
	            not mount yet), else the map's tdm / dm spawns.

	NOT done here (needs native work, recorded as blockers in missing_scripts_319.md):
	- 3.19 composes 45 clash_<x>_mp weapons on the client in clash mode (clashWeaponReplacement.csv, weaponattach
	  recipes); the server must publish the same ones or every composed weapon number after them shifts (error 181).
	- mp/clashanim.script replaces the player-anim table in clash; the server does not load it.
	- common_gametype_clash / clash_addon_<map> zones are not mounted by codoMP_319.
	- Light/heavy attack values, drop items (clashDropItemsTable) and the slice HUD are client-driven and not ported.
	Rule shape follows S2's blades.gsc (COD-GSC-Source S2-GSC, melee-only team mode).
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	level.clashMode = r1m_dvarInt( "scr_clash_mode_flag", 2 );
	if ( level.clashMode == 0 )
	{
		registerRoundSwitchDvar( level.gameType, 2, 0, 9 );
		registerTimeLimitDvar( level.gameType, 3.5, 0, 1440 );
		registerScoreLimitDvar( level.gameType, 1, 0, 500 );
		// 7 rounds / 4 wins (3.19 mp_matchselectoptions.csv clash rows hold 7, 4, 1; which option each is, is not decoded)
		registerRoundLimitDvar( level.gameType, 7, 0, 12 );
		registerWinLimitDvar( level.gameType, 4, 0, 12 );
		registerNumLivesDvar( level.gameType, 1, 0, 10 );
		registerHalfTimeDvar( level.gameType, 0, 0, 1 );
		level.teamBased = true;
		level.onDeadEvent = ::onDeadEvent;
		level.onTimeLimit = ::onTimeLimitElimination;
	}
	else
	{
		registerTimeLimitDvar( level.gameType, 3.5, 0, 1440 );
		registerScoreLimitDvar( level.gameType, 30, 0, 5000 );
		registerRoundLimitDvar( level.gameType, 1, 0, 10 );
		registerWinLimitDvar( level.gameType, 1, 0, 10 );
		registerNumLivesDvar( level.gameType, 0, 0, 10 );
		registerHalfTimeDvar( level.gameType, 0, 0, 1 );
		level.teamBased = ( level.clashMode != 1 );
		if ( level.teamBased )
			level.onNormalDeath = ::onNormalDeath;
		else
			level.onTimeLimit = ::onTimeLimitFFA;
	}

	level.killstreakRewards = false;
	level.blockWeaponDrops = true;
	clash_weapons();

	level.onStartGameType = ::onStartGameType;
	level.onSpawnPlayer = ::onSpawnPlayer;
	level.getSpawnPoint = ::getSpawnPoint;
	r1m_wrapDamage( ::clash_damage );

	game["dialog"]["gametype"] = "tm_death";
}

clash_weapons()
{
	list = [];
	one = getDvar( "scr_clash_weapon" );
	if ( one != "" )
		list[0] = one;
	else
	{
		// mp/clashWeaponList.csv column 1, in table order (combat_mp, woodsword_mp, bostaff_mp live in
		// common_gametype_clash and drop out through codol_isWeaponMounted unless that zone is mounted)
		names = strTok( "combat_mp katana_mp axezom_mp katanagold_mp ringsword_mp slaymore_mp electricbaton_mp cutlass_mp cutlassrusty_mp glaive_mp glaivetech_mp mkingstaff_mp slaymorerare_mp katanascab_mp katanascabred_mp flamingblade_mp katanadual_mp woodsword_mp bostaff_mp chainsword_mp knifecurseblade_mp cnsword_mp katanaheloderma_mp ringswordgold_mp energybat_mp axezomsilver_mp nailbat_mp katanawggold_mp katanawargod_mp katanaduairon_mp bonestaff_mp katanabluing_mp warhammer_mp katanass_mp rake_mp slaymorebattlepass_mp sicklemidautumn_mp cnswordreskin_mp spannerbronze_mp spannersilver_mp spannergold_mp katanadualnavyblue_mp", " " );
		list = names;
	}
	// 8 a match, picked at random (each precache uses one of the server's 128 native ammo entries; all 42 overflow it)
	// the set is drawn once per match: a round restart may only precache what the first round precached
	if ( !isDefined( game["clashWeapons"] ) )
		game["clashWeapons"] = r1m_shuffle( list );
	level.clashWeapons = r1m_filterWeapons( game["clashWeapons"], r1m_dvarInt( "scr_clash_weaponCount", 8 ) );
	if ( !level.clashWeapons.size )
	{
		level.clashWeapons[0] = "katana_mp";
		precacheItem( "katana_mp" );
	}
}

onStartGameType()
{
	setClientNameMode( "auto_change" );
	if ( !isDefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	setObjectiveText( "allies", &"OBJECTIVES_CLASH" );
	setObjectiveText( "axis", &"OBJECTIVES_CLASH" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_CLASH" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_CLASH" );
	setObjectiveHintText( "allies", &"OBJECTIVES_CLASH_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_CLASH_HINT" );

	// getEntArray, not getSpawnpointArray: the latter falls back to made-up points (r1_spawnFallback) on maps without them
	level.clashOwnSpawns = getEntArray( "mp_clash_spawn", "classname" ).size > 0;
	if ( level.clashOwnSpawns )
	{
		level thread r1m_endReport();
		level.spawnMins = ( 0, 0, 0 );
		level.spawnMaxs = ( 0, 0, 0 );
		maps\mp\gametypes\_spawnlogic::addSpawnPoints( "allies", "mp_clash_spawn" );
		maps\mp\gametypes\_spawnlogic::addSpawnPoints( "axis", "mp_clash_spawn" );
		level.mapCenter = maps\mp\gametypes\_spawnlogic::findBoxCenter( level.spawnMins, level.spawnMaxs );
		setMapCenter( level.mapCenter );
	}
	else if ( level.teamBased )
		r1m_setupTDMSpawns();
	else
		r1m_setupDMSpawns();

	if ( level.teamBased )
		allowed[0] = "war";
	else
		allowed[0] = "dm";
	maps\mp\gametypes\_gameobjects::main( allowed );

	maps\mp\gametypes\_rank::registerScoreInfo( "kill", 1 );
	maps\mp\gametypes\_rank::registerScoreInfo( "headshot", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "assist", 0 );

	level thread clash_onPlayerConnect();
}

clash_onPlayerConnect()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		if ( !isDefined( player.clashWeapon ) && level.clashWeapons.size )
			player.clashWeapon = level.clashWeapons[ randomInt( level.clashWeapons.size ) ];
	}
}

getSpawnPoint()
{
	if ( level.clashOwnSpawns )
	{
		spawnPoints = maps\mp\gametypes\_spawnlogic::getTeamSpawnPoints( self.pers["team"] );
		return maps\mp\gametypes\_spawnlogic::getSpawnpoint_DM( spawnPoints );
	}
	if ( level.teamBased )
		return r1m_getSpawnPointTDM();
	return r1m_getSpawnPointDM();
}

onSpawnPlayer()
{
	self r1m_afterLoadout( ::clash_give );
}

clash_give()
{
	if ( !isDefined( self.clashWeapon ) )
		self.clashWeapon = level.clashWeapons[ randomInt( level.clashWeapons.size ) ];
	self r1m_giveOnly( self.clashWeapon );
}

clash_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc )
{
	// melee only; falls and the world still hurt
	if ( isDefined( eAttacker ) && isPlayer( eAttacker ) && eAttacker != self && sMeansOfDeath != "MOD_MELEE" )
		return 0;
	return iDamage;
}

onNormalDeath( victim, attacker, lifeId )
{
	if ( isDefined( attacker ) && isPlayer( attacker ) && attacker != victim && isDefined( attacker.pers["team"] ) )
		maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( attacker.pers["team"], 1 );
}

onDeadEvent( team )
{
	if ( team == "all" )
		thread maps\mp\gametypes\_gamelogic::endGame( "tie", game["strings"]["round_draw"] );
	else
		thread maps\mp\gametypes\_gamelogic::endGame( getOtherTeam( team ), game["strings"][ team + "_eliminated" ] );
}

onTimeLimitElimination()
{
	// more players alive wins the round
	a = level.aliveCount["allies"];
	b = level.aliveCount["axis"];
	winner = "tie";
	if ( a > b )
		winner = "allies";
	else if ( b > a )
		winner = "axis";
	thread maps\mp\gametypes\_gamelogic::endGame( winner, game["strings"]["time_limit_reached"] );
}

onTimeLimitFFA()
{
	r1m_endFFAByScore( game["strings"]["time_limit_reached"] );
}
