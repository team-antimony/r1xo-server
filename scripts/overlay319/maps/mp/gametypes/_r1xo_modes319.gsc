#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
/*
	Shared helpers for the 3.19 game modes this server adds (gun, hp, oic, sas, mugger, tag, tjugg, sdp, borg, cha,
	nftbl, clash, ph, td, survival, spy and the rest). Only these modes include it; no stock script does.

	Rules kept here:
	- No ?: (the server's compiler rejects it).
	- Nothing prints per frame or per shot. r1m_debug() prints only with r1m_debug 1 (default 0).
	- Weapons are 3.19 names from mp/weapons (build\atlas319_data\weapons.csv). A name the 3.19 client does not
	  number is dropped through codol_isWeaponMounted, so a list never hands out an invisible gun.
*/

r1m_debug( text )
{
	if ( getDvarInt( "r1m_debug" ) == 1 )
		codolPrintLn( "r1m: " + text );
}

r1m_dvarInt( name, def )
{
	if ( getDvar( name ) == "" )
		setDvar( name, def );
	return getDvarInt( name );
}

r1m_dvarFloat( name, def )
{
	if ( getDvar( name ) == "" )
		setDvar( name, def );
	return getDvarFloat( name );
}

// The weapons of list that this server and the 3.19 client both have, precached; at most max of them (default all).
// Every precacheItem takes one of the server's 128 native ammo entries, shared with the class and killstreak weapons:
// a long list (clash has 42) fills the pool and the killstreak weapons after it fail to precache, which drops the map.
r1m_filterWeapons( list, max )
{
	out = [];
	foreach ( w in list )
	{
		if ( isDefined( max ) && out.size >= max )
			break;
		if ( !codol_isWeaponMounted( w ) )
		{
			r1m_debug( "weapon not mounted, left out: " + w );
			continue;
		}
		precacheItem( w );
		out[ out.size ] = w;
	}
	return out;
}

// list in random order
r1m_shuffle( list )
{
	for ( i = list.size - 1; i > 0; i-- )
	{
		j = randomInt( i + 1 );
		tmp = list[i];
		list[i] = list[j];
		list[j] = tmp;
	}
	return list;
}

// Replace everything the class gave with one weapon (and optionally a second).
r1m_giveOnly( weapon, secondary, ammoClip, ammoStock )
{
	// CoDOL 3.19: the class perks stayed on under the mode's weapons (Scavenger gave oic a full clip); T6 _wager
	// clears them, and _class giveLoadout clears them the same way before a class's own perks
	self _clearPerks();
	self takeAllWeapons();
	self giveWeapon( weapon );
	if ( isDefined( ammoClip ) )
	{
		self setWeaponAmmoClip( weapon, ammoClip );
		if ( isDefined( ammoStock ) )
			self setWeaponAmmoStock( weapon, ammoStock );
	}
	else
		self giveMaxAmmo( weapon );

	if ( isDefined( secondary ) && secondary != "none" )
	{
		self giveWeapon( secondary );
		self giveMaxAmmo( secondary );
	}
	self setSpawnWeapon( weapon );
	self switchToWeapon( weapon );
	self.r1mWeapon = weapon;
}

// _playerlogic gives the class loadout after level.onSpawnPlayer, then notifies "spawned_player".
// A mode that hands out its own weapons calls this from onSpawnPlayer: func runs on the player after the class.
r1m_afterLoadout( func )
{
	// set again after this life's class loadout; _class giveLoadout reads it (a class change does not replace the
	// mode's kit mid-life)
	self.r1mGiven = undefined;
	self thread r1m_afterLoadoutThread( func );
}

r1m_afterLoadoutThread( func )
{
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "game_ended" );
	self waittill( "spawned_player" );
	self [[ func ]]();
	self.r1mGiven = true;
}

// No killstreaks earned in modes that hand out fixed weapons.
r1m_noKillstreaks()
{
	level.killstreakRewards = false;
}

