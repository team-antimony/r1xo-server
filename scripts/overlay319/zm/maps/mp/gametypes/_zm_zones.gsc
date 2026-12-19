// Clean-room ZM zone activation & spawner unlock tracking for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;

init_zones( initialZoneName )
{
	level.zm_zones = [];
	level.zm_active_zones = [];
	level.zm_spawners_by_zone = [];

	volumes = getEntArray( "player_volume", "script_noteworthy" );
	for ( i = 0; i < volumes.size; i++ )
	{
		vol = volumes[ i ];
		name = vol.targetname;
		if ( !isDefined( name ) || name == "" )
		{
			continue;
		}
		if ( !isDefined( level.zm_zones[ name ] ) )
		{
			zone = spawnStruct();
			zone.name = name;
			zone.enabled = false;
			zone.occupied = false;
			zone.volumes = [];
			zone.adjacent = [];
			zone.spawners = [];
			level.zm_zones[ name ] = zone;
			level.zm_zones_list[ level.zm_zones_list.size ] = name;
		}
		z = level.zm_zones[ name ];
		z.volumes[ z.volumes.size ] = vol;
	}

	bind_zone_spawners();
	if ( isDefined( initialZoneName ) && isDefined( level.zm_zones[ initialZoneName ] ) )
	{
		enable_zone( initialZoneName );
	}
	else if ( level.zm_zones_list.size > 0 )
	{
		enable_zone( level.zm_zones_list[ 0 ] );
	}
	flush_pending_adjacent();
	level thread zone_monitor();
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
	entSpawners = getEntArray( "zombie_spawner", "script_noteworthy" );
	for ( s = 0; s < entSpawners.size; s++ )
	{
		allSpawners[ allSpawners.size ] = entSpawners[ s ];
	}
	level.zm_all_spawner_points = allSpawners;
	for ( i = 0; i < level.zm_zones_list.size; i++ )
	{
		zName = level.zm_zones_list[ i ];
		zone = level.zm_zones[ zName ];
		expected = zName + "_spawners";
		for ( j = 0; j < allSpawners.size; j++ )
		{
			sp = allSpawners[ j ];
			if ( isDefined( sp.targetname ) && ( sp.targetname == expected || strStartsWith( sp.targetname, zName ) ) )
			{
				zone.spawners[ zone.spawners.size ] = sp;
			}
		}
	}
}

flush_pending_adjacent()
{
	if ( !isDefined( level.zm_pending_adjacent ) )
	{
		return;
	}
	for ( i = 0; i < level.zm_pending_adjacent.size; i++ )
	{
		spec = level.zm_pending_adjacent[ i ];
		bind_adjacent( spec.a, spec.b, spec.flag );
	}
	level.zm_pending_adjacent = [];
}

register_adjacent( zoneA, zoneB, flagName )
{
	if ( !isDefined( level.zm_zones ) )
	{
		if ( !isDefined( level.zm_pending_adjacent ) )
		{
			level.zm_pending_adjacent = [];
		}
		spec = spawnStruct();
		spec.a = zoneA;
		spec.b = zoneB;
		spec.flag = flagName;
		level.zm_pending_adjacent[ level.zm_pending_adjacent.size ] = spec;
		return;
	}
	bind_adjacent( zoneA, zoneB, flagName );
}

bind_adjacent( zoneA, zoneB, flagName )
{
	if ( !isDefined( level.zm_zones[ zoneA ] ) || !isDefined( level.zm_zones[ zoneB ] ) )
	{
		return;
	}
	link = spawnStruct();
	link.to = zoneB;
	link.flag = flagName;
	zA = level.zm_zones[ zoneA ];
	zA.adjacent[ zA.adjacent.size ] = link;

	linkBack = spawnStruct();
	linkBack.to = zoneA;
	linkBack.flag = flagName;
	zB = level.zm_zones[ zoneB ];
	zB.adjacent[ zB.adjacent.size ] = linkBack;

	if ( isDefined( flagName ) && flagName != "" )
	{
		zm_flag_init( flagName );
		level thread watch_zone_flag( flagName, zoneA, zoneB );
	}
}

watch_zone_flag( flagName, zoneA, zoneB )
{
	level endon( "game_ended" );
	zm_flag_wait( flagName );
	enable_zone( zoneA );
	enable_zone( zoneB );
}

enable_zone( name )
{
	if ( !isDefined( level.zm_zones ) || !isDefined( level.zm_zones[ name ] ) )
	{
		return;
	}
	z = level.zm_zones[ name ];
	if ( !z.enabled )
	{
		z.enabled = true;
		zm_log( "Zone enabled: " + name + " (" + z.spawners.size + " spawner points)" );
	}
}

zone_monitor()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		wait 0.5;
		if ( !isDefined( level.zm_zones_list ) )
		{
			continue;
		}
		players = zm_get_alive_players();
		active = collect_active_zones( players );
		if ( active.size == 0 )
		{
			active = collect_enabled_zones();
		}
		level.zm_active_zones = active;
	}
}

collect_active_zones( players )
{
	active = [];
	for ( i = 0; i < level.zm_zones_list.size; i++ )
	{
		zName = level.zm_zones_list[ i ];
		z = level.zm_zones[ zName ];
		if ( !z.enabled )
		{
			z.occupied = false;
			continue;
		}
		z.occupied = any_player_in_zone( players, z );
		if ( !z.occupied )
		{
			continue;
		}
		active[ active.size ] = zName;
		active = append_unlocked_adjacent( active, z );
	}
	return active;
}

any_player_in_zone( players, zone )
{
	for ( p = 0; p < players.size; p++ )
	{
		if ( player_in_zone( players[ p ], zone ) )
		{
			return true;
		}
	}
	return false;
}

append_unlocked_adjacent( active, zone )
{
	for ( a = 0; a < zone.adjacent.size; a++ )
	{
		adj = zone.adjacent[ a ];
		if ( isDefined( adj.flag ) && adj.flag != "" && !zm_flag( adj.flag ) )
		{
			continue;
		}
		enable_zone( adj.to );
		if ( !zm_array_contains( active, adj.to ) )
		{
			active[ active.size ] = adj.to;
		}
	}
	return active;
}

collect_enabled_zones()
{
	active = [];
	for ( i = 0; i < level.zm_zones_list.size; i++ )
	{
		zName = level.zm_zones_list[ i ];
		if ( level.zm_zones[ zName ].enabled )
		{
			active[ active.size ] = zName;
		}
	}
	return active;
}

player_in_zone( player, zone )
{
	for ( i = 0; i < zone.volumes.size; i++ )
	{
		if ( player isTouching( zone.volumes[ i ] ) )
		{
			return true;
		}
	}
	return false;
}

get_active_spawner_points()
{
	out = [];
	if ( isDefined( level.zm_active_zones ) )
	{
		for ( i = 0; i < level.zm_active_zones.size; i++ )
		{
			out = append_zone_spawners( out, level.zm_active_zones[ i ] );
		}
	}
	if ( out.size == 0 && isDefined( level.zm_all_spawner_points ) )
	{
		return level.zm_all_spawner_points;
	}
	return out;
}

append_zone_spawners( out, zName )
{
	if ( !isDefined( level.zm_zones[ zName ] ) )
	{
		return out;
	}
	z = level.zm_zones[ zName ];
	for ( j = 0; j < z.spawners.size; j++ )
	{
		out[ out.size ] = z.spawners[ j ];
	}
	return out;
}
