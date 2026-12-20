#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1_modes319;
/*
	Shared core of dmz.gsc (3.19 row 39, free-for-all, one life) and tdmz.gsc (row 37, teams, scored by safe zone).

	3.19 data used (common_gametype_dmz, read with the pooled-table decoder, all cells resolved):
	- mp/dmzLoot.csv: item, category, rarity, ..., id. The weapon rows, parts after '|' dropped:
	    pistol usp magnumncm deserteagle m93 g18 tmp fa1911ncm pp2000; smg vector ump45 aks74u miniuzi skorpion p90
	    tommygun mp5sdplus mp5kdystopic; shotgun aa12 gpas12career m1014 striker spas12 csg12 model1887; rifle famas m16
	    m4a1techcommon acr g36c m4 type95 spbc scar akbp tar21 tar21tech fn2000 fn2000tech ak47 type95tech an94 arx51
	    m14ebr scarsapr m1garand ff58 ak104manowar ak47wrath; lmg l86 m240 aug ariar mg4dystopian rpdpaladin; sniper
	    bow rsrt3 wa2000 m21ebr cheytacseeker msrmw; launcher crossbow m79 rpg at4.
	  3 a category are drawn per match (every precache takes one of the server's 128 native ammo entries).
	- mp/dmzLootSpawn_military.csv: category weights pistol 5, smg 30, shotgun 20, rifle 50, sniper 15, lmg 25,
	  launcher 10, health 5, armor 10 (lethal/tactical/gear/ammo/attachment not ported).
	- mp/dmzCircleDamage.csv: per circle stage 3, 5, 7.5, 11, 24.5, 49.5, 99 damage (used as damage a second outside).
	- mp/dmzHealthPackTable.csv: health_1..5 (a health item heals to full here).
	Not in 3.19's data and therefore this file's choice: the loot points (3.19 maps carry no loot entities, so the
	points are the map's own spawn points of every mode, each used once), the circle timing (a stage every
	scr_<gt>_circleTime 45 s plus scr_<gt>_circleShrinkTime 15 s, radius shrinking from the map's spawn spread to
	scr_<gt>_circleMin 400) and the start weapon (usp_mp, the lowest loot row). Airdrops (dmzAirdropTable) and the
	reversed circle are not ported. Loot uses the mounted DMZ pickup model when the client has a 3.19 model number
	for it, else a common_mp crate/bag/weapon prop (the old fixed com_plasticcase_friendly is outside the 283-model
	DMZ NCS table and made 3.19 draw its red FX placeholder).
*/

dmz_main( teamBased )
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	if ( !teamBased )
	{
		// DMZ FFA is a loot/exploration round, not a last-man-standing arena: PvP training bots
		// otherwise wipe each other out and end the round after about a minute.
		setDvar( "scr_codol_bots", 0 );
	}

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();
	dmz_register_dvars( teamBased );
	level.teamBased = teamBased;
	level.killstreakRewards = false;
	dmz_read_circle_dvars();
	dmz_apply_atmosphere();
	dmz_lootTables();
	level.dmzStart = "usp_mp";
	precacheItem( level.dmzStart );
	dmz_resolve_loot_models();
	dmz_set_callbacks( teamBased );
}

dmz_register_dvars( teamBased )
{
	if ( teamBased )
	{
		// 3.19 default_mp_gamesettings.cfg scr_tdmz_*: score 5000, no time limit, one life. The match ends when a team
		// is wiped out (the circle forces the fight) or reaches 5000 zone points. The old 100 points were reached by
		// a team of four in 25 s, before the first circle closed.
		registerTimeLimitDvar( level.gameType, 0, 0, 1440 );
		registerScoreLimitDvar( level.gameType, 5000, 0, 50000 );
		registerNumLivesDvar( level.gameType, 1, 0, 10 );
	}
	else
	{
		registerTimeLimitDvar( level.gameType, 10, 0, 1440 );
		registerScoreLimitDvar( level.gameType, 0, 0, 5000 );
		registerNumLivesDvar( level.gameType, 1, 0, 10 );
	}
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );
}

dmz_read_circle_dvars()
{
	level.dmzCircleTime = r1m_dvarInt( "scr_" + level.gameType + "_circleTime", 45 );
	if ( level.dmzCircleTime < 5 )
		level.dmzCircleTime = 5;
	level.dmzCircleMin = r1m_dvarInt( "scr_" + level.gameType + "_circleMin", 400 );
	if ( level.dmzCircleMin < 100 )
		level.dmzCircleMin = 100;
	level.dmzCircleShrinkTime = r1m_dvarInt( "scr_" + level.gameType + "_circleShrinkTime", 15 );
	if ( level.dmzCircleShrinkTime < 5 )
		level.dmzCircleShrinkTime = 5;
}

