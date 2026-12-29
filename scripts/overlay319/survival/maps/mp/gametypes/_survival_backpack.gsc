// Modified for r1xo-server (2026-12-28): decouple from MP maps\mp\gametypes\_class so coop_survival stays isolated from MP _gamelogic/_weapons.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	precacheMenu( "changeclass" );
	precacheMenu( "class" );
	precacheMenu( "changeclass_marines" );
	precacheMenu( "changeclass_opfor" );
}

choose_before_spawn( spawnpoint )
{
	self endon( "disconnect" );
	self.pers[ "team" ] = "allies";
	self.forcespectatorclient = -1;
	self.sessionstate = "spectator";
	origin = spawnpoint.origin + ( 0, 0, 60 );
	self SetSpectateDefaults( origin, spawnpoint.angles );
	self spawn( origin, spawnpoint.angles );
	self.health = 0;

	self thread open_menu();
	while ( !isDefined( self.survival_backpack ) )
	{
		self waittill( "menuresponse", menu, response );
		if ( response == "changeclass" || response == "changeclass_marines" || response == "changeclass_opfor" )
		{
			self thread open_menu();
			continue;
		}
		if ( menu == "changeclass" || menu == "class" || menu == "changeclass_marines" || menu == "changeclass_opfor" )
			self select( response );
	}
}

open_menu()
{
	self notify( "survival_backpack_menu" );
	self endon( "survival_backpack_menu" );
	self endon( "disconnect" );
	waittillframeend;
	while ( !isDefined( self.survival_backpack ) )
	{
		// The client opens its native backpack page once a snapshot is acknowledged.
		result = self openpopupMenu( "changeclass_marines" );
		if ( result == 1 )
			return;
		if ( result < 0 )
		{
			codolPrintLn( "CoDOL survival backpack: native menu publication failed" );
			return;
		}
		wait 0.05;
	}
}

select( response, in_shop )
{
	parts = strTok( response, "," );
	if ( parts.size < 1 )
		return false;
	index = self maps\mp\gametypes\_coopmode::profileClassIndex( getClassIndex( parts[0] ) );
	if ( index < 0 )
		return false;

	weapons = [];
	weapons[0] = self codol_getLoadoutWeapon( index, 0 );
	weapons[1] = self codol_getLoadoutWeapon( index, 1 );
	if ( weapons[0] == "none" && weapons[1] == "none" )
	{
		if ( !isDefined( in_shop ) )
			self thread open_menu();
		return false;
	}

	self.survival_backpack = weapons;
	self.class_num = index;
	self.pers[ "class" ] = parts[0];
	self.class = parts[0];
	if ( !isDefined( in_shop ) )
	{
		self closepopupMenu();
		self closeMenu( "changeclass_marines" );
		self closeInGameMenu();
	}
	return true;
}

give()
{
	if ( isDefined( self.survival_kingpin ) )
		self maps\mp\gametypes\_survival_plus_support::removeKingpin( false );
	if ( self.isbot && !isDefined( self.survival_backpack ) )
	{
		self.survival_backpack = [];
		self.survival_backpack[0] = codol_getDefaultWeapon( "ak47_mp" );
		self.survival_backpack[1] = codol_getDefaultWeapon( "usp_mp" );
	}

	self takeAllWeapons();
	selected = "none";
	for ( slot = 1; slot >= 0; slot-- )
	{
		weapon = self.survival_backpack[slot];
		if ( weapon == "none" )
			continue;
		self giveWeapon( weapon );
		self giveMaxAmmo( weapon );
		selected = weapon;
	}
	if ( selected == "none" )
		return;
	if ( !self.isbot )
	{
		knife = self codol_getLoadoutItem( self.class_num, "meleeWpn" );
		blade = self codol_getLoadoutItem( self.class_num, "swordWpn" );
		if ( isDefined( knife ) && knife != "" && knife != "none" && codol_isWeaponMounted( knife ) )
			self codol_setMeleeKnife( knife );
		self applyPveSet( self.class_num, blade );
		equipment = self common_scripts\_codol_equipment::codol_readEquipment( self.class_num );
		self common_scripts\_codol_equipment::codol_giveEquipment( equipment );
	}
	self.currentWeaponAtSpawn = selected;
	self setSpawnWeapon( selected );
	self enableWeapons();
	if ( !self.isbot )
	{
		self giveSurvivalClassPerks();
		self codol_applyProfileCharacter( "tf", selected );
		codolPrintLn( "CoDOL survival backpack: class " + self.class_num + " weapon [" + selected + "]" );
	}
}

