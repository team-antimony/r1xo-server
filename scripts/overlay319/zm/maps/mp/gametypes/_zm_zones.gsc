// Clean-room ZM map-authored spawn zones and spawner list.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;

zm_zone_by_name( name )
{
	if ( !isDefined( level.zm_spawn_zones ) )
	{
		return undefined;
	}
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		if ( level.zm_spawn_zones[ i ].name == name )
		{
			return level.zm_spawn_zones[ i ];
		}
	}
	return undefined;
}

zm_zone_unlocked_by_flags( name )
{
	mapname = getDvar( "mapname" );
	if ( mapname == "zm_prototype_sh" )
	{
		return zm_unlock_prototype( name );
	}
	if ( mapname == "zm_asylum_sh" )
	{
		return zm_unlock_asylum( name );
	}
	if ( mapname == "zm_sumpf_sh" )
	{
		return zm_unlock_sumpf( name );
	}
	if ( mapname == "zm_factory_sh" )
	{
		return zm_unlock_factory( name );
	}
	return true;
}

zm_unlock_prototype( name )
{
	if ( name == "start_zone" )
	{
		return true;
	}
	if ( name == "upstairs_zone" )
	{
		return zm_flag( "start_2_upstairs" ) || zm_flag( "box_2_upstairs" );
	}
	if ( name == "box_zone" )
	{
		return zm_flag( "start_2_box" ) || zm_flag( "box_2_upstairs" );
	}
	return false;
}

zm_unlock_asylum( name )
{
	if ( name == "west_downstairs_zone" || name == "west2_downstairs_zone" )
	{
		return true;
	}
	if ( name == "north_downstairs_zone" )
	{
		return zm_flag( "north_door1" ) || zm_flag( "north_upstairs_blocker" );
	}
	if ( name == "north_upstairs_zone" )
	{
		return zm_flag( "north_upstairs_blocker" ) || zm_flag( "upstairs_north_door1" );
	}
	if ( name == "north2_upstairs_zone" )
	{
		return zm_flag( "upstairs_north_door1" ) || zm_flag( "upstairs_north_door2" );
	}
	if ( name == "kitchen_upstairs_zone" )
	{
		return zm_flag( "upstairs_north_door2" ) || zm_flag( "magic_box_north" );
	}
	if ( name == "power_upstairs_zone" )
	{
		return zm_flag( "magic_box_north" ) || zm_flag( "magic_box_south" );
	}
	if ( name == "south2_upstairs_zone" )
	{
		return zm_flag( "south_access_1" ) || zm_flag( "magic_box_south" );
	}
	if ( name == "south_upstairs_zone" )
	{
		return zm_flag( "south_upstairs_blocker" ) || zm_flag( "south_access_1" );
	}
	return false;
}

zm_unlock_sumpf( name )
{
	if ( name == "center_building_upstairs" )
	{
		return true;
	}
	if ( name == "center_building_upstairs_buy" )
	{
		return zm_flag( "unlock_hospital_upstairs" );
	}
	if ( name == "center_building_combined" )
	{
		return zm_flag( "unlock_hospital_downstairs" ) || zm_flag( "unlock_hospital_upstairs" );
	}
	if ( name == "southwest_outside" )
	{
		return zm_flag( "sw_magic_box" );
	}
	if ( name == "northwest_outside" )
	{
		return zm_flag( "nw_magic_box" );
	}
	if ( name == "northeast_outside" )
	{
		return zm_flag( "ne_magic_box" );
	}
	if ( name == "southeast_outside" )
	{
		return zm_flag( "se_magic_box" );
	}
	if ( name == "southwest_building" )
	{
		return zm_flag( "southwest_building_unlocked" );
	}
	if ( name == "northwest_building" )
	{
		return zm_flag( "northwest_building_unlocked" );
	}
	if ( name == "northeast_building" )
	{
		return zm_flag( "northeast_building_unlocked" );
	}
	if ( name == "southeast_building" )
	{
		return zm_flag( "southeast_building_unlocked" );
	}
	return false;
}

