// Build164 profile backpacks, without importing the multiplayer script tree.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\mp\gametypes\_zombiemode_utility;

class_index( character, bag )
{
	if ( character < 0 || character >= 12 || bag < 0 || bag >= 5 )
		return -1;
	return character * 5 + bag;
}

init_player()
{
	self.zm_backpack_bag = 0;
	self.zm_backpack_selected = false;
	if ( isDefined( self.pers[ "class" ] ) )
	{
		bag = getClassIndex( self.pers[ "class" ] );
		if ( bag >= 0 && bag < 5 )
			self.zm_backpack_bag = bag;
	}
	self thread menu_responses();
}

choose_before_spawn( spawnpoint )
{
	self endon( "disconnect" );
	level endon( "end_game" );
	self.zm_backpack_selecting = true;
	self.sessionteam = "allies";
	self.pers[ "team" ] = "allies";
	self.ignoreme = true;
	// Publish a spectator snapshot before the native menu request. A player
	// choosing a bag is neither a zombie target nor ready for the first wave.
	self maps\mp\gametypes\_zombiemode::spawnDeadSpectator( spawnpoint.origin + ( 0, 0, 60 ), spawnpoint.angles );
	self thread open_menu();
	while ( !self.zm_backpack_selected )
		self waittill( "zm_backpack_selected" );
	self.zm_backpack_selecting = false;
}

open_menu()
{
	self notify( "zm_backpack_menu" );
	self endon( "zm_backpack_menu" );
	self endon( "disconnect" );
	self endon( "zm_backpack_selected" );
	level endon( "end_game" );
	waittillframeend;
	for ( ;; )
	{
		if ( !self codol_zmBackpackMenuReady() )
		{
			wait 0.05;
			continue;
		}
		// The faction opener selects the installed Scaleform backpack page.
		// Its selection still returns through the generic changeclass namespace.
		result = self openpopupMenu( "changeclass_marines" );
		if ( result == 1 )
			return;
		if ( result < 0 )
		{
			codolPrintLn( "CoDOL zm backpack: native menu publication failed" );
			return;
		}
		// The first snapshot acknowledgement and reliable publication may
		// still be pending. Retain this open request until native accepts it.
		wait 0.05;
	}
}

can_select( bag )
{
	character = self getPlayerData( "currentCharacterIndex" );
	if ( !isDefined( character ) )
		return false;
	index = class_index( character, bag );
	if ( index < 0 )
		return false;
	primary = self codol_getLoadoutWeapon( index, 0 );
	secondary = self codol_getLoadoutWeapon( index, 1 );
	if ( !isDefined( primary ) || !isDefined( secondary ) )
		return false;
	return primary != "none" || secondary != "none";
}

give()
{
	bag = 0;
	if ( isDefined( self.zm_backpack_bag ) )
		bag = self.zm_backpack_bag;
	character = self getPlayerData( "currentCharacterIndex" );
	if ( !isDefined( character ) )
		return undefined;
	index = class_index( character, bag );
	if ( index < 0 )
		return undefined;

	// This getter preserves the profile's attachment/camo recipe and publishes
	// its actual native definition. Never replace an empty bag with a fixed gun.
	primary = self codol_getLoadoutWeapon( index, 0 );
	secondary = self codol_getLoadoutWeapon( index, 1 );
	if ( !isDefined( primary ) || !isDefined( secondary ) )
		return undefined;
	if ( primary == "none" && secondary == "none" )
	{
		codolPrintLn( "CoDOL zm backpack: empty class " + index );
		return undefined;
	}

	// Guns and equipment both follow the selected character/backpack.
	self maps\mp\gametypes\_zombiemode_box_return::reset();
	previous = self getWeaponsListPrimaries();
	for ( i = 0; i < previous.size; i++ )
		self takeWeapon( previous[ i ] );
	weapons = [];
	weapons[ 0 ] = secondary;
	weapons[ 1 ] = primary;
	for ( i = 0; i < weapons.size; i++ )
	{
		weapon = weapons[ i ];
		if ( weapon == "none" )
			continue;
		self giveWeapon( weapon );
		self giveStartAmmo( weapon );
		maps\mp\gametypes\_zombiemode_weapons::register_backpack_weapon( weapon );
	}
	selected = primary;
	if ( selected == "none" )
		selected = secondary;
	self.class_num = index;
	self.primaryWeapon = primary;
	self.secondaryWeapon = secondary;
	melee = self codol_getLoadoutItem( index, "meleeWpn" );
	self maps\mp\gametypes\_zombiemode_melee::give( melee, index );
	self maps\mp\gametypes\_zombiemode_loadoutperks::give( index );
	self maps\mp\gametypes\_zombiemode_equipment::give_character_loadout( index );
	self apply_pve_set( index, character );
	self.zombie_start_weapon = selected;
	self setSpawnWeapon( selected );
	self switchToWeapon( selected );
	codolPrintLn( "CoDOL zm backpack: index " + index + " primary [" + primary + "] secondary [" + secondary + "]" );
	return selected;
}

