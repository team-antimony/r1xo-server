// Clean-room multiplayer combat event medals, bonus XP, and match stats.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	registerKillScoreEvents();
	registerKillAdrenalineEvents();

	precacheShader( "crosshair_red" );

	level._effect[ "money" ] = loadfx( "props/cash_player_drop" );
	level.numKills = 0;

	level thread watchPlayerConnect();
}

registerKillScoreEvents()
{
	maps\mp\gametypes\_rank::registerScoreInfo( "headshot", 50 );
	maps\mp\gametypes\_rank::registerScoreInfo( "execution", 100 );
	maps\mp\gametypes\_rank::registerScoreInfo( "avenger", 50 );
	maps\mp\gametypes\_rank::registerScoreInfo( "defender", 50 );
	maps\mp\gametypes\_rank::registerScoreInfo( "posthumous", 25 );
	maps\mp\gametypes\_rank::registerScoreInfo( "revenge", 50 );
	maps\mp\gametypes\_rank::registerScoreInfo( "double", 50 );
	maps\mp\gametypes\_rank::registerScoreInfo( "triple", 75 );
	maps\mp\gametypes\_rank::registerScoreInfo( "multi", 100 );
	maps\mp\gametypes\_rank::registerScoreInfo( "buzzkill", 100 );
	maps\mp\gametypes\_rank::registerScoreInfo( "firstblood", 100 );
	maps\mp\gametypes\_rank::registerScoreInfo( "comeback", 100 );
	maps\mp\gametypes\_rank::registerScoreInfo( "longshot", 50 );
	maps\mp\gametypes\_rank::registerScoreInfo( "assistedsuicide", 100 );
	maps\mp\gametypes\_rank::registerScoreInfo( "knifethrow", 100 );
}

registerKillAdrenalineEvents()
{
	registerAdrenalineInfo( "damage", 10 );
	registerAdrenalineInfo( "damaged", 20 );
	registerAdrenalineInfo( "kill", 50 );
	registerAdrenalineInfo( "killed", 20 );
	registerAdrenalineInfo( "headshot", 20 );
	registerAdrenalineInfo( "melee", 10 );
	registerAdrenalineInfo( "backstab", 20 );
	registerAdrenalineInfo( "longshot", 10 );
	registerAdrenalineInfo( "assistedsuicide", 10 );
	registerAdrenalineInfo( "defender", 10 );
	registerAdrenalineInfo( "avenger", 10 );
	registerAdrenalineInfo( "execution", 10 );
	registerAdrenalineInfo( "comeback", 50 );
	registerAdrenalineInfo( "revenge", 20 );
	registerAdrenalineInfo( "buzzkill", 20 );
	registerAdrenalineInfo( "double", 10 );
	registerAdrenalineInfo( "triple", 20 );
	registerAdrenalineInfo( "multi", 30 );
	registerAdrenalineInfo( "assist", 20 );
	registerAdrenalineInfo( "3streak", 30 );
	registerAdrenalineInfo( "5streak", 30 );
	registerAdrenalineInfo( "7streak", 30 );
	registerAdrenalineInfo( "10streak", 30 );
	registerAdrenalineInfo( "regen", 30 );
}

watchPlayerConnect()
{
	for ( ;; )
	{
		level waittill( "connected", player );

		player.killedPlayers = [];
		player.killedPlayersCurrent = [];
		player.killedBy = [];
		player.lastKilledBy = undefined;
		player.greatestUniquePlayerKills = 0;

		player.recentKillCount = 0;
		player.lastKillTime = 0;
		player.damagedPlayers = [];

		player.adrenaline = 0;
		player setAdrenaline( 0 );
		player thread watchCrateJacking();
		player thread watchObjectiveHeroic();
	}
}

damagedPlayer( victim, damage, weapon )
{
}

killedPlayer( killId, victim, weapon, meansOfDeath )
{
	if ( !isDefined( self ) || !isPlayer( self ) || !isDefined( victim ) )
		return;

	victimGuid = victim.guid;
	myGuid = self.guid;
	curTime = getTime();

	self thread trackMultiKillWindow( killId );
	self.lastKillTime = curTime;
	self.lastKilledPlayer = victim;
	self.modifiers = [];

	level.numKills++;

	if ( isDefined( self.damagedPlayers ) )
		self.damagedPlayers[ victimGuid ] = undefined;

	self giveAdrenaline( "kill" );
	victim giveAdrenaline( "killed" );

	if ( !isKillstreakWeapon( weapon ) )
	{
		if ( weapon == "none" )
			return;

		self evaluateWeaponKillModifiers( killId, victim, weapon, meansOfDeath, curTime, myGuid );
		self thread recordMatchDataKills( killId, victim, weapon, meansOfDeath );
	}

	self updateKilledPlayerLedger( victim, victimGuid, myGuid );
}

