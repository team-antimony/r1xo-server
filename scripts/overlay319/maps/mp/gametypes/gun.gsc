#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	Gun Game (engine gametype name "gun", 3.19 row 23 MPUI_GGAME)

	Objective:  OBJECTIVES_GGAME: one kill with each of 20 weapons; the first player through the list wins.
	Map ends:   A player gets a kill with the last weapon, or the time limit.
	Respawning: No wait / away from enemies (dm spawns).
	Rules:      A gun kill moves the killer up one weapon. A melee kill moves the killer up and the victim down one.
	            A suicide or a fall moves the player down one. Ammo refills on every reload.

	Port of IW4x's gun.gsc (COD-GSC-Source IW4x-GSC/maps/mp/gametypes/gun.gsc) to this server's library: the
	IW4x "gamemode" class does not exist here, so the class loadout is replaced after spawn (r1m_afterLoadout);
	xpEventPopup / teamPlayerCardSplash are not in this library and are left out.

	Weapon list: 3.19's mp/gungamelists.csv (zone common_gametype_mp) holds 24 lists, one per column; column 12 is
	the 20-weapon one OBJECTIVES_GGAME describes. Read from the zone with the pooled-table decoder (the Atlas
	--exportdata copy has most cells blank); 3 of its cells stay unresolved (see gun_setGuns). All 20 are in
	common_mp.ff. scr_gun_list ("a_mp b_mp ...") replaces the list.
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	gun_setGuns();

	registerTimeLimitDvar( level.gameType, 10, 0, 1440 );
	setDvar( "scr_gun_scorelimit", level.gun_guns.size );
	registerScoreLimitDvar( level.gameType, level.gun_guns.size, 0, 100 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = false;
	level.killstreakRewards = false;
	level.blockWeaponDrops = true;

	level.onStartGameType = ::onStartGameType;
	level.onSpawnPlayer = ::onSpawnPlayer;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onPlayerKilled = ::onPlayerKilled;
	level.onTimeLimit = ::onTimeLimit;

	game["dialog"]["gametype"] = "freeforall";
}

gun_setGuns()
{
	list = [];
	custom = getDvar( "scr_gun_list" );
	if ( custom != "" )
		list = strTok( custom, " " );
	else
	{
		// mp/gungamelists.csv column 12, levels 0-19 (parts after '|' dropped: plain ids, the server composes them).
		// Levels 6, 7 and 18 are pooled cells the decoder could not resolve: ump45_mp, p90_mp, at4_mp stand in.
		list[ list.size ] = "m9_mp";
		list[ list.size ] = "miniuzi_mp";
		list[ list.size ] = "magnumncm_mp";
		list[ list.size ] = "model1887_mp";
		list[ list.size ] = "spas12_mp";
		list[ list.size ] = "tmp_mp";
		list[ list.size ] = "ump45_mp";
		list[ list.size ] = "p90_mp";
		list[ list.size ] = "m4a1tech_mp";
		list[ list.size ] = "ak47_mp";
		list[ list.size ] = "famas_mp";
		list[ list.size ] = "ariar_mp";
		list[ list.size ] = "mg4_mp";
		list[ list.size ] = "m21ebr_mp";
		list[ list.size ] = "as50_mp";
		list[ list.size ] = "rsrt3_mp";
		list[ list.size ] = "rpg_mp";
		list[ list.size ] = "m79_mp";
		list[ list.size ] = "at4_mp";
		list[ list.size ] = "knifeballistic_mp";
	}
	level.gun_guns = r1m_filterWeapons( list );
	if ( !level.gun_guns.size )
	{
		// never leave the mode with nothing to hand out
		level.gun_guns[0] = "usp_mp";
		precacheItem( "usp_mp" );
	}
}

