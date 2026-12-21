// Clean-room ZM weapon table, 3.19 name/upgrade mapping, wall buys, and box rewards.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;

zm319_weapon( name )
{
	if ( !isDefined( name ) )
	{
		return name;
	}
	if ( !isDefined( level.zm319_weapons ) )
	{
		m = [];
		m[ "m1911_zm" ] = "m9_mp";
		m[ "coltanaconda_zm" ] = "magnumncm_mp";
		m[ "glock_zm" ] = "g18_mp";
		m[ "glockdw_zm" ] = "g18_mp";
		m[ "mp5k_zm" ] = "mp5k_mp";
		m[ "uzi_zm" ] = "miniuzi_mp";
		m[ "p90_zm" ] = "p90_mp";
		m[ "tmp_zm" ] = "tmp_mp";
		m[ "pp2000_zm" ] = "pp2000_mp";
		m[ "spas12_zm" ] = "spas12_mp";
		m[ "striker_zm" ] = "striker_mp";
		m[ "model1887_zm" ] = "model1887_mp";
		m[ "ranger_zm" ] = "ranger_mp";
		m[ "m14ebr_zm" ] = "m14ebr_mp";
		m[ "m16_zm" ] = "m16_mp";
		m[ "famas_zm" ] = "famas_mp";
		m[ "fal_zm" ] = "fal_mp";
		m[ "ak104_zm" ] = "ak104_mp";
		m[ "aug_eotech_zm" ] = "aug_mp";
		m[ "tavor_zm" ] = "tar21_mp";
		m[ "m4a1tech_zm" ] = "m4a1tech_mp";
		m[ "scar_h_eotech_zm" ] = "scar_mp";
		m[ "cheytac_zm" ] = "cheytac_mp";
		m[ "as50_zm" ] = "as50_mp";
		m[ "wa2000_zm" ] = "wa2000_mp";
		m[ "sniper_explosive_zm" ] = "sniper_explosive_mp";
		m[ "l86_zm" ] = "l86_mp";
		m[ "m79_zm" ] = "m79_mp";
		m[ "at4_zm" ] = "at4_mp";
		m[ "knife_ballistic_zm" ] = "knifeballistic_mp";
		m[ "knife_ballistic_bowie_zm" ] = "knifeballisticblade_mp";
		m[ "crossbow_explosive_zm" ] = "crossbow_mp";
		m[ "frag_grenade_zm" ] = "frag_grenade_mp";
		m[ "semtex_grenade_zm" ] = "semtex_mp";
		m[ "claymore_zm" ] = "claymore_mp";
		m[ "bouncingbetty_zm" ] = "bouncingbetty_mp";
		m[ "c4_zm" ] = "c4_mp";
		level.zm319_weapons = m;
	}
	if ( isDefined( level.zm319_weapons[ name ] ) )
	{
		return level.zm319_weapons[ name ];
	}
	return name;
}

zm319_upgrade( name )
{
	if ( !isDefined( level.zm319_upgrades ) )
	{
		u = [];
		u[ "m9_mp" ] = "m9gold_mp";
		u[ "magnumncm_mp" ] = "magnumgold_mp";
		u[ "g18_mp" ] = "g18gld_mp";
		u[ "mp5k_mp" ] = "mp5kwgplatinum_mp";
		u[ "miniuzi_mp" ] = "miniuzigold_mp";
		u[ "p90_mp" ] = "p90ornate_mp";
		u[ "tmp_mp" ] = "tmpgold_mp";
		u[ "pp2000_mp" ] = "pp2000bluing_mp";
		u[ "spas12_mp" ] = "spas12platinum_mp";
		u[ "striker_mp" ] = "strikerchrome_mp";
		u[ "model1887_mp" ] = "model1887tungsten_mp";
		u[ "ranger_mp" ] = "rangerrusty_mp";
		u[ "m14ebr_mp" ] = "m14ebrplatinum_mp";
		u[ "m16_mp" ] = "m16se_mp";
		u[ "famas_mp" ] = "famasss_mp";
		u[ "fal_mp" ] = "falupgraded_mp";
		u[ "ak104_mp" ] = "ak104gld_mp";
		u[ "aug_mp" ] = "augprestige_mp";
		u[ "tar21_mp" ] = "tar21tech_mp";
		u[ "m4a1tech_mp" ] = "m4a1techgld_mp";
		u[ "scar_mp" ] = "scarss_mp";
		u[ "cheytac_mp" ] = "cheytacplatinum_mp";
		u[ "as50_mp" ] = "as50gold_mp";
		u[ "wa2000_mp" ] = "wa2000neon_mp";
		u[ "l86_mp" ] = "l86coral_mp";
		u[ "m79_mp" ] = "m79se_mp";
		u[ "at4_mp" ] = "at4ancient_mp";
		u[ "knifeballistic_mp" ] = "knifeballisticgold_mp";
		u[ "knifeballisticblade_mp" ] = "knifeballisticbladegold_mp";
		u[ "crossbow_mp" ] = "crossbowrare_mp";
		level.zm319_upgrades = u;
	}
	if ( isDefined( name ) && isDefined( level.zm319_upgrades[ name ] ) )
	{
		return level.zm319_upgrades[ name ];
	}
	return undefined;
}