evaluateWeaponKillModifiers( killId, victim, weapon, meansOfDeath, curTime, myGuid )
{
	if ( isDefined( self.pers[ "copyCatLoadout" ] ) && isDefined( self.pers[ "copyCatLoadout" ][ "owner" ] ) )
	{
		if ( victim == self.pers[ "copyCatLoadout" ][ "owner" ] )
			self.modifiers[ "clonekill" ] = true;
	}

	self checkOneShotKill( victim, weapon, meansOfDeath, curTime, myGuid );

	if ( isDefined( victim.throwingGrenade ) && maps\mp\gametypes\_weapons::equipmentFamily( victim.throwingGrenade ) == "frag_grenade_mp" )
		self.modifiers[ "cooking" ] = true;

	if ( isDefined( self.assistedSuicide ) && self.assistedSuicide )
		self awardAssistedSuicide( killId );

	if ( level.numKills == 1 )
		self awardFirstBlood( killId );

	if ( isDefined( self.pers[ "cur_death_streak" ] ) && self.pers[ "cur_death_streak" ] > 3 )
		self awardComeback( killId );

	if ( meansOfDeath == "MOD_HEAD_SHOT" )
	{
		if ( isDefined( victim.lastStand ) && victim.lastStand )
			self awardExecution( killId );
		else
			self awardHeadshot( killId );
	}

	if ( isDefined( self.wasti ) && self.wasti && isDefined( self.spawnTime ) && ( curTime - self.spawnTime ) <= 5000 )
		self.modifiers[ "jackintheboxkill" ] = true;

	if ( !isAlive( self ) && isDefined( self.deathTime ) && ( self.deathTime + 800 ) < curTime )
		self awardPosthumous( killId );

	self evaluateTeamAndDistanceAwards( killId, victim, meansOfDeath, curTime, myGuid );
}

checkOneShotKill( victim, weapon, meansOfDeath, curTime, myGuid )
{
	// One shot, one kill: single attacker, first damage on this frame, non-melee sniper.
	if ( !isDefined( victim.attackers ) || victim.attackers.size != 1 )
		return;
	if ( !isDefined( victim.attackerData ) || !isDefined( victim.attackerData[ myGuid ] ) )
		return;

	weaponClass = getWeaponClass( weapon );
	if ( curTime == victim.attackerData[ myGuid ].firstTimeDamaged && meansOfDeath != "MOD_MELEE" && weaponClass == "weapon_sniper" )
	{
		self.modifiers[ "oneshotkill" ] = true;
		self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "one_shot_kill" );
	}
}

evaluateTeamAndDistanceAwards( killId, victim, meansOfDeath, curTime, myGuid )
{
	if ( level.teamBased && isDefined( victim.lastKillTime ) && ( curTime - victim.lastKillTime ) < 500 )
	{
		if ( isDefined( victim.lastKilledPlayer ) && victim.lastKilledPlayer != self )
			self awardAvenger( killId );
	}

	if ( level.teamBased && isDefined( victim.damagedPlayers ) )
	{
		foreach ( guid, damageTime in victim.damagedPlayers )
		{
			if ( guid != myGuid && ( curTime - damageTime ) < 500 )
				self awardDefender( killId );
		}
	}

	attackerPosition = self.origin;
	if ( isDefined( victim.attackerPosition ) )
		attackerPosition = victim.attackerPosition;

	isBulletKill = ( meansOfDeath == "MOD_RIFLE_BULLET" || meansOfDeath == "MOD_PISTOL_BULLET" || meansOfDeath == "MOD_HEAD_SHOT" );
	if ( isAlive( self ) && !self isUsingRemote() && isBulletKill && distance( attackerPosition, victim.origin ) > 1536 && !isDefined( self.assistedSuicide ) )
		self thread awardLongshot( killId );

	if ( isDefined( victim.killstreaks ) && isDefined( victim.pers[ "cur_kill_streak" ] ) )
	{
		if ( isDefined( victim.killstreaks[ victim.pers[ "cur_kill_streak" ] + 1 ] ) )
			self awardBuzzkill( killId, victim );
	}
}