applyPveSet( index, blade )
{
	self notify( "survival_pve_set_replaced" );
	self pveSetAmmoArrowReset();
	primary = self codol_getLoadoutItem( index, "primaryBase" );
	secondary = self codol_getLoadoutItem( index, "secondaryBase" );
	count = 0;
	if ( primary == "mg4ss_mp" || primary == "mg4ssaltfire_mp" ||
		secondary == "mg4ss_mp" || secondary == "mg4ssaltfire_mp" )
		count++;
	if ( primary == "deserteaglespecial_mp" || secondary == "deserteaglespecial_mp" )
		count++;
	if ( blade == "katanass_mp" )
		count++;
	character = int( index / 5 );
	eyes = false;
	armor = false;
	for ( slot = 1; slot < 9; slot++ )
	{
		item = self getPlayerData( "characterClasses", character, "slots", slot );
		eyes = eyes || item == 27245;
		armor = armor || item == 26753;
	}
	self.survival_pve_set_count = count + int( eyes ) + int( armor );
	if ( self.survival_pve_set_count >= 3 )
		self thread pveSetAmmoRegen();
}

pveSetAmmoArrowReset()
{
	self notify( "survival_pve_ammo_pulse" );
	self setClientDvar( "3445", "0" );
}

pveSetAmmoArrowPulse()
{
	self notify( "survival_pve_ammo_pulse" );
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "survival_pve_set_replaced" );
	self endon( "survival_pve_ammo_pulse" );
	level endon( "survival_over" );
	self setClientDvar( "3445", "1" );
	wait 0.6;
	self setClientDvar( "3445", "0" );
}

pveSetAmmoArrowCleanup()
{
	self endon( "disconnect" );
	self endon( "survival_pve_set_replaced" );
	self waittill( "death" );
	self pveSetAmmoArrowReset();
}

pveSetAmmoRegen()
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "survival_pve_set_replaced" );
	level endon( "survival_over" );
	self pveSetAmmoArrowReset();
	self thread pveSetAmmoArrowCleanup();
	remainder = [];
	for ( ;; )
	{
		wait 1;
		if ( !self maps\mp\gametypes\_survival_laststand::standing() || self isUsingTurret() )
			continue;
		weapon = self getCurrentWeapon();
		if ( weapon == "none" || !self hasWeapon( weapon ) )
			continue;
		clip = weaponClipSize( weapon );
		capacity = self codol_getWeaponMaxAmmo( weapon );
		if ( clip <= 0 || capacity <= 0 )
			continue;
		stock = self getWeaponAmmoStock( weapon );
		if ( stock >= capacity )
		{
			remainder[weapon] = 0;
			continue;
		}
		if ( !isDefined( remainder[weapon] ) )
			remainder[weapon] = 0;
		accrued = remainder[weapon] + clip * 4;
		amount = int( accrued / 100 );
		remainder[weapon] = accrued - amount * 100;
		if ( amount > 0 )
		{
			self setWeaponAmmoStock( weapon, int( min( capacity, stock + amount ) ) );
			self thread pveSetAmmoArrowPulse();
		}
	}
}

giveSurvivalClassPerks()
{
	if ( self.isbot )
		return;
	selected = [];
	for ( slot = 0; slot < 6; slot++ )
	{
		item = self codol_getLoadoutPerk( self.class_num, slot );
		if ( !isDefined( item ) || item == "none" || item == "specialty_null" )
			continue;
		if ( tableLookupRowNum( "mp/coPerkStatsTable.csv", 1, item ) >= 0 )
			selected[item] = true;
	}
	if ( isDefined( self.survival_class_perks ) )
	{
		foreach ( old, value in self.survival_class_perks )
			if ( !isDefined( selected[old] ) && ( !isDefined( self.survival_purchased_perks ) ||
			     !isDefined( self.survival_purchased_perks[old] ) ) && self hasPerk( old ) )
				self unsetPerk( old );
	}
	self.survival_kiosk_perks_full = undefined;
	foreach ( perk, value in selected )
		if ( !self hasPerk( perk ) )
			self codol_setAdditionalPerk( perk );
	if ( isDefined( self.survival_purchased_perks ) )
		foreach ( perk, value in self.survival_purchased_perks )
			if ( !self hasPerk( perk ) )
				self codol_setAdditionalPerk( perk );
	self.survival_class_perks = selected;
}