r1m_isBulletKill( sMeansOfDeath )
{
	if ( sMeansOfDeath == "MOD_PISTOL_BULLET" || sMeansOfDeath == "MOD_RIFLE_BULLET" || sMeansOfDeath == "MOD_HEAD_SHOT" )
		return true;
	return false;
}

r1m_isExplosiveKill( sMeansOfDeath )
{
	if ( sMeansOfDeath == "MOD_PROJECTILE" || sMeansOfDeath == "MOD_PROJECTILE_SPLASH" || sMeansOfDeath == "MOD_GRENADE" || sMeansOfDeath == "MOD_GRENADE_SPLASH" || sMeansOfDeath == "MOD_EXPLOSIVE" || sMeansOfDeath == "MOD_IMPACT" )
		return true;
	return false;
}

// Free-for-all spawn setup shared by dm-style modes (dm.gsc's own lines).
r1m_setupDMSpawns()
{
	level thread r1m_endReport();
	level.spawnMins = ( 0, 0, 0 );
	level.spawnMaxs = ( 0, 0, 0 );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "allies", "mp_dm_spawn" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "axis", "mp_dm_spawn" );
	level.mapCenter = maps\mp\gametypes\_spawnlogic::findBoxCenter( level.spawnMins, level.spawnMaxs );
	setMapCenter( level.mapCenter );
}

r1m_getSpawnPointDM()
{
	spawnPoints = maps\mp\gametypes\_spawnlogic::getTeamSpawnPoints( self.pers["team"] );
	return maps\mp\gametypes\_spawnlogic::getSpawnpoint_DM( spawnPoints );
}

// Team spawn setup shared by war-style modes (war.gsc's own lines).
r1m_setupTDMSpawns()
{
	level thread r1m_endReport();
	level.spawnMins = ( 0, 0, 0 );
	level.spawnMaxs = ( 0, 0, 0 );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_allies_start" );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_axis_start" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "allies", "mp_tdm_spawn" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "axis", "mp_tdm_spawn" );
	level.mapCenter = maps\mp\gametypes\_spawnlogic::findBoxCenter( level.spawnMins, level.spawnMaxs );
	setMapCenter( level.mapCenter );
}

r1m_getSpawnPointTDM()
{
	spawnteam = self.pers["team"];
	if ( game["switchedsides"] )
		spawnteam = getOtherTeam( spawnteam );

	if ( level.inGracePeriod )
	{
		spawnPoints = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( "mp_tdm_spawn_" + spawnteam + "_start" );
		if ( spawnPoints.size )
			return maps\mp\gametypes\_spawnlogic::getSpawnpoint_Random( spawnPoints );
	}
	spawnPoints = maps\mp\gametypes\_spawnlogic::getTeamSpawnPoints( spawnteam );
	return maps\mp\gametypes\_spawnlogic::getSpawnpoint_NearTeam( spawnPoints );
}

// Highest-scoring players (pers["score"]); several when tied.
r1m_topPlayers()
{
	best = -1;
	top = [];
	foreach ( player in level.players )
	{
		if ( !isDefined( player.pers["score"] ) )
			continue;
		if ( player.pers["score"] > best )
		{
			best = player.pers["score"];
			top = [];
			top[0] = player;
		}
		else if ( player.pers["score"] == best )
			top[ top.size ] = player;
	}
	return top;
}

// Free-for-all end: the winner is a player, or undefined on a tie (as dm's own time limit does; "tie" is a team
// value and _missions::roundEnd fails on it in free-for-all).
r1m_endFFAByScore( reason )
{
	winner = maps\mp\gametypes\_gamescore::getHighestScoringPlayer();
	thread maps\mp\gametypes\_gamelogic::endGame( winner, reason );
}