updateKilledPlayerLedger( victim, victimGuid, myGuid )
{
	if ( !isDefined( self.killedPlayers ) )
		self.killedPlayers = [];
	if ( !isDefined( self.killedPlayersCurrent ) )
		self.killedPlayersCurrent = [];
	if ( !isDefined( victim.killedBy ) )
		victim.killedBy = [];

	if ( !isDefined( self.killedPlayers[ victimGuid ] ) )
		self.killedPlayers[ victimGuid ] = 0;
	if ( !isDefined( self.killedPlayersCurrent[ victimGuid ] ) )
		self.killedPlayersCurrent[ victimGuid ] = 0;
	if ( !isDefined( victim.killedBy[ myGuid ] ) )
		victim.killedBy[ myGuid ] = 0;

	self.killedPlayers[ victimGuid ]++;
	if ( !isDefined( self.greatestUniquePlayerKills ) || self.killedPlayers[ victimGuid ] > self.greatestUniquePlayerKills )
	{
		self.greatestUniquePlayerKills = self.killedPlayers[ victimGuid ];
		self setPlayerStat( "killedsameplayer", self.killedPlayers[ victimGuid ] );
	}

	self.killedPlayersCurrent[ victimGuid ]++;
	victim.killedBy[ myGuid ]++;
	victim.lastKilledBy = self;
}

recordMatchDataKills( killId, victim, weapon, meansOfDeath )
{
	weaponClass = getWeaponClass( weapon );

	self thread updateCampCheck();
	self recordContextKillStats( killId, victim, weapon );

	if ( isDefined( victim.spawnTime ) )
	{
		timeAlive = getTime() - victim.spawnTime;
		if ( !matchMakingGame() )
			victim setPlayerStatIfLower( "shortestlife", timeAlive );
		victim setPlayerStatIfGreater( "longestlife", timeAlive );
	}

	switch ( weaponClass )
	{
		case "weapon_pistol":
		case "weapon_smg":
		case "weapon_assault":
		case "weapon_projectile":
		case "weapon_sniper":
		case "weapon_shotgun":
		case "weapon_lmg":
			self recordWeaponClassKill( victim, weapon, meansOfDeath, weaponClass );
			break;
		case "weapon_grenade":
		case "weapon_explosive":
			self recordEquipmentKill( weapon );
			break;
		default:
			break;
	}
}

recordContextKillStats( killId, victim, weapon )
{
	if ( isDefined( self.lastKilledBy ) && self.lastKilledBy == victim )
	{
		self.lastKilledBy = undefined;
		self awardRevenge( killId );

		if ( isDefined( level._effect[ "money" ] ) )
			playFx( level._effect[ "money" ], victim getTagOrigin( "j_spine4" ) );
	}

	if ( isDefined( victim.iDFlags ) && isDefined( level.iDFLAGS_PENETRATION ) && ( victim.iDFlags & level.iDFLAGS_PENETRATION ) )
		self incPlayerStat( "bulletpenkills", 1 );

	if ( isDefined( self.pers[ "rank" ] ) && isDefined( victim.pers[ "rank" ] ) )
	{
		if ( self.pers[ "rank" ] < victim.pers[ "rank" ] )
			self incPlayerStat( "higherrankkills", 1 );
		if ( self.pers[ "rank" ] > victim.pers[ "rank" ] )
			self incPlayerStat( "lowerrankkills", 1 );
	}

	if ( isDefined( self.lastStand ) && self.lastStand )
		self incPlayerStat( "laststandkills", 1 );

	if ( isDefined( victim.lastStand ) && victim.lastStand )
		self incPlayerStat( "laststanderkills", 1 );

	if ( isDefined( self.loadoutPrimary ) && isDefined( self.loadoutSecondary ) )
	{
		curWeapon = self getCurrentWeapon();
		if ( curWeapon != ( self.loadoutPrimary + "_mp" ) && curWeapon != ( self.loadoutSecondary + "_mp" ) )
			self incPlayerStat( "otherweaponkills", 1 );
	}

	if ( getBaseWeaponName( weapon ) == "m79" )
		self incPlayerStat( "thumperkills", 1 );
}

