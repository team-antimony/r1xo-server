// Zombies spawn-zone selection from the C1 map's info_volume entities.
// T5 maps/_zombiemode_zone_manager.gsc zone_init/manage_zones: each
// player_volume targets its own script_struct spawner group.  CoDOL's
// maps carry purchased-door/debris flags; volume contact alone is not an
// unlock condition because the player's hull can overlap a closed doorway.

#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	level.zm_spawn_zones = [];
	level.zm_zone_mode = getDvar( "mapname" );

	// This VM's filtered getEntArray only accepts native ent_fields; C1's
	// script_noteworthy is dynamic and returns undefined as a filter key.
	// Enumerate once and test the authored keys on each live entity.
	entities = getEntArray();
	if ( !isDefined( entities ) )
		entities = [];
	for ( i = 0; i < entities.size; i++ )
	{
		volume = entities[ i ];
		if ( !isDefined( volume.classname ) || volume.classname != "info_volume" ||
			!isDefined( volume.script_noteworthy ) || volume.script_noteworthy != "player_volume" )
			continue;
		if ( !isDefined( volume.targetname ) || !isDefined( volume.target ) )
			continue;

		zone = zone_by_name( volume.targetname );
		if ( !isDefined( zone ) )
		{
			zone = spawnStruct();
			zone.name = volume.targetname;
			zone.spawner_target = volume.target;
			zone.volumes = [];
			zone.spawners = [];
			zone.enabled = false;

			group = get_struct_array( volume.target, "targetname" );
			if ( !isDefined( group ) )
				group = [];
			for ( j = 0; j < group.size; j++ )
			{
				if ( isDefined( group[ j ].script_noteworthy ) && group[ j ].script_noteworthy == "zombie_spawner" )
					zone.spawners[ zone.spawners.size ] = group[ j ];
			}
			level.zm_spawn_zones[ level.zm_spawn_zones.size ] = zone;
		}
		zone.volumes[ zone.volumes.size ] = volume;
	}

	// Spawners that cannot put a zombie on the map are never used: no floor
	// under them (zm_zombie_training carries Prototype's spawner groups at
	// Prototype's coordinates; several drop to z -2031).
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
		level.zm_spawn_zones[ i ].spawners = spawners_with_floor( level.zm_spawn_zones[ i ] );

	if ( level.zm_zone_mode == "zm_zombie_training" )
		training_group_spawners_by_window();
	if ( level.zm_zone_mode == "zm_sumpf_sh" )
		sumpf_bind_entrance_zones();

	// The first room is authored as start_zone on Prototype and Training.
	// Asylum has split starts; player occupancy selects the correct side.
	if ( level.zm_zone_mode == "zm_prototype_sh" || level.zm_zone_mode == "zm_zombie_training" )
	{
		zone = zone_by_name( "start_zone" );
		if ( isDefined( zone ) )
			zone.enabled = true;
	}

	level.enemy_spawns = [];
	if ( level.zm_spawn_zones.size < 1 )
	{
		// Some server builds do not instantiate C1's info_volume entities.
		// Keep the match playable until native entity spawning is corrected.
		level.enemy_spawns = get_struct_array( "zombie_spawner", "script_noteworthy" );
		if ( !isDefined( level.enemy_spawns ) )
			level.enemy_spawns = [];
		codolprintln( "CoDOL zm zones: no live player_volume; using all authored spawners" );
		return;
	}
	refresh_spawners();
	level thread zone_watch();
	codolprintln( "CoDOL zm zones: " + level.zm_spawn_zones.size + " map-authored player volumes/groups on " + level.zm_zone_mode );
	if ( isDefined( level.exterior_goals ) )
	{
		available = 0;
		for ( i = 0; i < level.exterior_goals.size; i++ )
		{
			if ( entrance_available( level.exterior_goals[ i ] ) )
				available++;
		}
		codolprintln( "CoDOL zm zones: entrances in open zones " + available + "/" + level.exterior_goals.size );
	}
}