zm_unlock_factory( name )
{
	if ( name == "receiver_zone" || name == "outside_south_zone" )
	{
		return true;
	}
	if ( name == "outside_west_zone" )
	{
		return zm_flag( "enter_outside_west" ) || !isDefined( getEnt( "outside_south_west_door", "target" ) );
	}
	if ( name == "outside_east_zone" )
	{
		return zm_flag( "enter_outside_east" ) || !isDefined( getEnt( "outside_south_east_door", "target" ) );
	}
	if ( name == "warehouse_bottom_zone" )
	{
		return zm_flag( "enter_warehouse_building" ) || zm_flag( "enter_warehouse_second_floor" );
	}
	if ( name == "wnuen_zone" )
	{
		return zm_flag( "enter_wnuen_building" ) || zm_flag( "enter_wnuen_loading_dock" );
	}
	if ( name == "warehouse_top_zone" || name == "bridge_zone" || name == "wnuen_bridge_zone" )
	{
		return zm_flag( "enter_warehouse_second_floor" ) || zm_flag( "enter_wnuen_loading_dock" );
	}
	if ( name == "tp_west_zone" )
	{
		return zm_flag( "enter_tp_west" );
	}
	if ( name == "tp_east_zone" )
	{
		return zm_flag( "enter_tp_east" );
	}
	if ( name == "tp_south_zone" )
	{
		return zm_flag( "enter_tp_south" );
	}
	return false;
}

init_zones( initialZoneName )
{
	level.zm_spawn_zones = [];
	level.zm_enemy_spawns = [];
	level.zm_dog_spawns = [];
	level.zm_rise_spawns = [];
	level.zm_active_zones = [];
	level.zm_zone_mode = getDvar( "mapname" );
	init_zone_volumes();
	bind_zone_spawners();
	zm_log( "zones=" + level.zm_spawn_zones.size + " spawners=" + level.zm_all_spawner_points.size );
	enable_initial_zones( initialZoneName );
	refresh_zones();
	level thread zone_monitor();
}

init_zone_volumes()
{
	volumes = getEntArray( "player_volume", "script_noteworthy" );
	for ( i = 0; i < volumes.size; i++ )
	{
		vol = volumes[ i ];
		if ( !isDefined( vol.targetname ) || vol.targetname == "" )
		{
			continue;
		}
		zone = zm_zone_by_name( vol.targetname );
		if ( !isDefined( zone ) )
		{
			zone = spawnStruct();
			zone.name = vol.targetname;
			zone.spawner_target = "";
			zone.volumes = [];
			zone.spawners = [];
			zone.dog_spawners = [];
			zone.rise_spawners = [];
			zone.enabled = false;
			level.zm_spawn_zones[ level.zm_spawn_zones.size ] = zone;
		}
		zone.volumes[ zone.volumes.size ] = vol;
	}
	if ( level.zm_spawn_zones.size < 1 )
	{
		zone = spawnStruct();
		zone.name = "all";
		zone.spawner_target = "";
		zone.volumes = [];
		zone.spawners = [];
		zone.dog_spawners = [];
		zone.rise_spawners = [];
		zone.enabled = true;
		level.zm_spawn_zones[ 0 ] = zone;
	}
}

enable_initial_zones( initialZoneName )
{
	anyEnabled = false;
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		zone = level.zm_spawn_zones[ i ];
		if ( zm_zone_unlocked_by_flags( zone.name ) )
		{
			zone.enabled = true;
			anyEnabled = true;
		}
	}
	if ( isDefined( initialZoneName ) )
	{
		zone = zm_zone_by_name( initialZoneName );
		if ( isDefined( zone ) )
		{
			zone.enabled = true;
			anyEnabled = true;
		}
	}
	if ( level.zm_spawn_zones.size > 0 && !anyEnabled )
	{
		level.zm_spawn_zones[ 0 ].enabled = true;
	}
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		zone = level.zm_spawn_zones[ i ];
		if ( zone.enabled )
		{
			zm_log( "zone " + zone.name + " enabled spawners=" + zone.spawners.size );
		}
	}
}