recordWeaponClassKill( victim, weapon, meansOfDeath, weaponType )
{
	refs = resolveWeaponClassStatRefs( weapon, weaponType );

	if ( isDefined( refs[ "kill" ] ) )
		self incPlayerStat( refs[ "kill" ], 1 );

	if ( isDefined( refs[ "headshot" ] ) && meansOfDeath == "MOD_HEAD_SHOT" )
		self incPlayerStat( refs[ "headshot" ], 1 );

	if ( isDefined( refs[ "death" ] ) && !matchMakingGame() )
		victim incPlayerStat( refs[ "death" ], 1 );

	if ( self PlayerAds() > 0.5 )
	{
		self incPlayerStat( "adskills", 1 );
		if ( weaponType == "weapon_sniper" || isSubStr( weapon, "acog" ) )
			self incPlayerStat( "scopedkills", 1 );
		if ( isSubStr( weapon, "thermal" ) )
			self incPlayerStat( "thermalkills", 1 );
	}
	else
	{
		self incPlayerStat( "hipfirekills", 1 );
	}
}

resolveWeaponClassStatRefs( weapon, weaponType )
{
	refs = [];
	switch ( weaponType )
	{
		case "weapon_pistol":
			refs[ "kill" ] = "pistolkills";
			refs[ "headshot" ] = "pistolheadshots";
			break;
		case "weapon_smg":
			refs[ "kill" ] = "smgkills";
			refs[ "headshot" ] = "smgheadshots";
			break;
		case "weapon_assault":
			refs[ "kill" ] = "arkills";
			refs[ "headshot" ] = "arheadshots";
			break;
		case "weapon_projectile":
			if ( weaponClass( weapon ) == "rocketlauncher" )
				refs[ "kill" ] = "rocketkills";
			break;
		case "weapon_sniper":
			refs[ "kill" ] = "sniperkills";
			refs[ "headshot" ] = "sniperheadshots";
			break;
		case "weapon_shotgun":
			refs[ "kill" ] = "shotgunkills";
			refs[ "headshot" ] = "shotgunheadshots";
			refs[ "death" ] = "shotgundeaths";
			break;
		case "weapon_lmg":
			refs[ "kill" ] = "lmgkills";
			refs[ "headshot" ] = "lmgheadshots";
			break;
		default:
			break;
	}
	return refs;
}

recordEquipmentKill( weapon )
{
	isEquipment = false;
	family = maps\mp\gametypes\_weapons::equipmentFamily( weapon );

	switch ( family )
	{
		case "frag_grenade_mp":
			self incPlayerStat( "fragkills", 1 );
			self incPlayerStat( "grenadekills", 1 );
			isEquipment = true;
			break;
		case "c4_mp":
			self incPlayerStat( "c4kills", 1 );
			isEquipment = true;
			break;
		case "semtex_mp":
			self incPlayerStat( "semtexkills", 1 );
			self incPlayerStat( "grenadekills", 1 );
			isEquipment = true;
			break;
		case "claymore_mp":
			self incPlayerStat( "claymorekills", 1 );
			isEquipment = true;
			break;
		case "throwingknife_mp":
			self incPlayerStat( "throwingknifekills", 1 );
			self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "knifethrow", maps\mp\gametypes\_rank::getScoreInfoValue( "knifethrow" ) );
			isEquipment = true;
			break;
		default:
			break;
	}

	if ( isEquipment )
		self incPlayerStat( "equipmentkills", 1 );
}

updateCampCheck()
{
	if ( !isDefined( self.lastKillLocation ) )
	{
		self.lastKillLocation = self.origin;
		self.lastCampKillTime = getTime();
		return;
	}

	if ( distance( self.lastKillLocation, self.origin ) < 512 && ( getTime() - self.lastCampKillTime ) > 5000 )
		self incPlayerStat( "mostcamperkills", 1 );

	self.lastKillLocation = self.origin;
	self.lastCampKillTime = getTime();
}

awardHeadshot( killId )
{
	self.modifiers[ "headshot" ] = true;
	self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "headshot", maps\mp\gametypes\_rank::getScoreInfoValue( "headshot" ) );
	self thread maps\mp\gametypes\_rank::giveRankXP( "headshot" );
	self thread giveAdrenaline( "headshot" );
	self thread maps\mp\_matchdata::logKillEvent( killId, "headshot" );
}