zone_by_name( name )
{
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		if ( level.zm_spawn_zones[ i ].name == name )
			return level.zm_spawn_zones[ i ];
	}
	return undefined;
}

enable_zone( name )
{
	zone = zone_by_name( name );
	if ( isDefined( zone ) && !zone.enabled )
	{
		zone.enabled = true;
		codolprintln( "CoDOL zm zones: enabled " + name + " (" + zone.spawners.size + " spawners)" );
	}
}

zone_watch()
{
	level endon( "intermission" );
	for ( ;; )
	{
		refresh_spawners();
		wait( 1 );
	}
}

refresh_spawners()
{
	// These are the map's actual purchased-door/debris flags.  The exact
	// prototype graph is T5 zombie_cod5_prototype::prototype_zone_init.
	// Training carries these flag names only on Prototype's leftover debris
	// triggers; its own doors (door2..door5_tutorial) set no flag.
	if ( level.zm_zone_mode == "zm_prototype_sh" )
	{
		if ( flag( "start_2_upstairs" ) || flag( "box_2_upstairs" ) )
			enable_zone( "upstairs_zone" );
		if ( flag( "start_2_box" ) || flag( "box_2_upstairs" ) )
			enable_zone( "box_zone" );
	}

	// Occupancy selects active spawners, but does not prove a door is open.
	// The authored volumes overlap closed doors on Factory, Asylum and Sumpf.
	players = getPlayers();
	occupied = [];
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		zone = level.zm_spawn_zones[ i ];
		occupied[ i ] = false;
		for ( j = 0; j < players.size && !occupied[ i ]; j++ )
		{
			if ( !isAlive( players[ j ] ) )
				continue;
			for ( k = 0; k < zone.volumes.size; k++ )
			{
				if ( players[ j ] isTouching( zone.volumes[ k ] ) )
				{
					occupied[ i ] = true;
					if ( zone_can_unlock_on_touch( zone.name ) )
						zone.enabled = true;
					break;
				}
			}
		}
	}

	new_spawns = [];
	active_names = "";
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		zone = level.zm_spawn_zones[ i ];
		active = occupied[ i ];
		if ( !active && level.zm_zone_mode == "zm_prototype_sh" )
			active = occupied_adjacent_zone( zone.name, occupied );
		if ( !zone.enabled || !active )
			continue;
		active_names = active_names + zone.name + ",";
		for ( j = 0; j < zone.spawners.size; j++ )
		{
			if ( spawner_entrance_available( zone.spawners[ j ] ) )
				new_spawns[ new_spawns.size ] = zone.spawners[ j ];
		}
	}

	// The T5 manager retains the initial room when nobody occupies an
	// eligible volume (loading, downed players, or a zone without spawners).
	if ( new_spawns.size < 1 )
	{
		for ( i = 0; i < level.zm_spawn_zones.size; i++ )
		{
			zone = level.zm_spawn_zones[ i ];
			if ( !zone.enabled )
				continue;
			active_names = active_names + zone.name + ",";
			for ( j = 0; j < zone.spawners.size; j++ )
			{
				if ( spawner_entrance_available( zone.spawners[ j ] ) )
					new_spawns[ new_spawns.size ] = zone.spawners[ j ];
			}
		}
	}

	level.enemy_spawns = new_spawns;
	if ( !isDefined( level.zm_last_active_zone_names ) || active_names != level.zm_last_active_zone_names )
	{
		level.zm_last_active_zone_names = active_names;
		codolprintln( "CoDOL zm zones: active " + active_names + " spawners " + new_spawns.size );
	}
}