zm_zone_short_spawner_name( zoneName )
{
	if ( zoneName.size > 5 && getSubStr( zoneName, zoneName.size - 5, zoneName.size ) == "_zone" )
	{
		return getSubStr( zoneName, 0, zoneName.size - 5 ) + "_spawners";
	}
	return undefined;
}

bind_zone_dog_spawners( zone, expected, alt )
{
	dogs = common_scripts\utility::getstructarray( expected + "_dog", "targetname" );
	if ( isDefined( dogs ) )
	{
		for ( d = 0; d < dogs.size; d++ )
		{
			zone.dog_spawners[ zone.dog_spawners.size ] = dogs[ d ];
		}
	}
	if ( isDefined( alt ) && alt != expected )
	{
		altDogs = common_scripts\utility::getstructarray( alt + "_dog", "targetname" );
		if ( isDefined( altDogs ) )
		{
			for ( d = 0; d < altDogs.size; d++ )
			{
				zone.dog_spawners[ zone.dog_spawners.size ] = altDogs[ d ];
			}
		}
	}
}

bind_zone_rise_spawners( zone, expected, alt )
{
	rises = common_scripts\utility::getstructarray( expected + "_rise", "targetname" );
	if ( isDefined( rises ) )
	{
		for ( r = 0; r < rises.size; r++ )
		{
			zone.rise_spawners[ zone.rise_spawners.size ] = rises[ r ];
		}
	}
	if ( isDefined( alt ) && alt != expected )
	{
		altRises = common_scripts\utility::getstructarray( alt + "_rise", "targetname" );
		if ( isDefined( altRises ) )
		{
			for ( r = 0; r < altRises.size; r++ )
			{
				zone.rise_spawners[ zone.rise_spawners.size ] = altRises[ r ];
			}
		}
	}
}

bind_zone_event_spawners()
{
	mapname = getDvar( "mapname" );
	if ( mapname == "zm_prototype_sh" )
	{
		doorSpawns = common_scripts\utility::getstructarray( "zombie_spawner_door", "targetname" );
		zone = zm_zone_by_name( "start_zone" );
		if ( isDefined( doorSpawns ) && isDefined( zone ) )
		{
			for ( i = 0; i < doorSpawns.size; i++ )
			{
				doorSpawns[ i ].zm_spawn_event = true;
				zone.spawners[ zone.spawners.size ] = doorSpawns[ i ];
			}
		}
	}
	else if ( mapname == "zm_sumpf_sh" )
	{
		initSpawns = common_scripts\utility::getstructarray( "southwest_initial_zombies", "targetname" );
		zone = zm_zone_by_name( "southwest_outside" );
		if ( isDefined( initSpawns ) && isDefined( zone ) )
		{
			for ( i = 0; i < initSpawns.size; i++ )
			{
				initSpawns[ i ].zm_spawn_event = true;
				zone.spawners[ zone.spawners.size ] = initSpawns[ i ];
			}
		}
	}
}

bind_zone_spawners()
{
	allSpawners = [];
	structSpawners = common_scripts\utility::getstructarray( "zombie_spawner", "script_noteworthy" );
	if ( isDefined( structSpawners ) )
	{
		for ( s = 0; s < structSpawners.size; s++ )
		{
			allSpawners[ allSpawners.size ] = structSpawners[ s ];
		}
	}
	level.zm_all_spawner_points = allSpawners;
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		zone = level.zm_spawn_zones[ i ];
		expected = zone.name + "_spawners";
		alt = zm_zone_short_spawner_name( zone.name );
		for ( j = 0; j < allSpawners.size; j++ )
		{
			sp = allSpawners[ j ];
			if ( !isDefined( sp.targetname ) )
			{
				continue;
			}
			if ( sp.targetname == expected || ( isDefined( alt ) && sp.targetname == alt ) )
			{
				zone.spawners[ zone.spawners.size ] = sp;
			}
		}
		bind_zone_dog_spawners( zone, expected, alt );
		bind_zone_rise_spawners( zone, expected, alt );
	}
	bind_zone_event_spawners();
}