// mp/pveset.csv pve1 ("诸神") lists five pieces and four unlocks in
// explosive/ammo/headshotbonus/energy order. The fifth effect is for
// Mutation Storm, not this Zombies mode. Inspect equipped items, not ownership.
apply_pve_set( index, character )
{
	self notify( "zm_pve_set_replaced" );
	self pve_set_ammo_arrow_reset();
	self.zm_pve_set_count = 0;
	if ( self.isbot )
		return;
	count = 0;
	primary = self codol_getLoadoutItem( index, "primaryBase" );
	secondary = self codol_getLoadoutItem( index, "secondaryBase" );
	sword = self codol_getLoadoutItem( index, "swordWpn" );
	if ( primary == "mg4ss_mp" || primary == "mg4ssaltfire_mp" ||
	     secondary == "mg4ss_mp" || secondary == "mg4ssaltfire_mp" )
		count++;
	if ( primary == "deserteaglespecial_mp" || secondary == "deserteaglespecial_mp" )
		count++;
	if ( sword == "katanass_mp" )
		count++;
	// Source233 stores equipped character items in a packed nine-entry list,
	// not fixed eyewear/vest slots. Slot zero is the base character.
	if ( self has_pve_character_item( character, 27245 ) )
		count++;
	if ( self has_pve_character_item( character, 26753 ) )
		count++;
	self.zm_pve_set_count = count;
	codolPrintLn( "CoDOL zm pve set: class " + index + " pve1 pieces " + count );
	if ( count >= 3 )
		self thread pve_set_ammo_regen();
}

has_pve_character_item( character, item )
{
	for ( slot = 1; slot < 9; slot++ )
	{
		if ( self getPlayerData( "characterClasses", character, "slots", slot ) == item )
			return true;
	}
	return false;
}

pve_set_ammo_arrow_reset()
{
	self notify( "zm_pve_ammo_pulse" );
	self setClientDvar( "3445", "0" );
}

pve_set_ammo_arrow_pulse()
{
	self notify( "zm_pve_ammo_pulse" );
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "zm_pve_set_replaced" );
	self endon( "zm_pve_ammo_pulse" );
	level endon( "end_game" );
	self setClientDvar( "3445", "1" );
	wait 0.6;
	self setClientDvar( "3445", "0" );
}

pve_set_ammo_arrow_cleanup()
{
	self endon( "disconnect" );
	self endon( "zm_pve_set_replaced" );
	self waittill( "death" );
	self pve_set_ammo_arrow_reset();
}

pve_set_ammo_regen()
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "zm_pve_set_replaced" );
	level endon( "end_game" );
	self pve_set_ammo_arrow_reset();
	self thread pve_set_ammo_arrow_cleanup();
	remainder = [];
	for ( ;; )
	{
		wait 1;
		if ( !isAlive( self ) || self.laststand || self.zm_pve_set_count < 3 )
			continue;
		weapon = self getCurrentWeapon();
		if ( !isDefined( weapon ) || weapon == "none" )
			continue;
		if ( self maps\mp\gametypes\_zombiemode_weapons::is_box_ammo_restricted( weapon ) )
			continue;
		clip = weaponClipSize( weapon );
		capacity = self codol_getWeaponMaxAmmo( weapon );
		if ( clip <= 0 || capacity <= 0 )
			continue;
		stock = self getWeaponAmmoStock( weapon );
		if ( stock >= capacity )
		{
			remainder[ weapon ] = 0;
			continue;
		}
		if ( !isDefined( remainder[ weapon ] ) )
			remainder[ weapon ] = 0;
		// Four percent of the held weapon's magazine each second. Carry the
		// fractional rounds so small magazines still receive their full rate.
		accrued = remainder[ weapon ] + clip * 4;
		amount = int( accrued / 100 );
		remainder[ weapon ] = accrued - amount * 100;
		if ( amount > 0 )
		{
			if ( stock + amount > capacity )
				amount = capacity - stock;
			protected_ammo = self maps\mp\gametypes\_zombiemode_weapons::capture_box_ammo();
			self setWeaponAmmoStock( weapon, stock + amount );
			self maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( protected_ammo );
			self thread pve_set_ammo_arrow_pulse();
		}
	}
}

menu_responses()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	for ( ;; )
	{
		self waittill( "menuresponse", menu, response );
		if ( response == "changeclass" || response == "changeclass_marines" || response == "changeclass_opfor" )
		{
			self thread open_menu();
			continue;
		}
		if ( menu != "changeclass" && menu != "class" && menu != "changeclass_marines" && menu != "changeclass_opfor" )
			continue;
		parts = strTok( response, "," );
		if ( parts.size < 1 )
			continue;
		bag = getClassIndex( parts[ 0 ] );
		if ( bag < 0 || bag >= 5 )
			continue;
		if ( is_true( self.zm_backpack_selecting ) && !self can_select( bag ) )
		{
			codolPrintLn( "CoDOL zm backpack: initial selection has no usable weapon" );
			self thread open_menu();
			continue;
		}
		self.zm_backpack_bag = bag;
		self.zm_backpack_selected = true;
		self.pers[ "class" ] = parts[ 0 ];
		self.class = parts[ 0 ];
		self closepopupMenu();
		self closeInGameMenu();
		self notify( "zm_backpack_selected" );
		// Combat keeps the earned inventory/ammo; the selection applies at the
		// next spawn. Before wave one the menu can equip the chosen bag now.
		if ( level.zm_state == "waiting" && self.zm_spawn_ready && isAlive( self ) && !self.laststand )
		{
			selected = self give();
			if ( isDefined( selected ) && !self.isbot )
				self codol_applyProfileCharacter( "zm", selected );
		}
	}
}
