// SPDX-License-Identifier: AGPL-3.0-or-later
// Shared core of dmz.gsc (3.19 row 39, free-for-all, one life) and tdmz.gsc (row 37, teams, safe-zone scored).
// Clean-room implementation matching the 11 retail 2020-2021 CoDOL 3.19 DMZ demo captures + 3.19 stringtables.

#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1_modes319;
#include maps\mp\gametypes\_r1_dmz319_world;

dmz_main( teamBased )
{
	if ( getDvar( "mapname" ) == "mp_background" )
		return;

	if ( !teamBased && getDvarInt( "scr_dmz_allow_bots" ) != 1 )
		setDvar( "scr_codol_bots", 0 );

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();
	dmz_register_dvars( teamBased );
	level.teamBased = teamBased;
	level.killstreakRewards = false;
	level.disableMusicAndDialog = true;
	level.dmzPeakAlive = 0;
	level.dmzShotsFired = 0;
	level.dmzLootCollected = 0;
	level.dmzDropsFinalized = false;
	level.dmzFirstBloodDone = false;
	level.dmzHalfDeadDone = false;
	level.dmzFinalThreeDone = false;
	level.dmzFinalTwoDone = false;
	codol_dmzsetmatchstat( 0, 0 );
	codol_dmzsetmatchstat( 3, 0 );
	codol_dmzsetmatchstat( 4, 1 );
	codol_dmzsetmatchstat( 5, 1 );
	dmz_read_circle_dvars();
	dmz_lootTables();
	level.dmzStart = "usp_mp";
	precacheItem( level.dmzStart );
	codol_dmzprecomposeweapon( level.dmzStart );
	precacheLocationSelector( "map_artillery_selector" );
	dmz_resolve_loot_models();
	dmzw_precache();
	r1m_wrapDamage( ::dmz_filterDamage );
	dmz_set_callbacks( teamBased );
}

dmz_register_dvars( teamBased )
{
	if ( teamBased )
	{
		registerTimeLimitDvar( level.gameType, 0, 0, 1440 );
		registerScoreLimitDvar( level.gameType, 5000, 0, 50000 );
		registerNumLivesDvar( level.gameType, 1, 0, 10 );
	}
	else
	{
		registerTimeLimitDvar( level.gameType, 15, 0, 1440 );
		registerScoreLimitDvar( level.gameType, 0, 0, 5000 );
		registerNumLivesDvar( level.gameType, 1, 0, 10 );
	}
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );
}

dmz_read_circle_dvars()
{
	level.dmzFirstHoldTime = r1m_dvarInt( "scr_" + level.gameType + "_firstCircleTime", 92 );
	if ( level.dmzFirstHoldTime < 10 )
		level.dmzFirstHoldTime = 10;
	level.dmzCircleTime = r1m_dvarInt( "scr_" + level.gameType + "_circleTime", 60 );
	if ( level.dmzCircleTime < 10 )
		level.dmzCircleTime = 10;
	level.dmzCircleMin = r1m_dvarInt( "scr_" + level.gameType + "_circleMin", 600 );
	if ( level.dmzCircleMin < 100 )
		level.dmzCircleMin = 100;
	level.dmzCircleShrinkTime = r1m_dvarInt( "scr_" + level.gameType + "_circleShrinkTime", 45 );
	if ( level.dmzCircleShrinkTime < 5 )
		level.dmzCircleShrinkTime = 5;
}