zm_zone_occupied( zone, players )
{
	for ( p = 0; p < players.size; p++ )
	{
		for ( v = 0; v < zone.volumes.size; v++ )
		{
			if ( players[ p ] isTouching( zone.volumes[ v ] ) )
			{
				return true;
			}
		}
	}
	return false;
}

collect_enabled_zone_rises()
{
	out = [];
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		if ( level.zm_spawn_zones[ i ].enabled )
		{
			out = append_zone_rise_spawners( out, level.zm_spawn_zones[ i ] );
		}
	}
	return out;
}

collect_enabled_zone_dogs()
{
	out = [];
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		if ( level.zm_spawn_zones[ i ].enabled )
		{
			out = append_zone_dog_spawners( out, level.zm_spawn_zones[ i ] );
		}
	}
	return out;
}

refresh_zones()
{
	players = zm_get_valid_players();
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		zone = level.zm_spawn_zones[ i ];
		occupied = zm_zone_occupied( zone, players );
		zone.occupied = occupied;
		if ( occupied && zm_zone_unlocked_by_flags( zone.name ) )
		{
			zone.enabled = true;
		}
	}
	new_spawns = [];
	new_dogs = [];
	new_rises = [];
	active = [];
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		zone = level.zm_spawn_zones[ i ];
		if ( zone.enabled && zone.occupied )
		{
			active[ active.size ] = zone.name;
			new_spawns = append_zone_spawners( new_spawns, zone );
			new_dogs = append_zone_dog_spawners( new_dogs, zone );
			new_rises = append_zone_rise_spawners( new_rises, zone );
		}
	}
	if ( new_spawns.size < 1 )
	{
		for ( i = 0; i < level.zm_spawn_zones.size; i++ )
		{
			zone = level.zm_spawn_zones[ i ];
			if ( zone.enabled )
			{
				active[ active.size ] = zone.name;
				new_spawns = append_zone_spawners( new_spawns, zone );
				new_dogs = append_zone_dog_spawners( new_dogs, zone );
				new_rises = append_zone_rise_spawners( new_rises, zone );
			}
		}
	}
	if ( new_dogs.size < 1 )
	{
		new_dogs = collect_enabled_zone_dogs();
	}
	if ( new_rises.size < 1 )
	{
		new_rises = collect_enabled_zone_rises();
	}
	level.zm_enemy_spawns = new_spawns;
	level.zm_dog_spawns = new_dogs;
	level.zm_rise_spawns = new_rises;
	level.zm_active_zones = active;
}

append_zone_spawners( out, zone )
{
	for ( j = 0; j < zone.spawners.size; j++ )
	{
		out[ out.size ] = zone.spawners[ j ];
	}
	return out;
}

append_zone_dog_spawners( out, zone )
{
	if ( !isDefined( zone.dog_spawners ) )
	{
		return out;
	}
	for ( j = 0; j < zone.dog_spawners.size; j++ )
	{
		out[ out.size ] = zone.dog_spawners[ j ];
	}
	return out;
}

append_zone_rise_spawners( out, zone )
{
	if ( !isDefined( zone.rise_spawners ) )
	{
		return out;
	}
	for ( j = 0; j < zone.rise_spawners.size; j++ )
	{
		out[ out.size ] = zone.rise_spawners[ j ];
	}
	return out;
}

zone_monitor()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		wait( 0.5 );
		refresh_zones();
	}
}

get_active_spawner_points()
{
	if ( !isDefined( level.zm_enemy_spawns ) )
	{
		return [];
	}
	return level.zm_enemy_spawns;
}

get_active_dog_spawner_points()
{
	if ( !isDefined( level.zm_dog_spawns ) )
	{
		return [];
	}
	return level.zm_dog_spawns;
}

get_active_rise_spawner_points()
{
	if ( !isDefined( level.zm_rise_spawns ) )
	{
		return [];
	}
	return level.zm_rise_spawns;
}