precache_weapon_entry( weapon_name, upgrade_name, hint, cost, ammo_cost, in_box )
{
	mapped = zm319_weapon( weapon_name );
	if ( mapped != weapon_name )
	{
		upgrade_name = zm319_upgrade( mapped );
	}
	weapon_name = mapped;

	precacheItem( weapon_name );
	if ( !codol_isWeaponMounted( weapon_name ) )
	{
		return;
	}

	if ( isDefined( upgrade_name ) )
	{
		precacheItem( upgrade_name );
		if ( !codol_isWeaponMounted( upgrade_name ) )
		{
			upgrade_name = undefined;
		}
	}

	rec = spawnStruct();
	rec.weapon_name = weapon_name;
	rec.upgrade_name = upgrade_name;
	rec.hint = hint;
	rec.cost = cost;
	rec.ammo_cost = ammo_cost;
	rec.is_in_box = in_box;
	level.zm_weapons[ weapon_name ] = rec;
	if ( in_box )
	{
		level.zm_box_pool[ level.zm_box_pool.size ] = weapon_name;
	}
}

init_weapons()
{
	if ( isDefined( level.zm_weapons ) )
	{
		return;
	}
	level.zm_weapons = [];
	level.zm_box_pool = [];
	init_weapons_close();
	init_weapons_long();
	init_weapons_specials();
	keys = getArrayKeys( level.zm_weapons );
	printConsole( "CoDOL zm: " + keys.size + " weapons resolved, " + level.zm_box_pool.size + " box rewards\n" );
}

init_weapons_close()
{
	precache_weapon_entry( "m1911_zm", "m1911_upgraded_zm", "M1911", 50, 250, true );
	precache_weapon_entry( "coltanaconda_zm", "coltanaconda_upgraded_zm", "Anaconda", 2200, 1000, true );
	precache_weapon_entry( "glock_zm", "glock_upgraded_zm", "Glock", 50, 250, true );
	precache_weapon_entry( "glockdw_zm", "glockdw_upgraded_zm", "Dual Glock", 50, 250, true );
	precache_weapon_entry( "mp5k_zm", "mp5k_upgraded_zm", "MP5K", 1000, 500, true );
	precache_weapon_entry( "uzi_zm", "uzi_upgraded_zm", "Uzi", 1200, 600, true );
	precache_weapon_entry( "p90_zm", "p90_upgraded_zm", "P90", 1200, 600, true );
	precache_weapon_entry( "tmp_zm", "tmp_upgraded_zm", "TMP", 1000, 500, true );
	precache_weapon_entry( "pp2000_zm", "pp2000_upgraded_zm", "PP2000", 1000, 500, true );
	precache_weapon_entry( "spas12_zm", "spas12_upgraded_zm", "SPAS-12", 2000, 1000, true );
	precache_weapon_entry( "striker_zm", "striker_upgraded_zm", "Striker", 1500, 750, true );
	precache_weapon_entry( "model1887_zm", "model1887_upgraded_zm", "Model 1887", 500, 250, true );
	precache_weapon_entry( "ranger_zm", "ranger_upgraded_zm", "Ranger", 500, 250, true );
	precache_weapon_entry( "m14ebr_zm", "m14ebr_upgraded_zm", "M14 EBR", 500, 250, true );
	precache_weapon_entry( "m16_zm", "gl_m16_upgraded_zm", "M16", 1200, 600, true );
	precache_weapon_entry( "famas_zm", "famas_upgraded_zm", "FAMAS", 1200, 600, true );
	precache_weapon_entry( "fal_zm", "fal_upgraded_zm", "FAL", 1200, 600, true );
	precache_weapon_entry( "ak104_zm", "ak104_upgraded_zm", "AK-104", 1200, 600, true );
	precache_weapon_entry( "aug_eotech_zm", "aug_eotech_upgraded_zm", "AUG", 1200, 600, true );
	precache_weapon_entry( "tavor_zm", "tavor_upgraded_zm", "Tavor", 1200, 600, true );
	precache_weapon_entry( "m4a1tech_zm", "m4a1tech_upgraded_zm", "M4A1", 1200, 600, true );
	precache_weapon_entry( "scar_h_eotech_zm", "mk_scar_h_upgraded_zm", "SCAR-H", 1200, 600, true );
}