// The authored group alone does not identify the destination room.  Factory
// puts a spawner targeting outside_west_zone_barriers in receiver's group.
// Check its own target before adding it to either active or fallback spawns.
spawner_entrance_available( sp )
{
	if ( !isDefined( level.exterior_goals ) || level.exterior_goals.size < 1 )
		return true;
	desired = maps\mp\gametypes\_zombiemode_spawner::spawn_point_desired_origin( sp );
	if ( isDefined( desired ) )
		return entrance_available( get_closest( desired, level.exterior_goals ) );
	for ( i = 0; i < level.exterior_goals.size; i++ )
		if ( entrance_available( level.exterior_goals[ i ] ) )
			return true;
	return false;
}

zone_can_unlock_on_touch( name )
{
	// Prototype is unlocked by its three explicit purchase flags above.
	if ( level.zm_zone_mode == "zm_prototype_sh" )
		return false;
	if ( level.zm_zone_mode == "zm_asylum_sh" )
		return asylum_zone_unlocked( name );
	if ( level.zm_zone_mode == "zm_sumpf_sh" )
		return sumpf_zone_unlocked( name );
	if ( level.zm_zone_mode == "zm_factory_sh" )
		return factory_zone_unlocked( name );
	return true;
}

// Asylum has two starting rooms and a loop of purchased rooms upstairs.
// Either door bordering a room permits entry, including the return route
// from the opposite starting room.  Use trigger flags, not model names.
asylum_zone_unlocked( name )
{
	if ( name == "west_downstairs_zone" || name == "west2_downstairs_zone" )
		return true;
	if ( name == "north_downstairs_zone" )
		return flag( "north_door1" ) || flag( "north_upstairs_blocker" );
	if ( name == "north_upstairs_zone" )
		return flag( "north_upstairs_blocker" ) || flag( "upstairs_north_door1" );
	if ( name == "north2_upstairs_zone" )
		return flag( "upstairs_north_door1" ) || flag( "upstairs_north_door2" );
	if ( name == "kitchen_upstairs_zone" )
		return flag( "upstairs_north_door2" ) || flag( "magic_box_north" );
	if ( name == "power_upstairs_zone" )
		return flag( "magic_box_north" ) || flag( "magic_box_south" );
	if ( name == "south2_upstairs_zone" )
		return flag( "south_access_1" ) || flag( "magic_box_south" );
	if ( name == "south_upstairs_zone" )
		return flag( "south_upstairs_blocker" ) || flag( "south_access_1" );
	return false;
}

// Sumpf starts on the upper floor.  The attic remains gated by its own door
// after the stair debris is cleared.  Either central exit reaches downstairs;
// each outside branch and hut has its own independently purchased blocker.
sumpf_zone_unlocked( name )
{
	if ( name == "center_building_upstairs" )
		return true;
	if ( name == "center_building_upstairs_buy" )
		return flag( "unlock_hospital_upstairs" );
	if ( name == "center_building_combined" )
		return flag( "unlock_hospital_downstairs" ) || flag( "unlock_hospital_upstairs" );
	if ( name == "southwest_outside" )
		return flag( "sw_magic_box" );
	if ( name == "northwest_outside" )
		return flag( "nw_magic_box" );
	if ( name == "northeast_outside" )
		return flag( "ne_magic_box" );
	if ( name == "southeast_outside" )
		return flag( "se_magic_box" );
	if ( name == "southwest_building" )
		return flag( "southwest_building_unlocked" );
	if ( name == "northwest_building" )
		return flag( "northwest_building_unlocked" );
	if ( name == "northeast_building" )
		return flag( "northeast_building_unlocked" );
	if ( name == "southeast_building" )
		return flag( "southeast_building_unlocked" );
	return false;
}

// All 19 Sumpf windows lack <zone>_barriers labels.  Its broad downstairs
// group also targets both attic windows, and an outside group targets a
// downstairs window.  Bind the downstairs defaults first, then let the
// dedicated upstairs/attic/hut groups identify each actual destination.
sumpf_bind_entrance_zones()
{
	sumpf_bind_entrance_zone( "center_building_combined" );
	names = strTok( "center_building_upstairs,center_building_upstairs_buy,southwest_building,northwest_building,northeast_building,southeast_building", "," );
	for ( i = 0; i < names.size; i++ )
		sumpf_bind_entrance_zone( names[ i ] );
}

