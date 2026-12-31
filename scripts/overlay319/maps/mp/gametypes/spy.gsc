#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	Werewolf / Spy (engine gametype name "spy", 3.19 row 40 MPUI_SPY)

	Objective:  OBJECTIVES_SPY: hidden traitors. Roles (mp/spy_role.csv): investigator (detective, public),
	            spy (werewolf, hidden), civilian (hidden). Everyone can shoot everyone (free-for-all).
	            Spies win when every investigator and civilian is dead; investigators and civilians win when every spy
	            is dead or the time runs out. One life; a match is one round (scr_spy_timelimit 5).
	Role counts: mp/spyRolesTable.csv (common_gametype_spy): players -> investigators, civilians, spies
	            (1:0/1/0 ... 3:1/1/1, 5:1/2/2, 7:1/4/2, 9-12: 3 spies, 13-15: 4, 16-18: 2 investigators). Unresolved cells:
	            the civilian column above 7 players (civilians = the rest) and the spy count for 16-18 (4 used).
	Weapons:    One primary from 3.19's spy weapon list (mp/spyWeaponGametypeTable.csv column 1, the plain guns;
	            the spy_<x>_mp variants are in common_gametype_spy) plus a pistol.
	Items:      the four 3.19 spy rewards, when the server has their weapons (common_gametype_spy):
	              truth_tester  spy_truthtester_mp  aim and fire: tells you the target's role (investigators)
	              justice_sword spy_justice_mp      hit a spy: the spy dies; hit an innocent: you die (investigators)
	              pace_maker    spy_pacemaker_mp    hold fire on a fallen spy's spot: revives them (spies)
	              temp_friendship spy_soap_mp       thrown; 3.19 says only "pure friendship", no effect is scripted
	            Which role gets which item is not in a readable 3.19 table; the split above is a choice.
	            Credits (spyCreditEventTable), karma, buffs, skills and the casual rounds are not ported.
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	// 3.19 default_xboxlive.cfg scr_spy_* (the PC file has no spy block): 4.5 min rounds, 7 rounds, win limit 7, 1 life
	registerTimeLimitDvar( level.gameType, 4.5, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 0, 0, 5000 );
	registerRoundLimitDvar( level.gameType, 7, 0, 10 );
	registerWinLimitDvar( level.gameType, 7, 0, 10 );
	registerNumLivesDvar( level.gameType, 1, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = false;
	level.killstreakRewards = false;
	level.blockWeaponDrops = true;

	guns = strTok( "ak47toy_mp an94green_mp tommygunfood_mp miniuzicoral_mp m1014animal_mp ranger_mp augoctopus_mp rpdrr_mp m21ebrred_mp msrlantern_mp spbcevent_mp fn2000xmas_mp tar21se_mp mp5sdevent_mp type95event_mp m4cny_mp wa2000neon_mp m240insect_mp", " " );
	level.spyGuns = r1m_filterWeapons( r1m_shuffle( guns ), 6 );
	pistols = strTok( "g18animal_mp deserteaglejade_mp m9gold_mp", " " );
	level.spyPistols = r1m_filterWeapons( r1m_shuffle( pistols ), 2 );
	if ( !level.spyGuns.size )
	{
		level.spyGuns[0] = "ak47_mp";
		precacheItem( "ak47_mp" );
	}
	level.spyItems = [];
	items = strTok( "spy_truthtester_mp spy_justice_mp spy_pacemaker_mp spy_soap_mp", " " );
	foreach ( w in items )
	{
		if ( codol_isWeaponMounted( w ) )
		{
			precacheItem( w );
			level.spyItems[ w ] = true;
		}
		else
			r1m_debug( "spy item weapon not mounted: " + w );
	}

	precacheString( &"UI_HUD_SPY_INVESTIGATOR" );
	precacheString( &"UI_HUD_SPY_SPY" );
	precacheString( &"UI_HUD_SPY_CIVILIAN" );

	level.onStartGameType = ::onStartGameType;
	level.onSpawnPlayer = ::onSpawnPlayer;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onPlayerKilled = ::onPlayerKilled;
	level.onTimeLimit = ::onTimeLimit;
	level.onDeadEvent = ::onDeadEvent;
	level.onOneLeftEvent = ::onDeadEvent;

	game["dialog"]["gametype"] = "freeforall";
}