dmz_apply_atmosphere()
{
	// 3.19 Battle City PvP baseline atmosphere (official map entry values).
	level.tweakfile = true;
	setDevDvar( "scr_fog_disable", "0" );
	if ( getDvar( "mapname" ) == "mp_battlecity_mountains" )
		setExpFog( 2048, 18432, 0.54, 0.58, 0.64, 0.22, 0, 1, 0, 90 );
	else
		setExpFog( 2048, 16384, 0.52, 0.56, 0.62, 0.25, 0, 1, 0, 90 );
}

dmz_resolve_loot_models()
{
	level.dmzModelWeapon = dmz_resolveModel( "dmz_pickups_weapon codo_lacquerbox_red weapon_oma_pack weapon_stow_crossbow grenade_bag" );
	level.dmzModelArmor = dmz_resolveModel( "dmz_pickups_armor codo_lacquerbox_red weapon_oma_pack grenade_bag weapon_stow_mid" );
	level.dmzModelAmmo = dmz_resolveModel( "dmz_pickups_ammo_large grenade_bag weapon_oma_pack weapon_stow_crossbow" );
	level.dmzModelHealth = dmz_resolveModel( "dmz_pickups_armor grenade_bag weapon_stow_mid weapon_oma_pack" );
	if ( level.dmzModelWeapon == "" )
		level.dmzModelWeapon = level.dmzModelArmor;
	if ( level.dmzModelWeapon == "" )
		level.dmzModelWeapon = level.dmzModelAmmo;
	if ( level.dmzModelWeapon == "" )
		printConsole( "CoDOL DMZ: no mounted loot model; pickups are invisible\n" );
}

dmz_set_callbacks( teamBased )
{
	level.onStartGameType = ::dmz_onStartGameType;
	level.getSpawnPoint = ::dmz_getSpawnPoint;
	level.onTimeLimit = ::dmz_onTimeLimit;
	if ( teamBased )
	{
		game["dialog"]["gametype"] = "tm_death";
		level.onSpawnPlayer = ::dmz_onSpawnPlayer;
		return;
	}
	game["dialog"]["gametype"] = "freeforall";
	level.giveSpawnLoadout = ::dmz_prepareDeploymentLoadout;
	level.onClientDeployment = ::dmz_deployClient;
	level.onPrematchCountdown = ::dmz_prematchCountdown;
	level.deferBotSpawn = true;
	level.dmzCountdown = max( 2, min( 45, r1m_dvarInt( "scr_dmz_prematch_seconds", 20 ) ) );
	level.onOneLeftEvent = ::dmz_onOneLeftEvent;
}

dmz_onOneLeftEvent( team )
{
	// DMZ is not last-man-standing; keep the match alive after bots/other players are gone.
	return false;
}

dmz_resolveModel( names )
{
	tokens = strTok( names, " " );
	for ( i = 0; i < tokens.size; i++ )
	{
		name = tokens[i];
		if ( codol_isModelMounted( name ) )
		{
			precacheModel( name );
			printConsole( "CoDOL DMZ: loot model " + name + "\n" );
			return name;
		}
	}
	return "";
}

dmz_lootModel( cat )
{
	if ( cat == "armor" && level.dmzModelArmor != "" )
		return level.dmzModelArmor;
	if ( cat == "ammo" && level.dmzModelAmmo != "" )
		return level.dmzModelAmmo;
	if ( cat == "health" && level.dmzModelHealth != "" )
		return level.dmzModelHealth;
	return level.dmzModelWeapon;
}