init_weapons_long()
{
	precache_weapon_entry( "cheytac_zm", "cheytac_upgraded_zm", "CheyTac", 2500, 1250, true );
	precache_weapon_entry( "as50_zm", "as50_upgraded_zm", "AS50", 2500, 1250, true );
	precache_weapon_entry( "wa2000_zm", "wa2000_upgraded_zm", "WA2000", 2500, 1250, true );
	precache_weapon_entry( "sniper_explosive_zm", "sniper_explosive_upgraded_zm", "Explosive Sniper", 2500, 1250, true );
	precache_weapon_entry( "l86_zm", "l86_upgraded_zm", "L86 LSW", 4000, 2000, true );
	precache_weapon_entry( "m79_zm", "m79_upgraded_zm", "M79", 2000, 1000, true );
	precache_weapon_entry( "at4_zm", "at4_upgraded_zm", "AT4", 2000, 1000, true );
}

init_weapons_specials()
{
	precache_weapon_entry( "knife_ballistic_zm", "knife_ballistic_upgraded_zm", "Ballistic Knife", 3000, 1500, true );
	precache_weapon_entry( "knife_ballistic_bowie_zm", "knife_ballistic_bowie_upgraded_zm", "Bowie Ballistic Knife", 3000, 1500, true );
	precache_weapon_entry( "crossbow_explosive_zm", "crossbow_explosive_upgraded_zm", "Explosive Crossbow", 1200, 600, true );
	precache_weapon_entry( "ray_gun_zm", "ray_gun_upgraded_zm", "Ray Gun", 10000, 4500, true );
	precache_weapon_entry( "tesla_gun_zm", "tesla_gun_upgraded_zm", "Wunderwaffe", 10000, 4500, true );
	precache_weapon_entry( "thundergun_zm", "thundergun_upgraded_zm", "Thundergun", 10000, 4500, true );
	precache_weapon_entry( "frag_grenade_zm", undefined, "Frag Grenade", 250, 250, false );
	precache_weapon_entry( "semtex_grenade_zm", undefined, "Semtex", 250, 250, false );
	precache_weapon_entry( "claymore_zm", undefined, "Claymore", 1000, 1000, false );
	precache_weapon_entry( "bouncingbetty_zm", undefined, "Bouncing Betty", 1000, 1000, false );
	precache_weapon_entry( "c4_zm", undefined, "C4", 1000, 1000, false );
	specials = [];
	specials[ 0 ] = "zombie_cymbal_monkey";
	specials[ 1 ] = "zombie_black_hole_bomb";
	specials[ 2 ] = "zombie_eel";
	specials[ 3 ] = "zombie_tesla";
	specials[ 4 ] = "trap_freeze_zm";
	specials[ 5 ] = "trap_fire_zm";
	specials[ 6 ] = "trap_shock_zm";
	specials[ 7 ] = "trap_shrink_zm";
	specials[ 8 ] = "zknife_bowie";
	for ( i = 0; i < specials.size; i++ )
	{
		precacheItem( specials[ i ] );
		if ( codol_isWeaponMounted( specials[ i ] ) )
		{
			level.zm_box_pool[ level.zm_box_pool.size ] = specials[ i ];
			register_special_hint( specials[ i ] );
		}
	}
	level.zm_box_pool[ level.zm_box_pool.size ] = "full_ammo";
}

