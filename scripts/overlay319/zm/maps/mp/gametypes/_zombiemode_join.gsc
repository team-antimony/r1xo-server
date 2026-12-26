// Running-match entry and bounded reconnect state. SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	level.zm_join_saved = [];
	level.zm_join_seen = [];
	setDvar( "scr_zm_join_open", 0 );
}

on_connect()
{
	self.zm_pending_join = level.round_start_time > 0;
	if ( !self.zm_pending_join || self.isbot )
		return;
	self restore_saved_state();
}

restore_saved_state()
{
	guid = self getGuid();
	if ( !isDefined( level.zm_join_saved[ guid ] ) )
	{
		self.zm_rejoin_observe_only = isDefined( level.zm_join_seen[ guid ] );
		return;
	}
	saved = level.zm_join_saved[ guid ];
	// Consume once: reconnecting again cannot replay the same purse or ammo.
	level.zm_join_saved[ guid ] = undefined;
	if ( getTime() > saved.until )
	{
		self.zm_rejoin_observe_only = true;
		return;
	}
	self.score = saved.score;
	self.score_total = saved.score_total;
	self.zombieenergy = saved.energy;
	self.kills = saved.kills;
	self.deaths = saved.deaths;
	self.downs = saved.downs;
	self.revives = saved.revives;
	if ( isDefined( saved.tokens_spent ) )
		self.zm_tokens_spent = saved.tokens_spent;
	if ( isDefined( saved.protect_until ) && getTime() < saved.protect_until )
		self.zm_token_protect_until = saved.protect_until;
	self.zm_intro_started = true;
	self.zm_rejoin_observe_only = false;
	self.zm_rejoin_restore = saved;
}

remember()
{
	if ( self.isbot || level.gameEnded || !isDefined( self.zm_pending_join ) || self.zm_pending_join )
		return;
	if ( !isDefined( level.zm_join_seen[ self getGuid() ] ) )
		return;
	level.zm_join_saved[ self getGuid() ] = self capture_state();
}

capture_state()
{
	saved = spawnStruct();
	saved.until = getTime() + 60000;
	saved.score = self.score;
	saved.score_total = self.score_total;
	saved.energy = self.zombieenergy;
	saved.kills = self.kills;
	saved.deaths = self.deaths;
	saved.downs = self.downs;
	saved.revives = self.revives;
	if ( isDefined( self.zm_tokens_spent ) )
		saved.tokens_spent = self.zm_tokens_spent;
	if ( isDefined( self.zm_token_protect_until ) )
		saved.protect_until = self.zm_token_protect_until;
	saved.was_alive = isAlive( self ) && !self.laststand;
	if ( saved.was_alive )
	{
		saved.weapons = self getWeaponsListPrimaries();
		saved.offhands = self getWeaponsListOffhands();
		saved.current = self getCurrentWeapon();
		saved.health = self.health;
		saved.perks = self.zm_perks;
		saved.purchased_perks = self.zm_purchased_perks;
		self.laststand_weapon_ammo = [];
		for ( i = 0; i < saved.weapons.size; i++ )
		{
			weapon = saved.weapons[ i ];
			self maps\mp\gametypes\_zombiemode_laststand::laststand_save_weapon_ammo( weapon );
			alt = weaponAltWeaponName( weapon );
			if ( alt != "none" && alt != weapon )
				self maps\mp\gametypes\_zombiemode_laststand::laststand_save_weapon_ammo( alt );
		}
		for ( i = 0; i < saved.offhands.size; i++ )
			self maps\mp\gametypes\_zombiemode_laststand::laststand_save_weapon_ammo( saved.offhands[ i ] );
		saved.ammo = self.laststand_weapon_ammo;
	}
	return saved;
}

wait_to_spawn()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	self.zm_intro_started = true;
	if ( is_true( self.zm_rejoin_observe_only ) )
	{
		self.sessionteam = "allies";
		self.pers[ "team" ] = "allies";
		self maps\mp\gametypes\_zombiemode::spawnDeadSpectator();
		self iPrintLn( "Reconnect state unavailable. Spectating this match." );
		return;
	}
	// A living reconnect returns with its saved health/ammo, not a free revive.
	if ( !isDefined( self.zm_rejoin_restore ) || !self.zm_rejoin_restore.was_alive )
	{
		self.sessionteam = "allies";
		self.pers[ "team" ] = "allies";
		self maps\mp\gametypes\_zombiemode::spawnDeadSpectator();
		level waittill( "between_round_over" );
	}
	if ( level.gameEnded || getDvarInt( "scr_zm_join_open" ) == 0 )
		return;
	self maps\mp\gametypes\_zombiemode::spawnPlayer();
}

on_spawn()
{
	self.zm_pending_join = false;
	self.ignoreme = false;
	if ( self.isbot )
		return;

	guid = self getGuid();
	// The starting loadout is ready here. Record first entry for this GUID
	// so a respawn or reconnect cannot claim another starting battery.
	if ( !isDefined( level.zm_join_seen[ guid ] ) )
		self maps\mp\gametypes\_zombiemode_loadoutperks::give_hardline_battery();
	level.zm_join_seen[ guid ] = true;
}

restore_inventory()
{
	if ( !isDefined( self.zm_rejoin_restore ) )
		return;
	saved = self.zm_rejoin_restore;
	self.zm_rejoin_restore = undefined;
	if ( !saved.was_alive )
		return;
	weapons = self getWeaponsListPrimaries();
	for ( i = 0; i < weapons.size; i++ )
		self takeWeapon( weapons[ i ] );
	offhands = self getWeaponsListOffhands();
	for ( i = 0; i < offhands.size; i++ )
		self takeWeapon( offhands[ i ] );
	self.laststand_weapon_ammo = saved.ammo;
	for ( i = 0; i < saved.weapons.size; i++ )
	{
		weapon = saved.weapons[ i ];
		self giveWeapon( weapon );
		self maps\mp\gametypes\_zombiemode_laststand::laststand_restore_weapon_ammo( weapon );
		alt = weaponAltWeaponName( weapon );
		if ( alt != "none" && alt != weapon )
			self maps\mp\gametypes\_zombiemode_laststand::laststand_restore_weapon_ammo( alt );
	}
	for ( i = 0; i < saved.offhands.size; i++ )
	{
		self giveWeapon( saved.offhands[ i ] );
		self maps\mp\gametypes\_zombiemode_laststand::laststand_restore_weapon_ammo( saved.offhands[ i ] );
	}
	if ( self hasWeapon( saved.current ) )
		self switchToWeapon( saved.current );
	if ( isDefined( saved.perks ) )
	{
		perks = getArrayKeys( saved.perks );
		for ( i = 0; i < perks.size; i++ )
			if ( is_true( saved.perks[ perks[ i ] ] ) )
				self maps\mp\gametypes\_zombiemode_perks::give_perk( perks[ i ],
					isDefined( saved.purchased_perks ) && is_true( saved.purchased_perks[ perks[ i ] ] ) );
	}
	self.health = saved.health;
	if ( self.health > self.maxhealth )
		self.health = self.maxhealth;
}

participant_count()
{
	count = 0;
	foreach ( player in getPlayers() )
		if ( !is_true( player.zm_pending_join ) && !is_true( player.zm_escaped ) )
			count++;
	return count;
}

empty_grace()
{
	level endon( "end_game" );
	deadline = getTime() + 60000;
	while ( getTime() < deadline )
	{
		if ( participant_count() > 0 )
			return;
		wait( 0.1 );
	}
	maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "empty_roster" );
}