dmz_resolve_loot_models()
{
	level.dmzModelWeapon = dmz_resolveModel( "dmz_pickups_weapon bc_pickups_mountains_ammo_weapon_sh codo_lacquerbox_red weapon_oma_pack grenade_bag" );
	level.dmzModelArmor = dmz_resolveModel( "dmz_pickups_armor codo_lacquerbox_red weapon_oma_pack grenade_bag" );
	level.dmzModelAmmo = dmz_resolveModel( "bc_pickups_mountains_ammo_pistol_sh dmz_pickups_ammo_large grenade_bag weapon_oma_pack" );
	level.dmzModelAmmoShotgun = dmz_resolveModel( "bc_pickups_mountains_ammo_shotgun_sh bc_pickups_mountains_ammo_pistol_sh grenade_bag" );
	level.dmzModelAmmoRifle = dmz_resolveModel( "bc_pickups_mountains_ammo_weapon_sh bc_pickups_mountains_ammo_pistol_sh grenade_bag" );
	level.dmzModelAmmoSniper = dmz_resolveModel( "bc_pickups_mountains_ammo_sniperrifle_sh bc_pickups_mountains_ammo_pistol_sh grenade_bag" );
	level.dmzModelHealth = dmz_resolveModel( "bc_pickups_mountains_recover_sh dmz_pickups_armor grenade_bag weapon_oma_pack" );
	level.dmzModelPerk = dmz_resolveModel( "bc_pickups_mountains_perk_sh codo_lacquerbox_red dmz_pickups_armor grenade_bag" );
	level.dmzModelAttach = dmz_resolveModel( "bc_pickups_mountains_attachment_sh grenade_bag weapon_oma_pack" );
	level.dmzModelLethal = dmz_resolveModel( "weapon_m67_grenade weapon_semtex_grenade grenade_bag codo_lacquerbox_red" );
	level.dmzModelTactical = dmz_resolveModel( "weapon_us_smoke_grenade weapon_m84_flashbang_grenade_burnt grenade_bag" );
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
	level.onPlayerKilled = ::dmz_onPlayerKilled;
	level.onSpawnPlayer = ::dmz_onSpawnPlayer;
	if ( teamBased )
	{
		game["dialog"]["gametype"] = "tm_death";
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
	if ( level.dmzPeakAlive < 2 )
		return false;
	lastPlayer = getLastLivingPlayer();
	if ( !isDefined( lastPlayer ) )
		return false;
	thread maps\mp\gametypes\_gamelogic::endGame( lastPlayer, &"DMZ_HUNGER_LAST_SURVIVOR" );
	return true;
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
	if ( cat == "health" && level.dmzModelHealth != "" )
		return level.dmzModelHealth;
	if ( cat == "perk" && level.dmzModelPerk != "" )
		return level.dmzModelPerk;
	if ( cat == "attach" && level.dmzModelAttach != "" )
		return level.dmzModelAttach;
	if ( cat == "lethal" && level.dmzModelLethal != "" )
		return level.dmzModelLethal;
	if ( cat == "tactical" && level.dmzModelTactical != "" )
		return level.dmzModelTactical;
	if ( cat == "ammo" )
		return dmz_ammoModel();
	return level.dmzModelWeapon;
}

dmz_ammoModel()
{
	r = randomInt( 4 );
	if ( r == 1 && level.dmzModelAmmoShotgun != "" )
		return level.dmzModelAmmoShotgun;
	if ( r == 2 && level.dmzModelAmmoRifle != "" )
		return level.dmzModelAmmoRifle;
	if ( r == 3 && level.dmzModelAmmoSniper != "" )
		return level.dmzModelAmmoSniper;
	if ( level.dmzModelAmmo != "" )
		return level.dmzModelAmmo;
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

	if ( !isDefined( game["dmzLoot"] ) )
	{
		game["dmzLoot"] = [];
		foreach ( cat in getArrayKeys( all ) )
			game["dmzLoot"][ cat ] = r1m_shuffle( all[ cat ] );
	}
	level.dmzLoot = [];
	foreach ( cat in getArrayKeys( game["dmzLoot"] ) )
	{
		level.dmzLoot[ cat ] = r1m_filterWeapons( game["dmzLoot"][ cat ], 3 );
		for ( i = 0; i < level.dmzLoot[ cat ].size; i++ )
			codol_dmzprecomposeweapon( level.dmzLoot[ cat ][ i ] );
	}
	dmz_initGearTables();
	dmz_initLootWeights();
}

dmz_initGearTables()
{
	level.dmzLethals = r1m_filterWeapons( strTok( "frag_grenade_mp semtex_mp c4_mp claymore_mp throwingknife_mp", " " ), 5 );
	level.dmzTacticals = r1m_filterWeapons( strTok( "smoke_grenade_mp flash_grenade_mp concussion_grenade_mp", " " ), 3 );
	level.dmzPerks = strTok( "specialty_hardwire specialty_fasthands specialty_coldblooded specialty_dexterity specialty_toughness specialty_engineer specialty_marathon specialty_lightweight specialty_awareness specialty_tactical_mask specialty_heartbreaker specialty_flakjacket", " " );
	level.dmzArmorTiers = [];
	level.dmzArmorTiers[0] = 40;
	level.dmzArmorTiers[1] = 75;
	level.dmzArmorTiers[2] = 120;
	level.dmzArmorTiers[3] = 200;
	level.dmzAttachRows = [];
	level.dmzAttachRows[0] = 1;
	level.dmzAttachRows[1] = 2;
	level.dmzAttachRows[2] = 3;
	level.dmzAttachRows[3] = 4;
	level.dmzAttachRows[4] = 7;
	level.dmzAttachRows[5] = 8;
	level.dmzAttachRows[6] = 11;
	level.dmzAttachRows[7] = 16;
	level.dmzAttachNames = [];
	level.dmzAttachNames[0] = "Silencer";
	level.dmzAttachNames[1] = "ACOG Scope";
	level.dmzAttachNames[2] = "Quickdraw";
	level.dmzAttachNames[3] = "EOTech Sight";
	level.dmzAttachNames[4] = "Extended Mags";
	level.dmzAttachNames[5] = "Fast Mags";
	level.dmzAttachNames[6] = "RMR Sight";
	level.dmzAttachNames[7] = "Thermal Scope";
}

dmz_initLootWeights()
{
	level.dmzWeights = [];
	level.dmzWeights["pistol"] = 4;
	level.dmzWeights["smg"] = 10;
	level.dmzWeights["shotgun"] = 8;
	level.dmzWeights["rifle"] = 16;
	level.dmzWeights["sniper"] = 6;
	level.dmzWeights["lmg"] = 7;
	level.dmzWeights["launcher"] = 3;
	level.dmzWeights["armor"] = 18;
	level.dmzWeights["ammo"] = 16;
	level.dmzWeights["health"] = 14;
	level.dmzWeights["lethal"] = 12;
	level.dmzWeights["tactical"] = 10;
	level.dmzWeights["perk"] = 10;
	level.dmzWeights["attach"] = 8;

	level.dmzHealthTiers = [];
	level.dmzHealthTiers[0] = 25;
	level.dmzHealthTiers[1] = 40;
	level.dmzHealthTiers[2] = 60;
	level.dmzHealthTiers[3] = 80;
	level.dmzHealthTiers[4] = 125;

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

	dmz_setObjectiveStrings();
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

	dmzw_applyPrematchAtmosphere();
	level thread dmz_spawnLoot();
	level thread dmz_circle();
	level thread dmzw_runDayCycle();
	level thread dmzw_airdropLoop( ::dmz_takeAirdrop );
	level thread dmzw_endSequence();
	level thread dmz_trackPeakAlive();
}

dmz_setObjectiveStrings()
{
	key = &"OBJECTIVES_DMZ";
	if ( level.gameType == "tdmz" )
		key = &"OBJECTIVES_TDMZ";
	setObjectiveText( "allies", key );
	setObjectiveText( "axis", key );
	setObjectiveScoreText( "allies", key );
	setObjectiveScoreText( "axis", key );
	setObjectiveHintText( "allies", key );
	setObjectiveHintText( "axis", key );
}

dmz_trackPeakAlive()
{
	level endon( "game_ended" );
	gameFlagWait( "prematch_done" );
	dmz_finalizeDropZones();
	for ( i = 0; i < 10; i++ )
	{
		alive = dmz_countAlive();
		if ( alive > level.dmzPeakAlive )
			level.dmzPeakAlive = alive;
		wait 0.5;
	}
}

dmz_countAlive()
{
	count = 0;
	foreach ( p in level.players )
	{
		if ( isDefined( p ) && isAlive( p ) && p.sessionstate == "playing" )
			count++;
	}
	return count;
}

dmz_getSpawnPoint()
{
	if ( level.teamBased )
		return r1m_getSpawnPointTDM();
	return r1m_getSpawnPointDM();
}

dmz_applyClientPresentation()
{
	if ( self isBot() )
		return;
	map = getDvar( "mapname" );
	if ( map == "mp_battlecity" )
	{
		self setReverb( "snd_enveffectsprio_level", "plain", 1, 0.3, 1.4 );
		self setClientDvars( "0195", "UK_M2_", "cg_vo_prefix", "UK_M2_" );
	}
	else
	{
		self setReverb( "snd_enveffectsprio_level", "plain", 1, 0.15, 0.8 );
		self setClientDvars( "0195", "UK_M1_", "cg_vo_prefix", "UK_M1_" );
	}
	self setClientDvars( "ui_DMKillScore", "1", "0201", "1", "605", "0" );
	if ( !gameFlag( "prematch_done" ) )
	{
		self setBlurForPlayer( 4.0, 0.3 );
		self ShowHudSplash( "round_start", 0 );
	}
}

dmz_updateGearScore()
{
	score = 0;
	if ( isDefined( self.dmzArmor ) && self.dmzArmor > 0 )
		score += int( self.dmzArmor * 3 );
	if ( isDefined( self.dmzPerkCount ) )
		score += self.dmzPerkCount * 100;
	if ( isDefined( self.dmzAttachCount ) )
		score += self.dmzAttachCount * 100;
	if ( isDefined( self.dmzEquippedAttach ) )
		score += self.dmzEquippedAttach * 50;
	if ( isDefined( self.dmzLethal ) && self.dmzLethal != "none" )
		score += 75;
	if ( isDefined( self.dmzTactical ) && self.dmzTactical != "none" )
		score += 75;
	foreach ( held in self getWeaponsListPrimaries() )
	{
		cls = weaponClass( held );
		if ( cls == "pistol" )
			score += 150;
		else if ( cls == "smg" || cls == "spread" )
			score += 450;
		else
			score += 650;
	}
	self codol_setzmscorestat( 3, score );
}

dmz_trackShots()
{
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "weapon_fired" );
		level.dmzShotsFired++;
		codol_dmzsetmatchstat( 0, level.dmzShotsFired );
	}
}

