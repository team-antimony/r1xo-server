// Zarena's scavenger actor drops reuse the retained scavenger item and touch
// handler. Ammo remains owned by the recipient's normal weapon state.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	precacheItem( "scavenger_bag_mp" );
	mode = getDvarInt( "perk_scavengerMode" );
	level.zarena_scavenger_altmode = mode != 1 && mode != 3;
	level.zarena_scavenger_secondary = mode != 2 && mode != 3;
}

drop_for_actor( player, actor )
{
	if ( !isDefined( player ) || !isPlayer( player ) || !isAlive( player ) ||
	     ( isDefined( player.laststand ) && player.laststand ) ||
	     !player hasAbilityModifier( "modScavenger" ) || !isDefined( actor ) ||
	     !isDefined( actor.origin ) ||
	     ( isDefined( actor.nuked ) && actor.nuked ) ||
	     ( isDefined( actor.no_powerup_drop ) && actor.no_powerup_drop ) ||
	     ( isDefined( actor.zarena_crab_cleanup ) && actor.zarena_crab_cleanup ) )
		return;
	bag = player dropScavengerBag( "scavenger_bag_mp" );
	if ( !isDefined( bag ) )
		return;
	bag.targetname = "zarena_scavenger_bag";
	bag.origin = actor.origin + ( 0, 0, 8 );
	bag thread handle_pickup();
	bag thread expire();
}

handle_pickup()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	self waittill( "scavenger", player );
	if ( !isDefined( player ) || !isPlayer( player ) || !isAlive( player ) )
		return;
	player notify( "scavenger_pickup" );
	player playLocalSound( "scavenger_pack_pickup" );
	if ( player hasPerk( "specialty_tacticalinsertion" ) && player getAmmoCount( "flare_mp" ) < 1 )
		player setPerk( "specialty_tacticalinsertion" );
	foreach ( offhand in player getWeaponsListOffhands() )
	{
		base = codol_getWeaponBaseName( offhand );
		if ( base == "frag_grenade_mp" || base == "frag_grenade_short_mp" || base == "semtex_mp" )
			continue;
		player setWeaponAmmoClip( offhand, player getWeaponAmmoClip( offhand ) + 1 );
	}
	foreach ( weapon in player getWeaponsListPrimaries() )
	{
		if ( !is_primary( weapon ) && !level.zarena_scavenger_secondary )
			continue;
		player setWeaponAmmoStock( weapon, player getWeaponAmmoStock( weapon ) + weaponClipSize( weapon ) );
		alt = weaponAltWeaponName( weapon );
		if ( !isDefined( alt ) || alt == "none" || !level.zarena_scavenger_altmode )
			continue;
		player setWeaponAmmoStock( alt, player getWeaponAmmoStock( alt ) + weaponClipSize( alt ) );
	}
	player maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "scavenger" );
}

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
	level endon( "zarena_end_game" );
	wait 30;
	if ( isDefined( self ) )
		self delete();
}