awardExecution( killId )
{
	self.modifiers[ "execution" ] = true;
	self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "execution", maps\mp\gametypes\_rank::getScoreInfoValue( "execution" ) );
	self thread maps\mp\gametypes\_rank::giveRankXP( "execution" );
	self thread giveAdrenaline( "execution" );
	self thread maps\mp\_matchdata::logKillEvent( killId, "execution" );
}

awardLongshot( killId )
{
	self.modifiers[ "longshot" ] = true;
	self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "longshot", maps\mp\gametypes\_rank::getScoreInfoValue( "longshot" ) );
	self thread maps\mp\gametypes\_rank::giveRankXP( "longshot" );
	self thread giveAdrenaline( "longshot" );
	self incPlayerStat( "longshots", 1 );
	self thread maps\mp\_matchdata::logKillEvent( killId, "longshot" );
}

awardAvenger( killId )
{
	self.modifiers[ "avenger" ] = true;
	self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "avenger", maps\mp\gametypes\_rank::getScoreInfoValue( "avenger" ) );
	self thread maps\mp\gametypes\_rank::giveRankXP( "avenger" );
	self thread giveAdrenaline( "avenger" );
	self thread maps\mp\_matchdata::logKillEvent( killId, "avenger" );
	self incPlayerStat( "avengekills", 1 );
}

awardDefender( killId )
{
	self.modifiers[ "defender" ] = true;
	self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "defender", maps\mp\gametypes\_rank::getScoreInfoValue( "defender" ) );
	self thread maps\mp\gametypes\_rank::giveRankXP( "defender" );
	self thread giveAdrenaline( "defender" );
	self thread maps\mp\_matchdata::logKillEvent( killId, "defender" );
	self incPlayerStat( "rescues", 1 );
}

awardAssistedSuicide( killId )
{
	self.modifiers[ "assistedsuicide" ] = true;
	self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "assistedsuicide", maps\mp\gametypes\_rank::getScoreInfoValue( "assistedsuicide" ) );
	self thread maps\mp\gametypes\_rank::giveRankXP( "assistedsuicide" );
	self thread giveAdrenaline( "assistedsuicide" );
	self thread maps\mp\_matchdata::logKillEvent( killId, "assistedsuicide" );
}

awardPosthumous( killId )
{
	self.modifiers[ "posthumous" ] = true;
	self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "posthumous", maps\mp\gametypes\_rank::getScoreInfoValue( "posthumous" ) );
	self thread maps\mp\gametypes\_rank::giveRankXP( "posthumous" );
	self thread maps\mp\_matchdata::logKillEvent( killId, "posthumous" );
}

awardRevenge( killId )
{
	self.modifiers[ "revenge" ] = true;
	self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "revenge", maps\mp\gametypes\_rank::getScoreInfoValue( "revenge" ) );
	self thread maps\mp\gametypes\_rank::giveRankXP( "revenge" );
	self thread giveAdrenaline( "revenge" );
	self thread maps\mp\_matchdata::logKillEvent( killId, "revenge" );
	self incPlayerStat( "revengekills", 1 );
}

awardFirstBlood( killId )
{
	self.modifiers[ "firstblood" ] = true;
	self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "firstblood", maps\mp\gametypes\_rank::getScoreInfoValue( "firstblood" ) );
	self thread maps\mp\gametypes\_rank::giveRankXP( "firstblood" );
	self thread maps\mp\_matchdata::logKillEvent( killId, "firstblood" );
	thread teamPlayerCardSplash( "callout_firstblood", self );
}

awardBuzzkill( killId, victim )
{
	self.modifiers[ "buzzkill" ] = victim.pers[ "cur_kill_streak" ];
	self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "buzzkill", maps\mp\gametypes\_rank::getScoreInfoValue( "buzzkill" ) );
	self thread maps\mp\gametypes\_rank::giveRankXP( "buzzkill" );
	self thread giveAdrenaline( "buzzkill" );
	self thread maps\mp\_matchdata::logKillEvent( killId, "buzzkill" );
}

awardComeback( killId )
{
	self.modifiers[ "comeback" ] = true;
	self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "comeback", maps\mp\gametypes\_rank::getScoreInfoValue( "comeback" ) );
	self thread maps\mp\gametypes\_rank::giveRankXP( "comeback" );
	self thread giveAdrenaline( "comeback" );
	self thread maps\mp\_matchdata::logKillEvent( killId, "comeback" );
	self incPlayerStat( "comebacks", 1 );
}