dmz_watchUseKey( eventName, slotKind, slotIdx )
{
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( eventName );
		if ( !isAlive( self ) || self.sessionstate != "playing" )
			continue;
		if ( slotKind == "medkit" )
			self dmz_useMedkit();
		else
			self dmz_useAttachSlot( slotIdx );
	}
}

dmz_bindBagHotkeys()
{
	if ( self isBot() )
		return;
	self notifyOnPlayerCommand( "dmz_use_medkit", "+actionslot 2" );
	self notifyOnPlayerCommand( "dmz_use_att0", "+actionslot 3" );
	self notifyOnPlayerCommand( "dmz_use_att1", "+actionslot 4" );
	self notifyOnPlayerCommand( "dmz_use_att2", "+actionslot 5" );
	self thread dmz_watchUseKey( "dmz_use_medkit", "medkit", 0 );
	self thread dmz_watchUseKey( "dmz_use_att0", "attach", 0 );
	self thread dmz_watchUseKey( "dmz_use_att1", "attach", 1 );
	self thread dmz_watchUseKey( "dmz_use_att2", "attach", 2 );
}

dmz_useMedkit()
{
	if ( !isDefined( self.dmzHealthPacks ) || self.dmzHealthPacks <= 0 )
	{
		self iPrintLn( "No medkits in inventory." );
		return;
	}
	if ( self.health >= self.maxhealth )
	{
		self iPrintLn( "Health is already full." );
		return;
	}
	self.dmzHealthPacks--;
	self codol_dmzsetbagslot( 14, self.dmzHealthPacks );
	self.health = int( min( self.maxhealth, self.health + 50 ) );
	self playLocalSound( "scavenger_pack_pickup" );
	self iPrintLn( "Used Medkit (+50 HP, " + self.dmzHealthPacks + " left)" );
}

