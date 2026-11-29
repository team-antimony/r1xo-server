// Box items temporarily replace one carried slot. Keep the displaced recipe
// and its remaining ammunition until the box item has no usable ammo left.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\mp\gametypes\_zombiemode_utility;

reset()
{
	self notify( "zm_box_return_reset" );
	self.zm_box_returns = [];
	self.zm_box_ammo_weapons = [];
}

remember_weapon( weapon, original )
{
	if ( weaponInventoryType( weapon ) != "primary" || WeaponType( weapon ) == "melee" )
		return;
	self remember( weapon, original, "weapon" );
}

remember_equipment( weapon, kind )
{
	original = self.zombie_trap;
	if ( kind == "special" )
		original = self.zombie_special;
	self remember( weapon, original, kind );
}

remember( weapon, original, kind )
{
	if ( !isDefined( self.zm_box_returns ) )
		self.zm_box_returns = [];
	// Reacquiring the same depleted item keeps its original backpack slot.
	if ( isDefined( self.zm_box_returns[ weapon ] ) )
		return;
	record = undefined;
	if ( isDefined( original ) && isDefined( self.zm_box_returns[ original ] ) )
	{
		// Replacing one box item with another keeps the underlying loadout.
		record = self.zm_box_returns[ original ];
		self.zm_box_returns[ original ] = undefined;
	}
	else
	{
		record = spawnStruct();
		record.kind = kind;
		record.original = original;
		record.ammo = undefined;
		record.alt_ammo = undefined;
		if ( isDefined( original ) && self hasWeapon( original ) )
		{
			record.ammo = self maps\mp\gametypes\_zombiemode_upgrade::capture_ammo( original );
			alternate = weaponAltWeaponName( original );
			if ( alternate != "none" )
				record.alt_ammo = self maps\mp\gametypes\_zombiemode_upgrade::capture_ammo( alternate );
		}
	}
	self.zm_box_returns[ weapon ] = record;
	self notify( "zm_box_return_watch_restart" );
	self thread watch();
}

// Native upgrades and Pandora replace the recipe, not the borrowed slot.
move_weapon( weapon, replacement )
{
	if ( !isDefined( self.zm_box_returns ) || !isDefined( self.zm_box_returns[ weapon ] ) )
		return;
	self.zm_box_returns[ replacement ] = self.zm_box_returns[ weapon ];
	self.zm_box_returns[ weapon ] = undefined;
}

has_ammo( weapon )
{
	if ( self getWeaponAmmoClip( weapon ) > 0 || self getWeaponAmmoClip( weapon, "left" ) > 0 ||
	     self getWeaponAmmoStock( weapon ) > 0 )
		return true;
	alternate = weaponAltWeaponName( weapon );
	return alternate != "none" && ( self getWeaponAmmoClip( alternate ) > 0 ||
		self getWeaponAmmoClip( alternate, "left" ) > 0 || self getWeaponAmmoStock( alternate ) > 0 );
}

capture_inventory_ammo( exhausted_weapon )
{
	snapshot = [];
	exhausted_alt = weaponAltWeaponName( exhausted_weapon );
	foreach ( weapon in self getWeaponsListAll() )
	{
		// The original loadout can use the same recipe as the box item. Its
		// saved count must win over the exhausted instance being removed.
		if ( weapon == exhausted_weapon || weapon == exhausted_alt )
			continue;
		snapshot[ weapon ] = self maps\mp\gametypes\_zombiemode_upgrade::capture_ammo( weapon );
	}
	return snapshot;
}

restore_slot( weapon, record )
{
	// A restored weapon can share native pools with another carried item.
	// Preserve those live pools so returning a slot cannot refill a box item
	// or rewind ammunition consumed by a gun that remained in the inventory.
	live_ammo = self capture_inventory_ammo( weapon );
	selected = self getCurrentWeapon();
	was_selected = selected == weapon || selected == weaponAltWeaponName( weapon );
	self takeWeapon( weapon );
	self maps\mp\gametypes\_zombiemode_weapons::set_box_ammo_source( weapon, false );
	self.zm_box_returns[ weapon ] = undefined;
	original = record.original;
	if ( isDefined( original ) && !self hasWeapon( original ) )
	{
		self giveWeapon( original );
		self maps\mp\gametypes\_zombiemode_weapons::set_box_ammo_source( original, false );
		if ( isDefined( record.ammo ) )
		{
			self maps\mp\gametypes\_zombiemode_upgrade::restore_ammo( original, record.ammo );
			alternate = weaponAltWeaponName( original );
			if ( alternate != "none" && isDefined( record.alt_ammo ) )
				self maps\mp\gametypes\_zombiemode_upgrade::restore_ammo( alternate, record.alt_ammo );
		}
		else
		{
			self setWeaponAmmoStock( original, 0 );
			self setWeaponAmmoClip( original, 0 );
		}
	}
	self maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( live_ammo );
	if ( record.kind == "special" )
		self.zombie_special = original;
	if ( record.kind == "trap" )
		self.zombie_trap = original;
	if ( record.kind != "weapon" )
		self maps\mp\gametypes\_zombiemode_equipment::publish_offhand_slots();
	else if ( was_selected || self getCurrentWeapon() == "none" )
	{
		if ( isDefined( original ) && self hasWeapon( original ) )
			self switchToWeapon( original );
		else
		{
			primaries = self getWeaponsListPrimaries();
			if ( primaries.size > 0 )
				self switchToWeapon( primaries[ 0 ] );
		}
	}
	restored_name = "none";
	if ( isDefined( original ) )
		restored_name = original;
	codolPrintLn( "CoDOL zm box: exhausted " + weapon + "; restored " + restored_name );
}

watch()
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "zm_box_return_reset" );
	self endon( "zm_box_return_watch_restart" );
	level endon( "end_game" );
	for ( ;; )
	{
		wait 0.1;
		// Last stand temporarily takes the saved guns. Keep their return slots
		// until revival restores ownership; an actual spawn resets the records.
		if ( !isAlive( self ) || is_true( self.laststand ) || isDefined( self.laststand_weapons ) ||
		     is_true( self.is_drinking ) )
			continue;
		keys = getArrayKeys( self.zm_box_returns );
		if ( keys.size == 0 )
			return;
		foreach ( weapon in keys )
		{
			if ( !self hasWeapon( weapon ) )
			{
				// A later wall purchase may have deliberately replaced this gun.
				self.zm_box_returns[ weapon ] = undefined;
				continue;
			}
			if ( !self has_ammo( weapon ) )
				self restore_slot( weapon, self.zm_box_returns[ weapon ] );
		}
	}
}