dmz_lootTables()
{
	all = [];
	all["pistol"] = strTok( "usp_mp magnumncm_mp deserteagle_mp m93_mp g18_mp tmp_mp fa1911ncm_mp pp2000_mp", " " );
	all["smg"] = strTok( "vector_mp ump45_mp aks74u_mp miniuzi_mp skorpion_mp p90_mp tommygun_mp mp5sdplus_mp mp5kdystopic_mp", " " );
	all["shotgun"] = strTok( "aa12_mp gpas12career_mp m1014_mp striker_mp spas12_mp csg12_mp model1887_mp", " " );
	all["rifle"] = strTok( "famas_mp m16_mp m4a1techcommon_mp acr_mp g36c_mp m4_mp type95_mp spbc_mp scar_mp akbp_mp tar21_mp tar21tech_mp fn2000_mp fn2000tech_mp ak47_mp type95tech_mp an94_mp arx51_mp m14ebr_mp scarsapr_mp m1garand_mp ff58_mp ak104manowar_mp ak47wrath_mp", " " );
	all["lmg"] = strTok( "l86_mp m240_mp aug_mp ariar_mp mg4dystopian_mp rpdpaladin_mp", " " );
	all["sniper"] = strTok( "bow_mp rsrt3_mp wa2000_mp m21ebr_mp cheytacseeker_mp msrmw_mp", " " );
	all["launcher"] = strTok( "crossbow_mp m79_mp rpg_mp at4_mp", " " );

	// drawn once per match so a later round precaches the same items
	if ( !isDefined( game["dmzLoot"] ) )
	{
		game["dmzLoot"] = [];
		foreach ( cat in getArrayKeys( all ) )
			game["dmzLoot"][ cat ] = r1m_shuffle( all[ cat ] );
	}
	level.dmzLoot = [];
	foreach ( cat in getArrayKeys( game["dmzLoot"] ) )
		level.dmzLoot[ cat ] = r1m_filterWeapons( game["dmzLoot"][ cat ], 3 );

	// mp/dmzLootSpawn_military.csv weights
	level.dmzWeights = [];
	level.dmzWeights["pistol"] = 5;
	level.dmzWeights["smg"] = 30;
	level.dmzWeights["shotgun"] = 20;
	level.dmzWeights["rifle"] = 50;
	level.dmzWeights["sniper"] = 15;
	level.dmzWeights["lmg"] = 25;
	level.dmzWeights["launcher"] = 10;
	level.dmzWeights["health"] = 5;
	level.dmzWeights["armor"] = 10;
	level.dmzWeights["ammo"] = 8;

	// tiered health amounts (health_1..5) clamped to player.maxhealth
	level.dmzHealthTiers = [];
	level.dmzHealthTiers[0] = 25;
	level.dmzHealthTiers[1] = 40;
	level.dmzHealthTiers[2] = 60;
	level.dmzHealthTiers[3] = 80;
	level.dmzHealthTiers[4] = 100;

	// mp/dmzCircleDamage.csv, one value a stage
	level.dmzStageDamage = [];
	level.dmzStageDamage[0] = 3;
	level.dmzStageDamage[1] = 5;
	level.dmzStageDamage[2] = 7.5;
	level.dmzStageDamage[3] = 11;
	level.dmzStageDamage[4] = 24.5;
	level.dmzStageDamage[5] = 49.5;
	level.dmzStageDamage[6] = 99;
}