dmz_useAttachSlot( slotIdx )
{
	if ( !isDefined( self.dmzAttachBag ) || !isDefined( self.dmzAttachBag[ slotIdx ] ) || self.dmzAttachBag[ slotIdx ] < 0 )
		return;
	idx = self.dmzAttachBag[ slotIdx ];
	self.dmzAttachBag[ slotIdx ] = -1;
	self codol_dmzsetbagslot( 11 + slotIdx, 0 );
	if ( !isDefined( self.dmzEquippedAttach ) )
		self.dmzEquippedAttach = 0;
	self.dmzEquippedAttach++;
	cur = self getCurrentWeapon();
	if ( isDefined( cur ) && cur != "" && cur != "none" )
		self giveMaxAmmo( cur );
	if ( idx == 2 || idx == 5 )
		self setPerk( "specialty_fastreload" );
	self dmz_updateGearScore();
	self playLocalSound( "scavenger_pack_pickup" );
	self iPrintLn( "Equipped " + level.dmzAttachNames[ idx ] + "!" );
}

dmz_onSpawnPlayer()
{
	self.maxhealth = 125;
	self.health = 125;
	self.dmzArmor = 0;
	self.dmzLethal = "none";
	self.dmzTactical = "none";
	self.dmzPerkCount = 0;
	self.dmzAttachCount = 0;
	self.dmzEquippedAttach = 0;
	self.dmzHealthPacks = 0;
	self.dmzAttachBag = [];
	self.dmzAttachBag[0] = -1;
	self.dmzAttachBag[1] = -1;
	self.dmzAttachBag[2] = -1;
	self codol_setarmor( 0 );
	self codol_dmzsetbagslot( 11, 0 );
	self codol_dmzsetbagslot( 12, 0 );
	self codol_dmzsetbagslot( 13, 0 );
	self codol_dmzsetbagslot( 14, 0 );
	self dmz_updateGearScore();
	self dmz_applyClientPresentation();
	self thread dmz_trackShots();
	self dmz_bindBagHotkeys();
	if ( level.teamBased )
		self r1m_afterLoadout( ::dmz_giveStart );
	if ( level.dmzHypoxiaActive )
		self allowSprint( false );
	if ( !self isBot() && !gameFlag( "prematch_done" ) )
		self thread dmz_dropZoneSelect();
}

dmz_giveStart()
{
	self r1m_giveOnly( level.dmzStart );
	self.maxhealth = 125;
	self.health = 125;
	self dmz_updateGearScore();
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

	if ( gameFlag( "prematch_done" ) )
	{
		self maps\mp\gametypes\_menus::addToTeam( "spectator", true );
		self thread maps\mp\gametypes\_playerlogic::spawnSpectator();
		return true;
	}

	assignment = self maps\mp\gametypes\_menus::getTeamAssignment();
	self maps\mp\gametypes\_menus::addToTeam( assignment, true );
	self.pers["class"] = "class0";
	self.class = self.pers["class"];
	self thread maps\mp\gametypes\_playerlogic::spawnClient();
	return true;
}

dmz_groundTrace( pos, ignoreEnt )
{
	top = ( pos[0], pos[1], pos[2] + 64 );
	bot = ( pos[0], pos[1], pos[2] - 512 );
	tr = bullettrace( top, bot, false, ignoreEnt );
	if ( isDefined( tr ) && isDefined( tr["position"] ) )
		return tr["position"];
	return pos;
}

dmz_resolveDropPoint( rawPos )
{
	nodes = getAllNodes();
	bestNode = undefined;
	bestDist = 1488;
	if ( isDefined( nodes ) && nodes.size > 0 )
	{
		for ( i = 0; i < nodes.size; i++ )
		{
			node = nodes[i];
			if ( !isDefined( node ) || !isDefined( node.origin ) )
				continue;
			d = distance2D( rawPos, node.origin );
			if ( d < bestDist )
			{
				bestDist = d;
				bestNode = node.origin;
			}
		}
	}
	if ( isDefined( bestNode ) )
		return dmz_groundTrace( bestNode, undefined ) + ( 0, 0, 4 );
	top = ( rawPos[0], rawPos[1], 4000 );
	bot = ( rawPos[0], rawPos[1], -2000 );
	tr = bullettrace( top, bot, false, undefined );
	if ( isDefined( tr ) && isDefined( tr["position"] ) )
		return tr["position"] + ( 0, 0, 4 );
	return dmz_groundTrace( rawPos, undefined ) + ( 0, 0, 4 );
}

dmz_clearDropAnchor()
{
	if ( !isDefined( self.dmzDropAnchor ) )
		return;
	self.dmzDropAnchor codol_dmzclearcompassdisc();
	self.dmzDropAnchor delete();
	self.dmzDropAnchor = undefined;
}

dmz_dropDiscLoop()
{
	self endon( "disconnect" );
	level endon( "prematch_done" );
	level endon( "game_ended" );
	for ( ;; )
	{
		if ( isDefined( self.dmzDropAnchor ) )
			self.dmzDropAnchor codol_dmzsetcompassdisc( 5, 1488 );
		wait 0.35;
	}
}