sumpf_bind_entrance_zone( name )
{
	zone = zone_by_name( name );
	if ( !isDefined( zone ) || !isDefined( level.exterior_goals ) || level.exterior_goals.size < 1 )
		return;
	for ( i = 0; i < zone.spawners.size; i++ )
	{
		desired = maps\mp\gametypes\_zombiemode_spawner::spawn_point_desired_origin( zone.spawners[ i ] );
		if ( !isDefined( desired ) )
			continue;
		node = get_closest( desired, level.exterior_goals );
		if ( isDefined( node ) )
			node.zm_destination_zone = name;
	}
}

// Factory's purchase flags are authored on the door/debris USE triggers.
// Receiver and the south courtyard form the starting area.  Either upper
// staircase reaches the shared bridge; the opposite staircase can then be
// bought from above.  The two south shortcut gates author no script_flag,
// so their removed use trigger is the purchase state (door_opened deletes
// every trigger for that target).  Do not infer any of these from occupancy.
factory_zone_unlocked( name )
{
	if ( name == "receiver_zone" || name == "outside_south_zone" )
		return true;
	if ( name == "outside_west_zone" )
		return flag( "enter_outside_west" ) || !isDefined( getEnt( "outside_south_west_door", "target" ) );
	if ( name == "outside_east_zone" )
		return flag( "enter_outside_east" ) || !isDefined( getEnt( "outside_south_east_door", "target" ) );
	if ( name == "warehouse_bottom_zone" )
		return flag( "enter_warehouse_building" ) || flag( "enter_warehouse_second_floor" );
	if ( name == "wnuen_zone" )
		return flag( "enter_wnuen_building" ) || flag( "enter_wnuen_loading_dock" );
	if ( name == "warehouse_top_zone" || name == "bridge_zone" || name == "wnuen_bridge_zone" )
		return flag( "enter_warehouse_second_floor" ) || flag( "enter_wnuen_loading_dock" );
	if ( name == "tp_west_zone" )
		return flag( "enter_tp_west" );
	if ( name == "tp_east_zone" )
		return flag( "enter_tp_east" );
	if ( name == "tp_south_zone" )
		return flag( "enter_tp_south" );
	return false;
}

// T5 _zombiemode_zone_manager.gsc deactivate_initial_barrier_goals (:138)
// and enable_zone (:300): an exterior_goal WITHOUT a script_noteworthy is
// always a valid entrance; one WITH a script_noteworthy is off until the zone
// "<zone>_barriers" names is enabled.  T5's zombie_think itself searches every
// exterior_goal (:471, :508, :666).
//
// The test this replaced classified the first entity the goal targets -- a
// board or the clip brushmodel, whose origin sits on the window line -- against
// the player volumes, and accepted the window only when that point fell inside
// an enabled zone.  The window line is the volume's edge, so 8 of Prototype's
// 12 windows always failed (4/12 at round start with every zone enabled).
// Prototype/Asylum/Training leave their goals unlabelled.  Sumpf's unlabelled
// goals receive destination-room bindings above; Factory carries authored
// <zone>_barriers labels.  Both forms must gate every entry and retry path.
entrance_available( node )
{
	if ( !isDefined( node ) )
		return false;
	if ( isDefined( node.zm_destination_zone ) )
	{
		zone = zone_by_name( node.zm_destination_zone );
		return isDefined( zone ) && zone.enabled;
	}
	if ( !isDefined( node.script_noteworthy ) || node.script_noteworthy == "" )
		return true;
	if ( !isDefined( level.zm_spawn_zones ) )
		return true;
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		zone = level.zm_spawn_zones[ i ];
		if ( zone.enabled && node.script_noteworthy == zone.name + "_barriers" )
			return true;
	}
	return false;
}