onStartGameType()
{
	setClientNameMode( "auto_change" );

	setObjectiveText( "allies", &"OBJECTIVES_SPY" );
	setObjectiveText( "axis", &"OBJECTIVES_SPY" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_SPY" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_SPY" );
	setObjectiveHintText( "allies", &"OBJECTIVES_SPY" );
	setObjectiveHintText( "axis", &"OBJECTIVES_SPY" );

	r1m_setupDMSpawns();
	allowed[0] = "dm";
	maps\mp\gametypes\_gameobjects::main( allowed );

	maps\mp\gametypes\_rank::registerScoreInfo( "kill", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "headshot", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "assist", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "suicide", 0 );
	maps\mp\gametypes\_rank::registerScoreInfo( "spy_good", 1 );

	level.spyRolesAssigned = false;
	level thread spy_assignRoles();
	level thread spy_watchWin();
}

getSpawnPoint()
{
	if ( isDefined( self.spyRevivedAt ) )
	{
		revivePoint = spawnStruct();
		revivePoint.origin = self.spyRevivedAt;
		revivePoint.angles = self.angles;
		self.spyRevivedAt = undefined;
		return revivePoint;
	}
	return r1m_getSpawnPointDM();
}

// mp/spyRolesTable.csv: players -> investigators, spies (civilians are the rest)
spy_counts( n )
{
	c = [];
	c["inv"] = 1;
	c["spy"] = 1;
	if ( n <= 1 ) { c["inv"] = 0; c["spy"] = 0; }
	else if ( n == 2 ) { c["inv"] = 1; c["spy"] = 1; }
	else if ( n <= 4 ) { c["inv"] = 1; c["spy"] = 1; }
	else if ( n <= 8 ) { c["inv"] = 1; c["spy"] = 2; }
	else if ( n <= 12 ) { c["inv"] = 1; c["spy"] = 3; }
	else if ( n <= 15 ) { c["inv"] = 1; c["spy"] = 4; }
	else { c["inv"] = 2; c["spy"] = 5; }	// rows 16-18: 2 investigators, 5 spies
	return c;
}

spy_assignRoles()
{
	level endon( "game_ended" );
	gameFlagWait( "prematch_done" );
	while ( level.inGracePeriod )
		wait 0.5;

	players = [];
	foreach ( player in level.players )
	{
		if ( isAlive( player ) && player.sessionstate == "playing" )
			players[ players.size ] = player;
	}
	// shuffle
	for ( i = players.size - 1; i > 0; i-- )
	{
		j = randomInt( i + 1 );
		tmp = players[i];
		players[i] = players[j];
		players[j] = tmp;
	}
	c = spy_counts( players.size );
	for ( i = 0; i < players.size; i++ )
	{
		role = "civilian";
		if ( i < c["inv"] )
			role = "investigator";
		else if ( i < c["inv"] + c["spy"] )
			role = "spy";
		players[i] spy_setRole( role );
	}
	level.spyRolesAssigned = true;
}

spy_setRole( role )
{
	self.spyRole = role;
	if ( role == "investigator" )
	{
		self iPrintLnBold( &"UI_HUD_SPY_INVESTIGATOR" );
		iPrintLn( self.name );
		self spy_giveItem( "spy_truthtester_mp" );
		self spy_giveItem( "spy_justice_mp" );
	}
	else if ( role == "spy" )
	{
		self iPrintLnBold( &"UI_HUD_SPY_SPY" );
		self spy_giveItem( "spy_pacemaker_mp" );
	}
	else
	{
		self iPrintLnBold( &"UI_HUD_SPY_CIVILIAN" );
		self spy_giveItem( "spy_soap_mp" );
	}
}

spy_giveItem( weapon )
{
	if ( !isDefined( level.spyItems[ weapon ] ) )
		return;
	self giveWeapon( weapon );
	self giveMaxAmmo( weapon );
	// the role items are catalogue rows too; keep them out of the reward-weapon cleanup (_killstreaks)
	if ( !isDefined( self.codolItemWeapons ) )
		self.codolItemWeapons = [];
	self.codolItemWeapons[ weapon ] = true;
	self thread spy_itemWatch( weapon );
}

onSpawnPlayer()
{
	self r1m_afterLoadout( ::spy_give );
}

spy_give()
{
	gun = level.spyGuns[ randomInt( level.spyGuns.size ) ];
	pistol = undefined;
	if ( level.spyPistols.size )
		pistol = level.spyPistols[ randomInt( level.spyPistols.size ) ];
	self r1m_giveOnly( gun, pistol );
}

spy_isInnocent( player )
{
	return isDefined( player.spyRole ) && player.spyRole != "spy";
}

spy_aimTarget()
{
	start = self getEye();
	end = start + anglesToForward( self getPlayerAngles() ) * 4096;
	trace = bulletTrace( start, end, true, self );
	if ( isDefined( trace["entity"] ) && isPlayer( trace["entity"] ) )
		return trace["entity"];
	return undefined;
}