dmz_dropWatchDisconnect()
{
	level endon( "game_ended" );
	self waittill( "disconnect" );
	self dmz_clearDropAnchor();
}

dmz_dropZoneSelect()
{
	if ( isDefined( self.dmzDropWatching ) && self.dmzDropWatching )
		return;
	self.dmzDropWatching = true;
	self endon( "disconnect" );
	level endon( "prematch_done" );
	level endon( "game_ended" );
	self thread dmz_dropWatchDisconnect();
	for ( i = 0; i < 40 && ( !isAlive( self ) || self.sessionstate != "playing" ); i++ )
		wait 0.05;
	if ( !isAlive( self ) || gameFlag( "prematch_done" ) )
		return;
	self beginLocationSelection( "map_artillery_selector", 0, 1488 );
	self iPrintLn( "Select your drop zone on the map (Left-Click to mark)." );
	self thread dmz_dropDiscLoop();
	for ( ;; )
	{
		self waittill( "confirm_location", pickPos, pickYaw );
		if ( gameFlag( "prematch_done" ) )
			return;
		resolved = dmz_resolveDropPoint( pickPos );
		self.dmzDropOrigin = resolved;
		if ( !isDefined( self.dmzDropAnchor ) )
		{
			self.dmzDropAnchor = spawn( "script_model", resolved );
			if ( isDefined( self.dmzDropAnchor ) )
				self.dmzDropAnchor codol_dmzsetbroadcast();
		}
		else
			self.dmzDropAnchor.origin = resolved;
		if ( isDefined( self.dmzDropAnchor ) )
			self.dmzDropAnchor codol_dmzsetcompassdisc( 5, 1488 );
		self playLocalSound( "scavenger_pack_pickup" );
		self iPrintLn( "Drop zone marked! Click again to move before match start." );
	}
}

dmz_spawnStarterLootAt( origin )
{
	cats = strTok( "rifle armor lethal tactical perk health", " " );
	for ( i = 0; i < cats.size; i++ )
	{
		ang = i * 60;
		raw = origin + ( cos( ang ) * 160, sin( ang ) * 160, 16 );
		pt = dmz_groundTrace( raw, undefined );
		dmz_spawnLootItem( pt, cats[i] );
	}
}

dmz_finalizeDropZones()
{
	if ( level.dmzDropsFinalized )
		return;
	level.dmzDropsFinalized = true;
	if ( !level.teamBased )
		level.disableSpawning = true;
	codol_dmzsetmatchstat( 4, 0 );
	foreach ( p in level.players )
	{
		if ( !isDefined( p ) )
			continue;
		p dmz_clearDropAnchor();
		p.dmzDropWatching = false;
		if ( p isBot() )
			continue;
		p endLocationSelection();
		p setBlurForPlayer( 0, 0.3 );
		p closeMenu();
		if ( isAlive( p ) && p.sessionstate == "playing" )
		{
			if ( isDefined( p.dmzDropOrigin ) )
				p setOrigin( p.dmzDropOrigin );
			dmz_spawnStarterLootAt( p.origin );
		}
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

dmz_countdownAudio( totalSec )
{
	level endon( "game_ended" );
	level endon( "prematch_done" );
	dmzw_playLocalAll( "BC_1mc_prepare_yourselves" );
	musicStop( 0 );
	musicPlay( "bc_intro_countdown" );
	if ( totalSec >= 16 )
	{
		wait 6.2;
		dmzw_playLocalAll( "BC_1mc_choose_location" );
		remain = totalSec - 8.7;
		if ( remain > 0 )
			wait remain;
		dmzw_playLocalAll( "BC_1mc_game_starts" );
	}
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
		level thread dmz_countdownAudio( level.dmzCountdown );
		maps\mp\gametypes\_gamelogic::matchStartTimer( "match_starting_in", level.dmzCountdown );
		if ( dmz_hasDeployedHuman() )
		{
			dmz_finalizeDropZones();
			return;
		}
	}
}

dmz_filterDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc )
{
	if ( !isDefined( self.dmzArmor ) || self.dmzArmor <= 0 )
		return iDamage;
	if ( sMeansOfDeath == "MOD_TRIGGER_HURT" || sMeansOfDeath == "MOD_FALLING" )
		return iDamage;
	absorbed = int( iDamage * 0.5 );
	if ( absorbed < 1 )
		absorbed = 1;
	if ( absorbed >= self.dmzArmor )
	{
		absorbed = self.dmzArmor;
		self.dmzArmor = 0;
		self codol_setarmor( 0 );
		self dmz_updateGearScore();
		if ( !self isBot() )
			self playLocalSound( "armor_break" );
		if ( isDefined( eAttacker ) && isPlayer( eAttacker ) && eAttacker != self && !eAttacker isBot() )
			eAttacker playLocalSound( "armor_break" );
	}
	else
	{
		self.dmzArmor -= absorbed;
		self codol_setarmor( self.dmzArmor );
		self dmz_updateGearScore();
	}
	return iDamage - absorbed;
}

dmz_onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration, lifeId )
{
	if ( !self isBot() )
		self codol_dmzsetgastint( 0, 0 );
	if ( !level.teamBased && gameFlag( "prematch_done" ) )
	{
		self.pers["lives"] = 0;
		level.disableSpawning = true;
		if ( !self isBot() )
			self iPrintLnBold( "Eliminated!" );
	}
	dmz_handleFirstBlood( attacker );
	dmz_handleKillVoiceover( attacker, sMeansOfDeath );
	dmz_checkSurvivorMilestones();
}