// The point a zombie lands on after climbing through this window: the
// node_negotiation_end of the window's traversal (the begin node sits 15-20
// units outside the exterior_goal, the end 60-90 units inside it).
entrance_inside_point( goal )
{
	if ( isDefined( goal.zm_inside_point ) )
		return goal.zm_inside_point;

	nodes = getAllNodes();
	best = undefined;
	best_dist = 160 * 160;
	for ( i = 0; isDefined( nodes ) && i < nodes.size; i++ )
	{
		if ( !isDefined( nodes[ i ].classname ) || nodes[ i ].classname != "node_negotiation_end" )
			continue;
		d = distanceSquared( nodes[ i ].origin, goal.origin );
		if ( d < best_dist )
		{
			best = nodes[ i ].origin;
			best_dist = d;
		}
	}
	goal.zm_inside_point = best;
	return best;
}

// The zone whose player volume contains point, else undefined.  Bounds test
// with the same slack T5's volume check gets from the player's own hull.
zone_at_point( point )
{
	if ( !isDefined( point ) || !isDefined( level.zm_spawn_zones ) )
		return undefined;
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		zone = level.zm_spawn_zones[ i ];
		for ( j = 0; j < zone.volumes.size; j++ )
		{
			mins = zone.volumes[ j ] getAbsMins();
			maxs = zone.volumes[ j ] getAbsMaxs();
			if ( point[ 0 ] >= mins[ 0 ] - 16 && point[ 0 ] <= maxs[ 0 ] + 16 &&
				point[ 1 ] >= mins[ 1 ] - 16 && point[ 1 ] <= maxs[ 1 ] + 16 &&
				point[ 2 ] >= mins[ 2 ] - 16 && point[ 2 ] <= maxs[ 2 ] + 16 )
				return zone;
		}
	}
	return undefined;
}

spawner_has_connected_entrance( sp )
{
	component = codol_navComponent( sp.origin );
	if ( component < 0 || !isDefined( level.exterior_goals ) || level.exterior_goals.size < 1 )
		return true;
	for ( n = 0; n < level.exterior_goals.size; n++ )
	{
		node = level.exterior_goals[ n ];
		if ( !isDefined( node.zm_nav_component ) )
			node.zm_nav_component = codol_navComponent( node.origin );
		if ( node.zm_nav_component == component )
			return true;
	}
	return false;
}

spawners_with_floor( zone )
{
	kept = [];
	for ( i = 0; i < zone.spawners.size; i++ )
	{
		sp = zone.spawners[ i ];
		if ( !spawner_has_connected_entrance( sp ) )
		{
			codolprintln( "CoDOL zm zones: spawner " + sp.origin + " has no authored graph connection to an entrance; not used" );
			continue;
		}
		trace = bulletTrace( sp.origin + ( 0, 0, 16 ), sp.origin - ( 0, 0, 256 ), false, undefined );
		if ( trace[ "fraction" ] < 1 )
			kept[ kept.size ] = sp;
		else
			codolprintln( "CoDOL zm zones: spawner " + sp.origin + " (" + zone.name + ") has no floor below it; not used" );
	}
	return kept;
}

// The zone a window's inside point belongs to: the volume that contains it,
// else the nearest volume within max_dist (bounds distance).
zone_for_point( point, max_dist )
{
	zone = zone_at_point( point );
	if ( isDefined( zone ) )
		return zone;
	best = undefined;
	best_dist = max_dist * max_dist;
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		for ( j = 0; j < level.zm_spawn_zones[ i ].volumes.size; j++ )
		{
			d = distance_to_volume_sq( point, level.zm_spawn_zones[ i ].volumes[ j ] );
			if ( d < best_dist )
			{
				best = level.zm_spawn_zones[ i ];
				best_dist = d;
			}
		}
	}
	return best;
}