onStartGameType()
{
	setClientNameMode( "auto_change" );

	setObjectiveText( "allies", &"OBJECTIVES_GGAME" );
	setObjectiveText( "axis", &"OBJECTIVES_GGAME" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_GGAME" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_GGAME" );
	setObjectiveHintText( "allies", &"OBJECTIVES_GGAME_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_GGAME_HINT" );

	r1m_setupDMSpawns();

	allowed[0] = "dm";
	maps\mp\gametypes\_gameobjects::main( allowed );

	// score = weapon level, so the score limit is the end of the list
	maps\mp\gametypes\_rank::registerScoreInfo( "kill", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "headshot", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "assist", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "suicide", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "teamkill", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "gun_level", 1 );
	maps\mp\gametypes\_rank::registerScoreInfo( "gun_drop", -1 );

	level.QuickMessageToAll = true;
	level thread onPlayerConnect();
}

onPlayerConnect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		if ( !isDefined( player.gunIndex ) )
			player.gunIndex = 0;
		player.gunHud = player r1m_hudLine( 5 );
		player thread gun_refillAmmo();
	}
}

getSpawnPoint()
{
	return r1m_getSpawnPointDM();
}

onSpawnPlayer()
{
	self r1m_afterLoadout( ::gun_giveCurrent );
}

gun_giveCurrent()
{
	if ( !isDefined( self.gunIndex ) )
		self.gunIndex = 0;
	idx = self.gunIndex;
	if ( idx >= level.gun_guns.size )
		idx = level.gun_guns.size - 1;
	self r1m_giveOnly( level.gun_guns[ idx ] );
	self.primaryWeapon = level.gun_guns[ idx ];
	self.pers["primaryWeapon"] = getBaseWeaponName( self.primaryWeapon );
	if ( isDefined( self.gunHud ) )
		self.gunHud setValue( idx + 1 );
}

gun_setLevel( newIndex )
{
	if ( newIndex < 0 )
		newIndex = 0;
	old = self.gunIndex;
	self.gunIndex = newIndex;
	delta = newIndex - old;
	if ( delta > 0 )
		maps\mp\gametypes\_gamescore::givePlayerScore( "gun_level", self, undefined );
	else if ( delta < 0 )
		maps\mp\gametypes\_gamescore::givePlayerScore( "gun_drop", self, undefined );
}

onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration, lifeId )
{
	if ( game["state"] == "postgame" )
		return;

	if ( sMeansOfDeath == "MOD_FALLING" || !isDefined( attacker ) || !isPlayer( attacker ) || attacker == self )
	{
		self playLocalSound( "mp_war_objective_lost" );
		self gun_setLevel( self.gunIndex - 1 );
		return;
	}

	if ( sMeansOfDeath == "MOD_MELEE" )
	{
		// a knife steals a level: the victim drops one, the killer still moves up
		if ( self.gunIndex > 0 )
			self gun_setLevel( self.gunIndex - 1 );
	}
	else if ( !isDefined( attacker.primaryWeapon ) || sWeapon != attacker.primaryWeapon )
		return;

	attacker gun_setLevel( attacker.gunIndex + 1 );

	if ( attacker.gunIndex >= level.gun_guns.size )
	{
		// through the whole list: the score limit ends the game (registerScoreLimitDvar = list size)
		return;
	}
	if ( attacker.gunIndex == level.gun_guns.size - 1 )
		playSoundOnPlayers( "mp_enemy_obj_captured" );
	attacker playLocalSound( "mp_war_objective_taken" );
	if ( isAlive( attacker ) )
		attacker gun_giveCurrent();
}

onTimeLimit()
{
	best = -1;
	top = [];
	foreach ( player in level.players )
	{
		if ( !isDefined( player.gunIndex ) )
			continue;
		if ( player.gunIndex > best )
		{
			best = player.gunIndex;
			top = [];
			top[0] = player;
		}
		else if ( player.gunIndex == best )
			top[ top.size ] = player;
	}
	winner = undefined;
	if ( top.size == 1 )
		winner = top[0];
	thread maps\mp\gametypes\_gamelogic::endGame( winner, game["strings"]["time_limit_reached"] );
}

gun_refillAmmo()
{
	level endon( "game_ended" );
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "reload" );
		if ( isDefined( self.primaryWeapon ) )
			self giveMaxAmmo( self.primaryWeapon );
	}
}