dmz_handleFirstBlood( attacker )
{
	if ( level.dmzFirstBloodDone )
		return;
	if ( !isDefined( attacker ) || !isPlayer( attacker ) || attacker == self )
		return;
	level.dmzFirstBloodDone = true;
	if ( !attacker isBot() )
		attacker ShowHudSplash( "dmz_firstblood", 0 );
	dmzw_splashAll( "callout_dmz_firstblood", 2 );
	dmzw_playLocalAll( "BC_1mc_first_blood" );
}

dmz_handleKillVoiceover( attacker, sMeansOfDeath )
{
	if ( sMeansOfDeath == "MOD_TRIGGER_HURT" )
	{
		dmzw_playLocalAll( "BC_1mc_killed_by_circle" );
		return;
	}
	if ( isDefined( attacker ) && isPlayer( attacker ) && attacker != self )
		dmzw_playLocalAll( "BC_1mc_contestant_killed" );
}

dmz_checkSurvivorMilestones()
{
	if ( level.teamBased || level.dmzPeakAlive < 4 )
		return;
	alive = dmz_countAlive();
	if ( !level.dmzHalfDeadDone && alive <= int( level.dmzPeakAlive / 2 ) )
	{
		level.dmzHalfDeadDone = true;
		dmzw_playLocalAll( "BC_1mc_half_dead" );
		return;
	}
	if ( !level.dmzFinalThreeDone && alive == 3 )
	{
		level.dmzFinalThreeDone = true;
		dmzw_playLocalAll( "BC_1mc_final_3" );
		return;
	}
	if ( !level.dmzFinalTwoDone && alive == 2 )
	{
		level.dmzFinalTwoDone = true;
		dmzw_playLocalAll( "BC_1mc_2_contestants_left" );
	}
}

dmz_catAvailable( cat )
{
	if ( cat == "health" || cat == "armor" || cat == "ammo" || cat == "perk" || cat == "attach" )
		return true;
	if ( cat == "lethal" )
		return isDefined( level.dmzLethals ) && level.dmzLethals.size > 0;
	if ( cat == "tactical" )
		return isDefined( level.dmzTacticals ) && level.dmzTacticals.size > 0;
	return isDefined( level.dmzLoot[ cat ] ) && level.dmzLoot[ cat ].size > 0;
}

dmz_pickCategory()
{
	total = 0;
	keys = getArrayKeys( level.dmzWeights );
	foreach ( cat in keys )
	{
		if ( !dmz_catAvailable( cat ) )
			continue;
		total += level.dmzWeights[ cat ];
	}
	if ( total <= 0 )
		return "health";
	r = randomInt( total );
	foreach ( cat in keys )
	{
		if ( !dmz_catAvailable( cat ) )
			continue;
		w = level.dmzWeights[ cat ];
		if ( r < w )
			return cat;
		r -= w;
	}
	return "health";
}

dmz_collectSpawnOrigins()
{
	spawns = [];
	foreach ( name in strTok( "mp_tdm_spawn mp_dm_spawn mp_dom_spawn mp_sab_spawn_allies mp_sab_spawn_axis mp_ctf_spawn_allies mp_ctf_spawn_axis mp_dd_spawn_attacker mp_dd_spawn_defender", " " ) )
	{
		foreach ( e in getEntArray( name, "classname" ) )
			spawns[ spawns.size ] = e.origin;
	}
	return spawns;
}

dmz_pointFarFromAll( pt, list, minDistSq )
{
	for ( i = 0; i < list.size; i++ )
	{
		if ( distanceSquared( pt, list[i] ) < minDistSq )
			return false;
	}
	return true;
}

dmz_lootPoints( maxCount )
{
	spawns = dmz_collectSpawnOrigins();
	raw = [];
	nodes = getAllNodes();
	if ( isDefined( nodes ) && nodes.size > 0 )
	{
		for ( i = 0; i < nodes.size; i++ )
		{
			if ( isDefined( nodes[i] ) && isDefined( nodes[i].origin ) )
				raw[ raw.size ] = nodes[i].origin;
		}
	}
	if ( raw.size < maxCount )
	{
		for ( i = 0; i < spawns.size; i++ )
			raw[ raw.size ] = spawns[i] + ( 96, 0, 0 );
	}
	raw = r1m_shuffle( raw );
	picked = [];
	for ( i = 0; i < raw.size && picked.size < maxCount; i++ )
	{
		pt = raw[i];
		if ( !dmz_pointFarFromAll( pt, spawns, 19600 ) )
			continue;
		if ( !dmz_pointFarFromAll( pt, picked, 102400 ) )
			continue;
		picked[ picked.size ] = dmz_groundTrace( pt, undefined );
	}
	return picked;
}

dmz_spawnLootItem( origin, forcedCat )
{
	if ( !isDefined( level.dmzItems ) )
		level.dmzItems = [];
	cat = dmz_pickCategory();
	if ( isDefined( forcedCat ) && forcedCat != "" && dmz_catAvailable( forcedCat ) )
		cat = forcedCat;
	item = spawn( "script_model", origin );
	if ( !isDefined( item ) )
		return undefined;
	model = dmz_lootModel( cat );
	if ( model != "" )
		item setModel( model );
	item.dmzCat = cat;
	dmz_populateItemPayload( item, cat );
	item thread r1m_pollPickup( 64, undefined, ::dmz_take, 0 );
	level.dmzItems[ level.dmzItems.size ] = item;
	return item;
}

