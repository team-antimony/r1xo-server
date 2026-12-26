// Zombies actor deaths do not pass through MP's player-death scavenger hook.
// Use the same native bag/touch handler and MP pickup amounts, not kill ammo.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	precacheItem( "scavenger_bag_mp" );
	mode = getDvarInt( "perk_scavengerMode" );
	level.scavenger_altmode = mode != 1 && mode != 3;
	level.scavenger_secondary = mode != 2 && mode != 3;
}

// self is the credited player. DropScavengerBag requires a player receiver;
// the actor cannot call it. Relocate the physical item to the killed actor.
drop_for_zombie( zombie )
{
	if ( !self hasAbilityModifier( "modScavenger" ) || !isAlive( self ) ||
	     ( isDefined( self.laststand ) && self.laststand ) ||
	     ( isDefined( zombie.nuked ) && zombie.nuked ) ||
	     ( isDefined( zombie.ignoreme ) && zombie.ignoreme ) )
		return;
	bag = self dropScavengerBag( "scavenger_bag_mp" );
	if ( !isDefined( bag ) )
		return;
	bag.targetname = "zm_scavenger_bag";
	bag.origin = zombie.origin + ( 0, 0, 8 );
	bag thread handle_pickup();
	bag thread expire();
}

// Same stock increment and offhand exclusions as MP's
// _weapons::handleScavengerBagPickup. Importing the whole MP weapons module
// also imports dog animations absent from the Zombies mounted asset set.
handle_pickup()
{
	self endon( "death" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "scavenger", player );
		if ( isDefined( player ) && player needs_reserve_ammo() )
			break;
	}
	protected_ammo = player maps\mp\gametypes\_zombiemode_weapons::capture_box_ammo();
	player notify( "scavenger_pickup" );
	player playLocalSound( "scavenger_pack_pickup" );
	if ( player hasPerk( "specialty_tacticalinsertion" ) && player getAmmoCount( "flare_mp" ) < 1 )
		player setPerk( "specialty_tacticalinsertion" );
	foreach ( offhand in player getWeaponsListOffhands() )
	{
		if ( player maps\mp\gametypes\_zombiemode_weapons::is_box_ammo_restricted( offhand ) )
			continue;
		base = codol_getWeaponBaseName( offhand );
		if ( base == "frag_grenade_mp" || base == "frag_grenade_short_mp" || base == "semtex_mp" )
			continue;
		player setWeaponAmmoClip( offhand, player getWeaponAmmoClip( offhand ) + 1 );
	}
	foreach ( weapon in player getWeaponsListPrimaries() )
	{
		if ( !player can_refill_weapon( weapon ) )
			continue;
		player setWeaponAmmoStock( weapon, player getWeaponAmmoStock( weapon ) + weaponClipSize( weapon ) );
		alt = weaponAltWeaponName( weapon );
		if ( !isDefined( alt ) || alt == "none" || !level.scavenger_altmode )
			continue;
		if ( player maps\mp\gametypes\_zombiemode_weapons::is_box_ammo_restricted( alt ) )
			continue;
		player setWeaponAmmoStock( alt, player getWeaponAmmoStock( alt ) + weaponClipSize( alt ) );
	}
	player maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( protected_ammo );
	player maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "scavenger" );
	self delete();
}

needs_reserve_ammo()
{
	foreach ( weapon in self getWeaponsListPrimaries() )
	{
		if ( self can_refill_weapon( weapon ) && self codol_hasWeaponReserveSpace( weapon ) )
			return true;
	}
	return false;
}

can_refill_weapon( weapon )
{
	return ( level.scavenger_secondary || is_primary( weapon ) ) &&
		!self maps\mp\gametypes\_zombiemode_weapons::is_box_ammo_restricted( weapon );
}

// MP isCACPrimaryWeapon's allowed classes, resolved through the native recipe
// metadata so transformed Zombies recipes retain their actual weapon class.
is_primary( weapon )
{
	switch ( codol_getWeaponClass( weapon ) )
	{
	case "weapon_smg":
	case "weapon_assault":
	case "weapon_riot":
	case "weapon_sniper":
	case "weapon_lmg":
		return true;
	}
	return false;
}

expire()
{
	self endon( "death" );
	wait 30;
	if ( isDefined( self ) )
		self delete();
}