dmz_onStartGameType()
{
	setClientNameMode( "auto_change" );
	if ( !isDefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	if ( level.gameType == "tdmz" )
	{
		setObjectiveText( "allies", &"OBJECTIVES_TDMZ" );
		setObjectiveText( "axis", &"OBJECTIVES_TDMZ" );
		setObjectiveScoreText( "allies", &"OBJECTIVES_TDMZ" );
		setObjectiveScoreText( "axis", &"OBJECTIVES_TDMZ" );
		setObjectiveHintText( "allies", &"OBJECTIVES_TDMZ" );
		setObjectiveHintText( "axis", &"OBJECTIVES_TDMZ" );
	}
	else
	{
		setObjectiveText( "allies", &"OBJECTIVES_DMZ" );
		setObjectiveText( "axis", &"OBJECTIVES_DMZ" );
		setObjectiveScoreText( "allies", &"OBJECTIVES_DMZ" );
		setObjectiveScoreText( "axis", &"OBJECTIVES_DMZ" );
		setObjectiveHintText( "allies", &"OBJECTIVES_DMZ" );
		setObjectiveHintText( "axis", &"OBJECTIVES_DMZ" );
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

	maps\mp\gametypes\_rank::registerScoreInfo( "kill", 1 );
	maps\mp\gametypes\_rank::registerScoreInfo( "headshot", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "assist", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "dmz_zone", 1 );

	level thread dmz_spawnLoot();
	level thread dmz_circle();
}

dmz_getSpawnPoint()
{
	if ( level.teamBased )
		return r1m_getSpawnPointTDM();
	return r1m_getSpawnPointDM();
}

dmz_onSpawnPlayer()
{
	self r1m_afterLoadout( ::dmz_giveStart );
}

dmz_giveStart()
{
	self r1m_giveOnly( level.dmzStart );
}

dmz_prepareDeploymentLoadout()
{
	self maps\mp\gametypes\_teams::playerModelForWeapon( level.dmzStart );
	self dmz_giveStart();
	self.r1mGiven = true;
	if ( !self isBot() )
		self.dmzDeployed = true;
}

dmz_deployClient()
{
	if ( self isBot() )
		return false;

	// The shared connect callback runs this after ClientBegin and player bookkeeping.
	// One-life DMZ admits players during deployment, not after combat starts.
	if ( gameFlag( "prematch_done" ) )
	{
		self maps\mp\gametypes\_menus::addToTeam( "spectator", true );
		self thread maps\mp\gametypes\_playerlogic::spawnSpectator();
		return true;
	}

	assignment = self maps\mp\gametypes\_menus::getTeamAssignment();
	self maps\mp\gametypes\_menus::addToTeam( assignment, true );

	// Keep the shared spawn path's internal class ID; giveSpawnLoadout supplies
	// the DMZ starter kit without reading multiplayer class tables.
	self.pers["class"] = "class0";
	self.class = self.pers["class"];
	self thread maps\mp\gametypes\_playerlogic::spawnClient();
	self thread dmz_deployStarterLoot();
	return true;
}

dmz_deployStarterLoot()
{
	level endon( "game_ended" );
	self endon( "disconnect" );
	for ( i = 0; i < 30 && ( !isAlive( self ) || self.sessionstate != "playing" ); i++ )
		wait 0.1;
	if ( !isAlive( self ) )
		return;
	origin = self.origin;
	for ( i = 0; i < 4; i++ )
	{
		ang = 45 + i * 90;
		point = origin + ( cos( ang ) * 110, sin( ang ) * 110, 48 );
		trace = bullettrace( point, point + ( 0, 0, -256 ), false, self );
		if ( isDefined( trace ) && isDefined( trace["position"] ) )
			point = trace["position"];
		else
			point = origin + ( cos( ang ) * 110, sin( ang ) * 110, 8 );
		dmz_spawnLootItem( point + ( 0, 0, 8 ) );
	}
}

dmz_hasDeployedHuman()
{
	foreach ( player in level.players )
	{
		if ( isDefined( player.dmzDeployed ) && player.sessionstate == "playing" )
			return true;
	}
	return false;
}

dmz_prematchCountdown()
{
	for ( ;; )
	{
		printConsole( "CoDOL DMZ: waiting for human deployment\n" );
		while ( !dmz_hasDeployedHuman() )
			wait 0.25;

		level.deferBotSpawn = false;
		printConsole( "CoDOL DMZ: deployment countdown ", level.dmzCountdown, "s\n" );
		maps\mp\gametypes\_gamelogic::matchStartTimer( "match_starting_in", level.dmzCountdown );
		if ( dmz_hasDeployedHuman() )
			return;
	}
}

dmz_pickCategory()
{
	total = 0;
	keys = getArrayKeys( level.dmzWeights );
	foreach ( cat in keys )
	{
		if ( cat != "health" && cat != "armor" && cat != "ammo" && ( !isDefined( level.dmzLoot[ cat ] ) || !level.dmzLoot[ cat ].size ) )
			continue;
		total += level.dmzWeights[ cat ];
	}
	if ( total <= 0 )
		return "health";
	r = randomInt( total );
	foreach ( cat in keys )
	{
		if ( cat != "health" && cat != "armor" && cat != "ammo" && ( !isDefined( level.dmzLoot[ cat ] ) || !level.dmzLoot[ cat ].size ) )
			continue;
		w = level.dmzWeights[ cat ];
		if ( r < w )
			return cat;
		r -= w;
	}
	return "health";
}

// every spawn point of every mode on the map is a loot point (3.19 maps carry none of their own)
dmz_lootPoints()
{
	points = [];
	foreach ( name in strTok( "mp_tdm_spawn mp_dm_spawn mp_dom_spawn mp_sab_spawn_allies mp_sab_spawn_axis mp_ctf_spawn_allies mp_ctf_spawn_axis mp_dd_spawn_attacker mp_dd_spawn_defender", " " ) )
	{
		foreach ( e in getEntArray( name, "classname" ) )
			points[ points.size ] = e.origin;
	}
	return r1m_shuffle( points );
}

dmz_spawnLootItem( origin )
{
	if ( !isDefined( level.dmzItems ) )
		level.dmzItems = [];
	cat = dmz_pickCategory();
	item = spawn( "script_model", origin );
	model = dmz_lootModel( cat );
	if ( model != "" )
		item setModel( model );
	item codol_dmzsetbroadcast();
	item.dmzCat = cat;
	if ( cat == "health" )
		item.dmzHeal = level.dmzHealthTiers[ randomInt( level.dmzHealthTiers.size ) ];
	else if ( cat != "armor" && cat != "ammo" )
		item.dmzWeapon = level.dmzLoot[ cat ][ randomInt( level.dmzLoot[ cat ].size ) ];
	item thread r1m_pollPickup( 40, undefined, ::dmz_take, 0 );
	level.dmzItems[ level.dmzItems.size ] = item;
	return item;
}

dmz_spawnLoot()
{
	points = dmz_lootPoints();
	max = r1m_dvarInt( "scr_" + level.gameType + "_lootCount", 60 );
	level.dmzItems = [];
	for ( i = 0; i < points.size && i < max; i++ )
		dmz_spawnLootItem( points[i] + ( 0, 0, 8 ) );
	level thread dmz_cleanupOnEnd();
}

dmz_cleanupOnEnd()
{
	level waittill( "game_ended" );
	foreach ( item in level.dmzItems )
	{
		if ( isDefined( item ) )
			item delete();
	}
	if ( isDefined( level.dmzCurAnchor ) )
		level.dmzCurAnchor delete();
	if ( isDefined( level.dmzNextAnchor ) )
		level.dmzNextAnchor delete();
}

dmz_take( player )
{
	if ( !isDefined( player ) || !isAlive( player ) )
		return;
	if ( self.dmzCat == "health" )
	{
		heal = 100;
		if ( isDefined( self.dmzHeal ) )
			heal = self.dmzHeal;
		player.health = min( player.maxhealth, player.health + heal );
	}
	else if ( self.dmzCat == "armor" )
		player _setPerk( "specialty_armorvest" );
	else if ( self.dmzCat == "ammo" )
	{
		foreach ( held in player getWeaponsListPrimaries() )
			player giveMaxAmmo( held );
	}
	else
	{
		w = self.dmzWeapon;
		// a pistol goes with the start weapon, anything else replaces the current primary
		if ( self.dmzCat != "pistol" )
		{
			foreach ( held in player getWeaponsListPrimaries() )
			{
				if ( weaponClass( held ) != "pistol" )
					player takeWeapon( held );
			}
		}
		else if ( player hasWeapon( level.dmzStart ) )
			player takeWeapon( level.dmzStart );
		player giveWeapon( w );
		player giveMaxAmmo( w );
		player switchToWeapon( w );
	}
	player playLocalSound( "scavenger_pack_pickup" );
	self delete();
}

dmz_circleChooseNext( centre, radius )
{
	nextRadius = radius * 0.7;
	if ( nextRadius < level.dmzCircleMin )
		nextRadius = level.dmzCircleMin;
	nextCentre = centre;
	alive = [];
	foreach ( player in level.players )
	{
		if ( isAlive( player ) )
			alive[ alive.size ] = player;
	}
	if ( alive.size )
	{
		target = alive[ randomInt( alive.size ) ].origin;
		step = distance2D( target, centre );
		if ( step > nextRadius * 0.5 )
			target = centre + vectorNormalize( ( target[0] - centre[0], target[1] - centre[1], 0 ) ) * ( nextRadius * 0.5 );
		nextCentre = ( target[0], target[1], centre[2] );
	}
	level.dmzNextCentre = nextCentre;
	level.dmzNextRadius = nextRadius;
}

dmz_circleAnchor( origin )
{
	anchor = spawn( "script_model", origin );
	if ( !isDefined( anchor ) )
		return undefined;
	anchor codol_dmzsetbroadcast();
	return anchor;
}

dmz_circleEmit()
{
	if ( isDefined( level.dmzCurAnchor ) )
	{
		r = level.dmzRadius;
		if ( r < 16 )
			r = 16;
		level.dmzCurAnchor codol_dmzsetcompassdisc( 2, r );
	}
	if ( isDefined( level.dmzNextAnchor ) && isDefined( level.dmzNextRadius ) )
	{
		r = level.dmzNextRadius;
		if ( r < 16 )
			r = 16;
		level.dmzNextAnchor codol_dmzsetcompassdisc( 6, r );
	}
}

dmz_circleRefresh()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		wait 0.25;
		dmz_circleEmit();
	}
}