dmz_populateItemPayload( item, cat )
{
	if ( cat == "health" )
		item.dmzHeal = level.dmzHealthTiers[ randomInt( level.dmzHealthTiers.size ) ];
	else if ( cat == "armor" )
		item.dmzArmorTier = level.dmzArmorTiers[ randomInt( level.dmzArmorTiers.size ) ];
	else if ( cat == "lethal" )
		item.dmzOffhand = level.dmzLethals[ randomInt( level.dmzLethals.size ) ];
	else if ( cat == "tactical" )
		item.dmzOffhand = level.dmzTacticals[ randomInt( level.dmzTacticals.size ) ];
	else if ( cat == "perk" )
		item.dmzPerk = level.dmzPerks[ randomInt( level.dmzPerks.size ) ];
	else if ( cat == "attach" )
		item.dmzAttachIdx = randomInt( level.dmzAttachRows.size );
	else if ( cat != "ammo" )
		item.dmzWeapon = level.dmzLoot[ cat ][ randomInt( level.dmzLoot[ cat ].size ) ];
}

dmz_spawnLoot()
{
	maxCount = r1m_dvarInt( "scr_" + level.gameType + "_lootCount", 150 );
	points = dmz_lootPoints( maxCount );
	level.dmzItems = [];
	for ( i = 0; i < points.size && i < maxCount; i++ )
		dmz_spawnLootItem( points[i], undefined );
	printConsole( "CoDOL DMZ: spawned ", level.dmzItems.size, " ground loot items\n" );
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

dmz_giveLootWeapon( player, cat, weapon )
{
	if ( cat != "pistol" )
	{
		foreach ( held in player getWeaponsListPrimaries() )
		{
			if ( weaponClass( held ) != "pistol" )
				player takeWeapon( held );
		}
	}
	else if ( player hasWeapon( level.dmzStart ) )
		player takeWeapon( level.dmzStart );
	player giveWeapon( weapon );
	player giveMaxAmmo( weapon );
	player switchToWeapon( weapon );
	player dmz_updateGearScore();
}

dmz_recordLootPickup()
{
	level.dmzLootCollected++;
	codol_dmzsetmatchstat( 3, level.dmzLootCollected );
}

dmz_takeOffhand( player, cat, weapon )
{
	if ( !isDefined( weapon ) || weapon == "" )
		return "";
	player giveWeapon( weapon );
	player setWeaponAmmoClip( weapon, 2 );
	if ( cat == "lethal" )
		player.dmzLethal = weapon;
	else
		player.dmzTactical = weapon;
	lethal = "none";
	tactical = "none";
	if ( isDefined( player.dmzLethal ) && player.dmzLethal != "" )
		lethal = player.dmzLethal;
	if ( isDefined( player.dmzTactical ) && player.dmzTactical != "" )
		tactical = player.dmzTactical;
	player setOffhandEquipment( lethal, "none", tactical );
	player dmz_updateGearScore();
	return "Picked up " + weapon;
}

dmz_takePerk( player, perk )
{
	if ( !isDefined( perk ) || perk == "" )
		return "";
	if ( !player hasPerk( perk ) )
	{
		player setPerk( perk );
		if ( !isDefined( player.dmzPerkCount ) )
			player.dmzPerkCount = 0;
		player.dmzPerkCount++;
		player dmz_updateGearScore();
	}
	return "Picked up Perk: " + perk;
}

dmz_takeAttach( player, idx )
{
	if ( !isDefined( idx ) || idx < 0 || idx >= level.dmzAttachRows.size )
		return "";
	if ( !isDefined( player.dmzAttachBag ) )
	{
		player.dmzAttachBag = [];
		player.dmzAttachBag[0] = -1;
		player.dmzAttachBag[1] = -1;
		player.dmzAttachBag[2] = -1;
	}
	slotIdx = 0;
	for ( s = 0; s < 3; s++ )
	{
		if ( player.dmzAttachBag[ s ] < 0 )
		{
			slotIdx = s;
			break;
		}
	}
	player.dmzAttachBag[ slotIdx ] = idx;
	row = level.dmzAttachRows[ idx ];
	player codol_dmzsetbagslot( 11 + slotIdx, ( row * 2 ) + 1 );
	if ( !isDefined( player.dmzAttachCount ) )
		player.dmzAttachCount = 0;
	if ( player.dmzAttachCount < 3 )
		player.dmzAttachCount++;
	player dmz_updateGearScore();
	keyNum = 5 + slotIdx;
	return "Picked up " + level.dmzAttachNames[ idx ] + " (Press " + keyNum + " to equip)";
}

dmz_takeHealth( player, heal )
{
	if ( !isDefined( heal ) )
		heal = 50;
	if ( !isDefined( player.dmzHealthPacks ) )
		player.dmzHealthPacks = 0;
	if ( player.dmzHealthPacks < 5 )
	{
		player.dmzHealthPacks++;
		player codol_dmzsetbagslot( 14, player.dmzHealthPacks );
		return "Picked up Medkit (Press 4 to heal, " + player.dmzHealthPacks + "/5)";
	}
	if ( player.health < player.maxhealth )
	{
		player.health = int( min( player.maxhealth, player.health + heal ) );
		return "Medkit bag full - healed +" + heal + " HP";
	}
	return "Medkit bag full (5/5)";
}

dmz_takeArmor( player, tier )
{
	if ( !isDefined( tier ) )
		tier = 100;
	cur = 0;
	if ( isDefined( player.dmzArmor ) )
		cur = player.dmzArmor;
	next = cur + tier;
	if ( next > 200 )
		next = 200;
	player.dmzArmor = next;
	player codol_setarmor( next );
	player dmz_updateGearScore();
	return "Picked up Body Armor (" + next + "/200)";
}

dmz_take( player )
{
	if ( !isDefined( player ) || !isAlive( player ) )
		return;
	msg = "";
	if ( self.dmzCat == "health" )
		msg = dmz_takeHealth( player, self.dmzHeal );
	else if ( self.dmzCat == "armor" )
		msg = dmz_takeArmor( player, self.dmzArmorTier );
	else if ( self.dmzCat == "ammo" )
	{
		foreach ( held in player getWeaponsListPrimaries() )
			player giveMaxAmmo( held );
		msg = "Picked up Ammo Pack";
	}
	else if ( self.dmzCat == "lethal" || self.dmzCat == "tactical" )
		msg = dmz_takeOffhand( player, self.dmzCat, self.dmzOffhand );
	else if ( self.dmzCat == "perk" )
		msg = dmz_takePerk( player, self.dmzPerk );
	else if ( self.dmzCat == "attach" )
		msg = dmz_takeAttach( player, self.dmzAttachIdx );
	else
	{
		dmz_giveLootWeapon( player, self.dmzCat, self.dmzWeapon );
		msg = "Picked up " + self.dmzWeapon;
	}
	dmz_recordLootPickup();
	if ( !player isBot() )
	{
		player playLocalSound( "scavenger_pack_pickup" );
		if ( msg != "" )
			player iPrintLn( msg );
	}
	self delete();
}

dmz_takeAirdrop( player )
{
	if ( !isDefined( player ) || !isAlive( player ) )
		return;
	player.health = player.maxhealth;
	player.dmzArmor = 200;
	player codol_setarmor( 200 );
	player dmz_updateGearScore();
	hiCats = strTok( "rifle lmg sniper", " " );
	cat = hiCats[ randomInt( hiCats.size ) ];
	got = "Airdrop Crate";
	if ( isDefined( level.dmzLoot[ cat ] ) && level.dmzLoot[ cat ].size )
	{
		w = level.dmzLoot[ cat ][ randomInt( level.dmzLoot[ cat ].size ) ];
		dmz_giveLootWeapon( player, cat, w );
		got = "Airdrop: " + w + " + Full Armor (200/200) & Health";
	}
	dmz_recordLootPickup();
	if ( !player isBot() )
	{
		player playLocalSound( "scavenger_pack_pickup" );
		player iPrintLn( got );
	}
	self delete();
}

dmz_circleChooseNext( centre, radius )
{
	nextRadius = radius * 0.62;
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
		{
			if ( !player isBot() )
				player codol_dmzsetgastint( 1, 3000 );
			player thread [[ level.callbackPlayerDamage ]]( player, player, int( dmg + 0.5 ), 0, "MOD_TRIGGER_HURT", "none", player.origin, ( 0, 0, 0 ), "none", 0 );
		}
		else if ( level.teamBased && isDefined( player.pers["team"] ) && ( player.pers["team"] == "allies" || player.pers["team"] == "axis" ) )
			maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( player.pers["team"], 1 );
	}
}