spy_itemWatch( weapon )
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "weapon_fired" );
		if ( self getCurrentWeapon() != weapon )
			continue;
		if ( weapon == "spy_truthtester_mp" )
		{
			target = self spy_aimTarget();
			if ( isDefined( target ) && isDefined( target.spyRole ) )
			{
				if ( target.spyRole == "spy" )
					self iPrintLnBold( &"UI_HUD_SPY_SPY" );
				else if ( target.spyRole == "investigator" )
					self iPrintLnBold( &"UI_HUD_SPY_INVESTIGATOR" );
				else
					self iPrintLnBold( &"UI_HUD_SPY_CIVILIAN" );
			}
		}
		else if ( weapon == "spy_justice_mp" )
		{
			target = self spy_aimTarget();
			if ( isDefined( target ) && isAlive( target ) && isDefined( target.spyRole ) )
			{
				if ( target.spyRole == "spy" )
					target suicide();
				else
					self suicide();
				self takeWeapon( weapon );
				return;
			}
		}
		else if ( weapon == "spy_pacemaker_mp" )
			self spy_tryRevive();
		else if ( weapon == "spy_soap_mp" )
			self spy_useSoap();
	}
}

spy_useSoap()
{
	target = self spy_aimTarget();
	if ( isDefined( target ) && isAlive( target ) && distanceSquared( self.origin, target.origin ) <= 320 * 320 )
	{
		target shellShock( "concussion_grenade_mp", 2.0 );
		self takeWeapon( "spy_soap_mp" );
	}
}

// revive the fallen spy whose body lay closest to where the pacemaker was used (within 96 units)
spy_tryRevive()
{
	best = undefined;
	bestDist = 96 * 96;
	foreach ( player in level.players )
	{
		if ( isAlive( player ) || !isDefined( player.spyRole ) || player.spyRole != "spy" || !isDefined( player.spyDeathOrigin ) )
			continue;
		d = distanceSquared( player.spyDeathOrigin, self.origin );
		if ( d < bestDist )
		{
			best = player;
			bestDist = d;
		}
	}
	if ( !isDefined( best ) )
		return;
	best.pers["lives"] = 1;
	best.spyRevivedAt = best.spyDeathOrigin;
	best thread maps\mp\gametypes\_playerlogic::spawnPlayer();
	self takeWeapon( "spy_pacemaker_mp" );
}

onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration, lifeId )
{
	self.spyDeathOrigin = self.origin;
	if ( !isDefined( attacker ) || !isPlayer( attacker ) || attacker == self || !isDefined( attacker.spyRole ) || !isDefined( self.spyRole ) )
		return;
	// a point for killing the other side
	if ( spy_isInnocent( attacker ) != spy_isInnocent( self ) )
		maps\mp\gametypes\_gamescore::givePlayerScore( "spy_good", attacker, self );
}

spy_alive( wantSpy )
{
	n = 0;
	foreach ( player in level.players )
	{
		if ( !isAlive( player ) || !isDefined( player.spyRole ) )
			continue;
		if ( ( player.spyRole == "spy" ) == wantSpy )
			n++;
	}
	return n;
}

spy_watchWin()
{
	level endon( "game_ended" );
	while ( !level.spyRolesAssigned )
		wait 0.5;
	for ( ;; )
	{
		wait 0.5;
		spies = spy_alive( true );
		innocents = spy_alive( false );
		if ( spies == 0 && innocents == 0 )
		{
			thread maps\mp\gametypes\_gamelogic::endGame( undefined, game["strings"]["round_draw"] );
			return;
		}
		if ( spies == 0 )
		{
			spy_endFor( false, game["strings"]["axis_eliminated"] );
			return;
		}
		if ( innocents == 0 )
		{
			spy_endFor( true, game["strings"]["allies_eliminated"] );
			return;
		}
	}
}

// free-for-all end: the winner shown is the best player of the winning side
spy_endFor( spiesWin, reason )
{
	best = undefined;
	foreach ( player in level.players )
	{
		if ( !isDefined( player.spyRole ) || ( player.spyRole == "spy" ) != spiesWin )
			continue;
		if ( !isDefined( best ) || player.pers["score"] > best.pers["score"] )
			best = player;
	}
	thread maps\mp\gametypes\_gamelogic::endGame( best, reason );
}

onDeadEvent( team )
{
	// spy_watchWin decides; nothing to do per team in free-for-all
}

onTimeLimit()
{
	if ( !level.spyRolesAssigned )
	{
		thread maps\mp\gametypes\_gamelogic::endGame( undefined, game["strings"]["time_limit_reached"] );
		return;
	}
	spy_endFor( false, game["strings"]["time_limit_reached"] );
}