dmz_circleApply( dmg, centre, radius )
{
	foreach ( player in level.players )
	{
		if ( !isAlive( player ) || player.sessionstate != "playing" )
			continue;
		inside = distance2D( player.origin, centre ) <= radius;
		if ( !inside )
			player thread [[ level.callbackPlayerDamage ]]( player, player, int( dmg + 0.5 ), 0, "MOD_TRIGGER_HURT", "none", player.origin, ( 0, 0, 0 ), "none", 0 );
		else if ( level.teamBased && isDefined( player.pers["team"] ) && ( player.pers["team"] == "allies" || player.pers["team"] == "axis" ) )
		{
			// tdmz: OBJECTIVES_TDMZ "score by safe zone": a point a second for each player inside
			maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( player.pers["team"], 1 );
		}
	}
}

dmz_circleInit()
{
	// first circle: the spread of the map's spawn points around its centre
	centre = level.mapCenter;
	radius = 0;
	foreach ( p in dmz_lootPoints() )
	{
		d = distance2D( p, centre );
		if ( d > radius )
			radius = d;
	}
	if ( radius < level.dmzCircleMin )
		radius = level.dmzCircleMin;

	dmz_circleChooseNext( centre, radius );
	level.dmzCurAnchor = dmz_circleAnchor( centre );
	level.dmzNextAnchor = dmz_circleAnchor( level.dmzNextCentre );
	level.dmzCentre = centre;
	level.dmzRadius = radius;
	printConsole( "CoDOL DMZ: circle ready radius ", radius, "\n" );
	dmz_circleEmit();
	level thread dmz_circleRefresh();
}