dmz_circleInit()
{
	centre = level.mapCenter;
	radius = dmzw_circleDefaultRadius();
	foreach ( p in dmz_collectSpawnOrigins() )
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

dmz_circleHold( stage, dmg, centre, radius, holdSec )
{
	warned = false;
	nextDamage = getTime();
	end = getTime() + holdSec * 1000;
	codol_dmzsetmatchstat( 7, stage + 1 );
	while ( getTime() < end )
	{
		now = getTime();
		if ( !warned && ( end - now ) <= 30000 )
		{
			warned = true;
			dmzw_circleWarn( stage );
		}
		if ( now >= nextDamage )
		{
			remain = int( ( end - now ) / 1000 );
			if ( remain < 0 )
				remain = 0;
			codol_dmzsetmatchstat( 6, remain );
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
		sIdx = stage;
		if ( sIdx >= stages )
			sIdx = stages - 1;
		dmg = level.dmzStageDamage[ sIdx ];
		holdSec = level.dmzCircleTime;
		if ( stage == 0 )
			holdSec = level.dmzFirstHoldTime;
		centre = level.dmzCentre;
		radius = level.dmzRadius;
		nextCentre = level.dmzNextCentre;
		nextRadius = level.dmzNextRadius;
		dmz_circleSetAnchors( centre, radius, nextCentre );
		dmz_circleHold( stage, dmg, centre, radius, holdSec );
		dmzw_circleShrinkStartSound( stage );
		if ( level.dmzCircleShrinkTime > 0 )
			dmz_circleShrink( dmg, centre, radius, nextCentre, nextRadius );
		dmz_circleSetState( nextCentre, nextRadius );
		dmzw_circleShrinkEndSound( stage );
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
