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

return_record( weapon )
{
	if ( isDefined( weapon ) && isDefined( self.zm_box_returns ) )
		return self.zm_box_returns[ weapon ];
	return undefined;
}

show_equipment( weapon, kind )
{
	if ( !isDefined( weapon ) )
		return false;
	record = self return_record( weapon );
	return !isDefined( record ) || record.kind == kind;
}

replace_equipment( weapon, original, kind )
{
	existing = self return_record( weapon );
	replaced = self return_record( original );
	other_slot_ammo = undefined;
	if ( isDefined( replaced ) )
		other_slot_ammo = replaced.other_slot_ammo;
	self remember( weapon, original, kind );
	if ( isDefined( original ) && original == weapon )
		return;

	// A legacy kit can already select the reward in a different slot. Keep
	// that slot's ammo separate while the only native copy serves the box slot.
	if ( !isDefined( existing ) && self hasWeapon( weapon ) &&
	     ( self getOffhandEquipment( 0 ) == weapon || self getOffhandEquipment( 1 ) == weapon ||
	       self getOffhandEquipment( 2 ) == weapon ) )
		self.zm_box_returns[ weapon ].other_slot_ammo =
			self maps\mp\gametypes\_zombiemode_upgrade::capture_ammo( weapon );

	if ( isDefined( replaced ) && replaced.kind != kind )
		return; // The displaced recipe still serves a different box slot.
	self maps\mp\gametypes\_zombiemode_equipment::remove_equipment( original );
	if ( isDefined( replaced ) )
	{
		self maps\mp\gametypes\_zombiemode_weapons::set_box_ammo_source( original, false );
		if ( isDefined( other_slot_ammo ) )
			self give_saved_item( original, other_slot_ammo, undefined );
	}
}

remember( weapon, original, kind )
{
	if ( !isDefined( self.zm_box_returns ) )
		self.zm_box_returns = [];
	// Reacquiring the same depleted item keeps its original backpack slot.
	if ( isDefined( self.zm_box_returns[ weapon ] ) )
		return;
	previous = self return_record( original );
	if ( isDefined( previous ) && previous.kind == kind )
	{
		// Replacing one box item with another keeps the underlying loadout.
		record = previous;
		record.other_slot_ammo = undefined;
		self.zm_box_returns[ original ] = undefined;
	}
	else
	{
		record = spawnStruct();
		record.kind = kind;
		record.original = original;
		record.ammo = undefined;
		record.alt_ammo = undefined;
		if ( isDefined( previous ) )
		{
			record.ammo = previous.other_slot_ammo;
			previous.other_slot_ammo = undefined;
		}
		else if ( isDefined( original ) && self hasWeapon( original ) )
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

give_saved_item( weapon, ammo, alt_ammo )
{
	self giveWeapon( weapon );
	self maps\mp\gametypes\_zombiemode_weapons::set_box_ammo_source( weapon, false );
	if ( isDefined( ammo ) )
	{
		self maps\mp\gametypes\_zombiemode_upgrade::restore_ammo( weapon, ammo );
		alternate = weaponAltWeaponName( weapon );
		if ( alternate != "none" && isDefined( alt_ammo ) )
			self maps\mp\gametypes\_zombiemode_upgrade::restore_ammo( alternate, alt_ammo );
	}
	else
	{
		self setWeaponAmmoStock( weapon, 0 );
		self setWeaponAmmoClip( weapon, 0 );
	}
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
	if ( isDefined( record.other_slot_ammo ) )
		self give_saved_item( weapon, record.other_slot_ammo, undefined );
	original = record.original;
	overlap = self return_record( original );
	if ( isDefined( overlap ) && record.kind != "weapon" && overlap.kind != record.kind )
		overlap.other_slot_ammo = record.ammo;
	else if ( isDefined( original ) && !self hasWeapon( original ) )
		self give_saved_item( original, record.ammo, record.alt_ammo );
	self maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( live_ammo );
	if ( record.kind == "trap" )
		self.zombie_lethal = original;
	if ( record.kind == "special" )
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