dmz_circleSetState( centre, radius )
{
	level.dmzCentre = centre;
	level.dmzRadius = radius;
	if ( isDefined( level.dmzCurAnchor ) )
		level.dmzCurAnchor.origin = centre;
}

dmz_circleSetAnchors( centre, radius, nextCentre )
{
	dmz_circleSetState( centre, radius );
	if ( isDefined( level.dmzNextAnchor ) )
		level.dmzNextAnchor.origin = nextCentre;
}

dmz_circleHold( dmg, centre, radius )
{
	nextDamage = getTime();
	end = getTime() + level.dmzCircleTime * 1000;
	while ( getTime() < end )
	{
		now = getTime();
		if ( now >= nextDamage )
		{
			dmz_circleApply( dmg, centre, radius );
			nextDamage = now + 1000;
		}
		wait 0.25;
	}
}

dmz_circleShrink( dmg, fromCentre, fromRadius, nextCentre, nextRadius )
{
	shrinkMs = level.dmzCircleShrinkTime * 1000;
	startTime = getTime();
	nextDamage = startTime;
	while ( getTime() < startTime + shrinkMs )
	{
		now = getTime();
		frac = ( now - startTime ) / ( 1.0 * shrinkMs );
		if ( frac > 1 )
			frac = 1;
		centre = fromCentre + ( nextCentre - fromCentre ) * frac;
		radius = fromRadius + ( nextRadius - fromRadius ) * frac;
		dmz_circleSetState( centre, radius );
		if ( now >= nextDamage )
		{
			dmz_circleApply( dmg, centre, radius );
			nextDamage = now + 1000;
		}
		wait 0.25;
	}
}

dmz_circle()
{
	level endon( "game_ended" );
	gameFlagWait( "prematch_done" );
	if ( !level.teamBased )
		printConsole( "CoDOL DMZ: combat started\n" );

	dmz_circleInit();
	stages = level.dmzStageDamage.size;
	for ( stage = 0; ; stage++ )
	{
		if ( stage >= stages )
			stage = stages - 1;
		dmg = level.dmzStageDamage[ stage ];
		centre = level.dmzCentre;
		radius = level.dmzRadius;
		nextCentre = level.dmzNextCentre;
		nextRadius = level.dmzNextRadius;
		dmz_circleSetAnchors( centre, radius, nextCentre );
		dmz_circleHold( dmg, centre, radius );
		if ( level.dmzCircleShrinkTime > 0 )
			dmz_circleShrink( dmg, centre, radius, nextCentre, nextRadius );
		dmz_circleSetState( nextCentre, nextRadius );
		playSoundOnPlayers( "mp_war_objective_lost" );
		dmz_circleChooseNext( nextCentre, nextRadius );
		if ( isDefined( level.dmzNextAnchor ) )
			level.dmzNextAnchor.origin = level.dmzNextCentre;
	}
}

dmz_onTimeLimit()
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