distance_to_volume_sq( point, volume )
{
	mins = volume getAbsMins();
	maxs = volume getAbsMaxs();
	total = 0;
	for ( k = 0; k < 3; k++ )
	{
		gap = 0;
		if ( point[ k ] < mins[ k ] )
			gap = mins[ k ] - point[ k ];
		else if ( point[ k ] > maxs[ k ] )
			gap = point[ k ] - maxs[ k ];
		total += gap * gap;
	}
	return total;
}

// zm_zombie_training (CoDOL's own map; no T5 counterpart, and no CoDOL zone
// ships a level script for it) authors its zombie spawners per WINDOW:
// window_spawners (2) target nodes inside the window at (565 1335 272), and
// window1..3_wave1..3 (18) target nodes inside the three final-room windows.
// None of those groups is the target of a player_volume, so the volume-based
// grouping never used them.  The map's player_volumes instead target
// upstairs_zone_spawners / box_zone_spawners, which are Prototype's groups
// left in the map at Prototype's coordinates (every one of them is 800-1750
// units outside Training's volumes; none can reach a Training window).
//
// So, as T5 groups spawners by the zone their window opens into: every
// targeted spawner joins the zone its window's inside point lies in (the
// window at (565 1335 272) opens 124 units past upstairs_zone's last volume,
// the nearest), and an untargeted spawner stays in its authored zone only
// when it stands within 192 units of that zone's volumes (start_zone's own
// spawner (125 -1246 272) is 148 away; the nearest Prototype leftover is 270).
training_group_spawners_by_window()
{
	groups = [];
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		zone = level.zm_spawn_zones[ i ];
		kept = [];
		for ( j = 0; j < zone.spawners.size; j++ )
		{
			sp = zone.spawners[ j ];
			if ( isDefined( sp.target ) && sp.target != "" )
				continue;
			near = false;
			for ( k = 0; k < zone.volumes.size && !near; k++ )
				near = distance_to_volume_sq( sp.origin, zone.volumes[ k ] ) <= 192 * 192;
			if ( near )
				kept[ kept.size ] = sp;
			else
				codolprintln( "CoDOL zm zones: spawner " + sp.origin + " (" + zone.name + ") is outside the map's zones; not used" );
		}
		zone.spawners = kept;
	}

	if ( !isDefined( level.exterior_goals ) )
		return;

	all = get_struct_array( "zombie_spawner", "script_noteworthy" );
	added = 0;
	for ( i = 0; i < all.size; i++ )
	{
		sp = all[ i ];
		if ( !isDefined( sp.target ) || sp.target == "" )
			continue;
		node = getNode( sp.target, "targetname" );
		if ( !isDefined( node ) )
			continue;
		window = get_closest( node.origin, level.exterior_goals );
		if ( !isDefined( window ) )
			continue;
		zone = zone_for_point( entrance_inside_point( window ), 256 );
		if ( !isDefined( zone ) )
			continue;
		trace = bulletTrace( sp.origin + ( 0, 0, 16 ), sp.origin - ( 0, 0, 256 ), false, undefined );
		if ( trace[ "fraction" ] >= 1 )
			continue;
		zone.spawners[ zone.spawners.size ] = sp;
		added++;
	}
	codolprintln( "CoDOL zm zones: Training window spawners grouped by the zone their window opens into: " + added );
}

occupied_adjacent_zone( name, occupied )
{
	for ( z = 0; z < level.zm_spawn_zones.size; z++ )
	{
		if ( !occupied[ z ] )
			continue;
		other = level.zm_spawn_zones[ z ].name;
		if ( ( ( name == "start_zone" && other == "upstairs_zone" ) || ( name == "upstairs_zone" && other == "start_zone" ) ) && flag( "start_2_upstairs" ) )
			return true;
		if ( ( ( name == "start_zone" && other == "box_zone" ) || ( name == "box_zone" && other == "start_zone" ) ) && flag( "start_2_box" ) )
			return true;
		if ( ( ( name == "box_zone" && other == "upstairs_zone" ) || ( name == "upstairs_zone" && other == "box_zone" ) ) && flag( "box_2_upstairs" ) )
			return true;
	}
	return false;
}