// A small text line top left, hidden in killcams and after the game (gun.gsc's HUD, one element).
r1m_hudLine( y )
{
	if ( isDefined( self.isbot ) && self.isbot )
		return undefined;
	el = self createFontString( "small", 1.6 );
	el setPoint( "TOP LEFT", "TOP LEFT", 115, y );
	el.alpha = 1;
	el.archived = false;
	el.hideWhenInMenu = true;
	self thread r1m_hudHideOnEnd( el );
	return el;
}

r1m_hudHideOnEnd( el )
{
	self endon( "disconnect" );
	level waittill( "game_ended" );
	if ( isDefined( el ) )
		el.alpha = 0;
}

// Distance-polled pickup for a dropped item: calls func( player ) on the first player within radius that
// filter( player ) accepts. Same method conf.gsc / sr.gsc use (no script triggers in this library).
r1m_pollPickup( radius, filterFunc, takeFunc, lifetime )
{
	self endon( "death" );
	self endon( "r1m_taken" );
	level endon( "game_ended" );

	start = getTime();
	r2 = radius * radius;
	for ( ;; )
	{
		foreach ( player in level.players )
		{
			if ( !isAlive( player ) || player.sessionstate != "playing" )
				continue;
			if ( distanceSquared( player.origin, self.origin ) > r2 )
				continue;
			if ( isDefined( filterFunc ) && !self [[ filterFunc ]]( player ) )
				continue;
			// takeFunc may delete self, so nothing touches self after it
			self [[ takeFunc ]]( player );
			return;
		}
		if ( isDefined( lifetime ) && lifetime > 0 && getTime() - start > lifetime * 1000 )
		{
			self delete();
			return;
		}
		wait 0.1;
	}
}

// Damage hook for modes: func( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc )
// runs on the victim and returns the damage to apply (0 = none). Call from main() after the SetupCallbacks lines.
r1m_wrapDamage( func )
{
	level.r1mBaseDamage = level.callbackPlayerDamage;
	level.r1mDamageFunc = func;
	level.callbackPlayerDamage = ::r1m_damageCallback;
}

r1m_damageCallback( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	iDamage = self [[ level.r1mDamageFunc ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc );
	if ( !isDefined( iDamage ) || iDamage <= 0 )
		return;
	self [[ level.r1mBaseDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

// Melee kill: MOD_MELEE (3.19 sword / knife weapons are melee too).
r1m_isMelee( sMeansOfDeath )
{
	return ( sMeansOfDeath == "MOD_MELEE" );
}

// One lethal offhand with count throws (3.19's equipment slots: setOffhandEquipment( lethal, special, tactical )).
r1m_giveLethal( weapon, count )
{
	if ( !codol_isWeaponMounted( weapon ) )
		return;
	self giveWeapon( weapon );
	self setWeaponAmmoClip( weapon, count );
	self setWeaponAmmoStock( weapon, 0 );
	self setOffhandEquipment( weapon, "none", "none" );
}

// One line when the game ends (r1m_debug 1 only): team scores and the top player, for the test runs.
r1m_endReport()
{
	if ( getDvarInt( "r1m_debug" ) != 1 )
		return;
	level waittill( "game_ended" );
	line = "end " + level.gameType + " " + getDvar( "mapname" );
	if ( level.teamBased )
		line += " allies " + game["teamScores"]["allies"] + " axis " + game["teamScores"]["axis"];
	best = undefined;
	foreach ( player in level.players )
	{
		if ( !isDefined( best ) || player.pers["score"] > best.pers["score"] )
			best = player;
	}
	if ( isDefined( best ) )
		line += " top " + best.name + " " + best.pers["score"];
	r1m_debug( line );
}

// Use held. Test runs (r1m_debug 1 only) may set self.r1mForceUse on a bot, which cannot press Use; never otherwise.
r1m_usePressed()
{
	if ( self useButtonPressed() )
		return true;
	return ( getDvarInt( "r1m_debug" ) == 1 && isDefined( self.r1mForceUse ) && self.r1mForceUse );
}
