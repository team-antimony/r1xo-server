// SPDX-License-Identifier: AGPL-3.0-or-later
// Values in game survive map(name, true). Never retain level entities here.

init( chapter, maps )
{
	level.zhunt_chapter = chapter;
	level.zhunt_maps = maps;
	level.zhunt_stage = -1;
	for ( i = 0; i < maps.size; i++ )
	{
		if ( maps[i] == getDvar( "mapname" ) )
			level.zhunt_stage = i;
	}
	if ( level.zhunt_stage < 0 )
		return false;
	if ( level.zhunt_stage == 0 || !isDefined( game["zhunt_campaign"] ) )
	{
		state = spawnStruct();
		state.chapter = chapter;
		state.players = [];
		state.completed_stages = [];
		state.stage = level.zhunt_stage;
		game["zhunt_campaign"] = state;
	}
	state = game["zhunt_campaign"];
	if ( state.chapter != chapter || state.stage != level.zhunt_stage )
		return false;
	level.zhunt_travelling = false;
	return true;
}

savePlayer()
{
	if ( !isDefined( self.zhunt ) || !isDefined( self.zhunt.spawned ) || !self.zhunt.spawned )
		return;
	value = spawnStruct();
	value.stage = level.zhunt_stage;
	value.result_stats = self.zhunt.result_stats;
	value.result_snapshot = self.zhunt.result_snapshot;
	value.cash = self.zhunt.cash;
	value.rank = self.zhunt.rank;
	value.bag = self.zhunt.bag;
	value.deaths = self.zhunt.deaths;
	value.score = self.score;
	value.damage = self.zhunt.damage;
	value.tokens_used = self.zhunt.tokens_used;
	value.downs = self.downs;
	value.health_bonus = self.zhunt.health_bonus;
	value.weapon_state = self maps\mp\gametypes\_zhunt_weapons::saveState();
	value.consumables = self.zhunt.consumables;
	value.selected_consumable = self.zhunt.selected_consumable;
	value.equipment = self.zhunt.equipment;
	value.equipment_limits = self.zhunt.equipment_limits;
	value.primary = self.primaryWeapon;
	value.secondary = self.secondaryWeapon;
	value.health = self.health;
	value.maxhealth = self.maxhealth;
	value.active_weapon = self getCurrentWeapon();
	value.weapons = [];
	value.alternate_owners = [];
	weapons = self getWeaponsList();
	foreach ( weapon in weapons )
	{
		// A composed alternate carries the owner's ordinal on this map.
		if ( getSubStr( weapon, 0, 1 ) == "*" )
		{
			alternate = weaponAltWeaponName( weapon );
			if ( alternate != "none" )
				value.alternate_owners[alternate] = weapon;
		}
		entry = spawnStruct();
		entry.name = weapon;
		entry.clip = self getWeaponAmmoClip( weapon );
		if ( codol_getWeaponBaseName( weapon ) == "deserteaglespecial_mp" )
			entry.clip_left = self getWeaponAmmoClip( weapon, "left" );
		entry.stock = self getWeaponAmmoStock( weapon );
		value.weapons[value.weapons.size] = entry;
	}
	game["zhunt_campaign"].players[self playerKey()] = value;
}

playerKey()
{
	// Disconnect clears the native identity/profile before invoking GSC.
	// Retain the authenticated account key acquired while still connected.
	owner = self codol_zhuntRewardOwner();
	if ( owner != "" ) self.zhunt.account_key = owner;
	if ( !isDefined( self.zhunt.account_key ) ) self.zhunt.account_key = self getGuid();
	return self.zhunt.account_key;
}

savedPlayer()
{
	if ( !isDefined( game["zhunt_campaign"] ) )
		return undefined;
	return game["zhunt_campaign"].players[self playerKey()];
}

restoreProgress()
{
	value = self savedPlayer();
	if ( !isDefined( value ) || !isDefined( self.zhunt ) )
		return false;
	self.zhunt.cash = value.cash;
	self.zhunt.rank = value.rank;
	self.zhunt.bag = value.bag;
	self.zhunt.deaths = value.deaths;
	self.score = value.score;
	self.zhunt.damage = value.damage;
	self.zhunt.tokens_used = value.tokens_used;
	self.downs = value.downs;
	self.zhunt.health_bonus = value.health_bonus;
	if ( isDefined( value.weapon_state ) )
		self maps\mp\gametypes\_zhunt_weapons::restoreState( value.weapon_state );
	self.zhunt.consumables = value.consumables;
	self.zhunt.selected_consumable = value.selected_consumable;
	self restoreWeapons( value );
	self.zhunt.equipment = value.equipment;
	self.zhunt.equipment_limits = value.equipment_limits;
	self.primaryWeapon = value.primary;
	self.secondaryWeapon = value.secondary;
	// Preservation is the reconstruction's explicit map-entry policy. The
	// video proves rank/cash continuation but not exact ammunition continuation.
	return true;
}

restoreWeapons( value )
{
	self.zhunt.active_weapon = value.active_weapon;
	self.zhunt.inventory = [];
	foreach ( entry in value.weapons )
	{
		resolved = entry;
		if ( isDefined( value.alternate_owners ) && isDefined( value.alternate_owners[entry.name] ) )
		{
			owner = value.alternate_owners[entry.name];
			alternate = weaponAltWeaponName( owner );
			if ( alternate == "none" )
			{
				if ( value.active_weapon == entry.name )
					self.zhunt.active_weapon = owner;
				continue;
			}
			resolved = spawnStruct();
			resolved.name = alternate;
			resolved.clip = entry.clip;
			resolved.stock = entry.stock;
			if ( value.active_weapon == entry.name )
				self.zhunt.active_weapon = alternate;
		}
		self.zhunt.inventory[self.zhunt.inventory.size] = resolved;
	}
	// A Bastion is deployed at a particular position. Enter the next map with
	// its carried Gaia recipe; both forms already share the saved ammo pool.
	if ( value.stage == level.zhunt_stage || !isDefined( self.zhunt.active_weapon ) ||
	     codol_getWeaponBaseName( self.zhunt.active_weapon ) != "mg4ssaltfire_mp" )
		return;
	foreach ( entry in self.zhunt.inventory )
	{
		if ( codol_getWeaponBaseName( entry.name ) == "mg4ss_mp" &&
		     weaponAltWeaponName( entry.name ) == self.zhunt.active_weapon )
		{
			self.zhunt.active_weapon = entry.name;
			return;
		}
	}
}

hasNextMap()
{
	return level.zhunt_stage >= 0 && level.zhunt_stage + 1 < level.zhunt_maps.size;
}

nextMap()
{
	if ( level.gameEnded || level.zhunt_travelling || !hasNextMap() )
		return false;
	level.zhunt_travelling = true;
	foreach ( player in level.players )
	{
		if ( isDefined( player ) && isDefined( player.zhunt ) )
		{
			player maps\mp\gametypes\_zhunt_weapons::playerStopped( "travel" );
			player savePlayer();
		}
	}
	state = game["zhunt_campaign"];
	state.completed_stages[level.zhunt_stage] = true;
	state.stage = level.zhunt_stage + 1;
	level notify( "zhunt_travel" );
	setDvar( "scr_zhunt_travel", 1 );
	map( level.zhunt_maps[state.stage], true );
	return true;
}