awardMultiKill( killId, killCount )
{
	if ( killCount == 2 )
	{
		self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "doublekill", maps\mp\gametypes\_rank::getScoreInfoValue( "double" ) );
		self thread maps\mp\gametypes\_rank::giveRankXP( "double" );
		self thread giveAdrenaline( "double" );
	}
	else if ( killCount == 3 )
	{
		self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "triplekill", maps\mp\gametypes\_rank::getScoreInfoValue( "triple" ) );
		self thread maps\mp\gametypes\_rank::giveRankXP( "triple" );
		self thread giveAdrenaline( "triple" );
		thread teamPlayerCardSplash( "callout_3xkill", self );
	}
	else
	{
		self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "multikill", maps\mp\gametypes\_rank::getScoreInfoValue( "multi" ) );
		self thread maps\mp\gametypes\_rank::giveRankXP( "multi" );
		self thread giveAdrenaline( "multi" );
		thread teamPlayerCardSplash( "callout_3xpluskill", self );
	}

	self thread maps\mp\_matchdata::logMultiKill( killId, killCount );
	self setPlayerStatIfGreater( "multikill", killCount );
	self incPlayerStat( "mostmultikills", 1 );
}

trackMultiKillWindow( killId )
{
	self endon( "disconnect" );
	level endon( "game_ended" );

	self notify( "updateRecentKills" );
	self endon( "updateRecentKills" );

	if ( !isDefined( self.recentKillCount ) )
		self.recentKillCount = 0;

	self.recentKillCount++;

	wait( 1.0 );

	if ( self.recentKillCount > 1 )
		self awardMultiKill( killId, self.recentKillCount );

	self.recentKillCount = 0;
}

watchCrateJacking()
{
	level endon( "end_game" );
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "hijacker", crateType, owner );

		if ( crateType == "sentry" )
		{
			self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "hijacker", 100 );
			self thread maps\mp\gametypes\_rank::giveRankXP( "hijacker", 100 );
			if ( isDefined( owner ) )
				owner maps\mp\gametypes\_hud_message::playerCardSplashNotify( "hijacked_sentry", self );
			self notify( "process", "ch_hijacker" );
		}
		else if ( crateType == "mega" || crateType == "emergency_airdrop" )
		{
			if ( isDefined( owner ) && self.team == owner.team )
				continue;

			self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "hijacker", 100 );
			self thread maps\mp\gametypes\_rank::giveRankXP( "hijacker", 100 );
			if ( isDefined( owner ) )
				owner maps\mp\gametypes\_hud_message::playerCardSplashNotify( "hijacked_emergency_airdrop", self );
			self notify( "process", "ch_newjack" );
		}
		else
		{
			self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "hijacker", 100 );
			self thread maps\mp\gametypes\_rank::giveRankXP( "hijacker", 100 );
			if ( isDefined( owner ) )
				owner maps\mp\gametypes\_hud_message::playerCardSplashNotify( "hijacked_airdrop", self );
			self notify( "process", "ch_hijacker" );
		}
	}
}

watchObjectiveHeroic()
{
	level endon( "end_game" );
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "objective", objType );

		if ( objType == "captured" && isDefined( self.lastStand ) && self.lastStand )
		{
			self thread maps\mp\gametypes\_hud_message::SplashNotifyDelayed( "heroic", 100 );
			self thread maps\mp\gametypes\_rank::giveRankXP( "reviver", 100 );
		}
	}
}

disconnected()
{
	myGuid = self.guid;
	if ( !isDefined( myGuid ) )
		return;

	for ( i = 0; i < level.players.size; i++ )
	{
		other = level.players[ i ];
		if ( !isDefined( other ) )
			continue;

		if ( isDefined( other.killedPlayers ) && isDefined( other.killedPlayers[ myGuid ] ) )
			other.killedPlayers[ myGuid ] = undefined;
		if ( isDefined( other.killedPlayersCurrent ) && isDefined( other.killedPlayersCurrent[ myGuid ] ) )
			other.killedPlayersCurrent[ myGuid ] = undefined;
		if ( isDefined( other.killedBy ) && isDefined( other.killedBy[ myGuid ] ) )
			other.killedBy[ myGuid ] = undefined;
	}
}