register_special_hint( name )
{
	hint = name;
	if ( name == "zombie_black_hole_bomb" )
	{
		hint = &"ZOMBIE_BLACK_HOLE_BOMB";
	}
	else if ( name == "trap_fire_zm" )
	{
		hint = &"ZOMBIE_PLACEABLE_TRAP_FIRE";
	}
	else if ( name == "trap_freeze_zm" )
	{
		hint = &"ZOMBIE_PLACEABLE_TRAP_FREEZE";
	}
	else if ( name == "trap_shock_zm" )
	{
		hint = &"ZOMBIE_PLACEABLE_TRAP_SHOCK";
	}
	else if ( name == "trap_shrink_zm" )
	{
		hint = &"ZOMBIE_PLACEABLE_TRAP_SHRINK";
	}
	rec = spawnStruct();
	rec.weapon_name = name;
	rec.upgrade_name = undefined;
	rec.hint = hint;
	rec.cost = 1000;
	rec.ammo_cost = 1000;
	rec.is_in_box = true;
	level.zm_weapons[ name ] = rec;
}

weapon_record( name )
{
	if ( !isDefined( level.zm_weapons ) || !isDefined( level.zm_weapons[ name ] ) )
	{
		return undefined;
	}
	return level.zm_weapons[ name ];
}

get_weapon_cost( name )
{
	rec = weapon_record( name );
	if ( !isDefined( rec ) )
	{
		return 1000;
	}
	return rec.cost;
}

get_ammo_cost( name )
{
	rec = weapon_record( name );
	if ( !isDefined( rec ) )
	{
		return 500;
	}
	return rec.ammo_cost;
}

get_upgrade_name( name )
{
	rec = weapon_record( name );
	if ( !isDefined( rec ) || !isDefined( rec.upgrade_name ) )
	{
		return undefined;
	}
	if ( codol_isWeaponMounted( rec.upgrade_name ) )
	{
		return rec.upgrade_name;
	}
	return undefined;
}

is_upgraded_weapon( name )
{
	if ( !isDefined( name ) || !isDefined( level.zm_weapons ) )
	{
		return false;
	}
	keys = getArrayKeys( level.zm_weapons );
	for ( i = 0; i < keys.size; i++ )
	{
		rec = level.zm_weapons[ keys[ i ] ];
		if ( isDefined( rec.upgrade_name ) && rec.upgrade_name == name )
		{
			return true;
		}
	}
	return false;
}

is_weapon_included( name )
{
	return isDefined( weapon_record( name ) );
}

refill_player_ammo( player )
{
	if ( !isDefined( player ) || !isPlayer( player ) )
	{
		return;
	}
	weapons = player getWeaponsListAll();
	if ( !isDefined( weapons ) )
	{
		return;
	}
	for ( i = 0; i < weapons.size; i++ )
	{
		w = weapons[ i ];
		if ( isDefined( w ) && isSubStr( w, "_mp" ) || isDefined( w ) && isSubStr( w, "_zm" ) )
		{
			player giveMaxAmmo( w );
		}
	}
}

box_random_reward()
{
	if ( !isDefined( level.zm_box_pool ) || level.zm_box_pool.size < 1 )
	{
		return "full_ammo";
	}
	return level.zm_box_pool[ randomInt( level.zm_box_pool.size ) ];
}

give_box_reward( player, name )
{
	if ( !isDefined( player ) || !isPlayer( player ) || !isDefined( name ) )
	{
		return false;
	}
	if ( name == "full_ammo" )
	{
		refill_player_ammo( player );
		player iprintlnbold( &"ZOMBIE_POWERUP_MAX_AMMO" );
		return true;
	}
	if ( !codol_isWeaponMounted( name ) )
	{
		return false;
	}
	isPrimary = isWeaponPrimary( name );
	if ( isPrimary )
	{
		primaries = player getWeaponsListPrimaries();
		if ( isDefined( primaries ) && primaries.size >= 2 )
		{
			current = player getCurrentWeapon();
			if ( isDefined( current ) && isWeaponPrimary( current ) )
			{
				player takeWeapon( current );
			}
		}
	}
	player giveWeapon( name );
	player giveMaxAmmo( name );
	player switchToWeapon( name );
	rec = weapon_record( name );
	if ( isDefined( rec ) && isDefined( rec.hint ) && rec.hint != "" )
	{
		player iprintlnbold( rec.hint );
		return true;
	}
	player iprintlnbold( name );
	return true;
}
