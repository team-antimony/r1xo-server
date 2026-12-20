// SPDX-License-Identifier: AGPL-3.0-or-later
// Clean-room Zombies point-of-interest registry and attractor-slot allocator.
// Lure items register a POI; chase actors claim a ring slot, path toward it,
// and hand the slot back when they die or the lure is removed.

#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	if ( !isDefined( level.zombie_pois ) )
		level.zombie_pois = [];
	level.zombie_poi_trace_count = 0;
}

create_zombie_point_of_interest( attract_dist, num_attractors, added_poi_value, start_turned_on, initial_attract_func, arrival_attract_func )
{
	if ( !isDefined( level.zombie_pois ) )
		level.zombie_pois = [];

	if ( !isDefined( added_poi_value ) )
		added_poi_value = 0;
	if ( !isDefined( start_turned_on ) )
		start_turned_on = true;

	self.added_poi_value = added_poi_value;
	self.is_zombie_poi = true;
	self.poi_active = start_turned_on;

	if ( isDefined( attract_dist ) )
		self.poi_radius = attract_dist * attract_dist;
	else
		self.poi_radius = undefined;

	self.num_poi_attracts = num_attractors;
	self.attract_to_origin = true;
	self.attractor_array = [];
	self.claimed_attractor_positions = [];
	self.initial_attract_func = initial_attract_func;
	self.arrival_attract_func = arrival_attract_func;

	compact_pois();
	level.zombie_pois[ level.zombie_pois.size ] = self;
}

activate_zombie_point_of_interest()
{
	if ( !is_true( self.is_zombie_poi ) )
		return;

	self.poi_active = true;
	level notify( "zombie_poi_changed" );
}

deactivate_zombie_point_of_interest()
{
	if ( !is_true( self.is_zombie_poi ) )
		return;

	if ( isDefined( self.attractor_array ) )
	{
		attractors = self.attractor_array;
		for ( i = 0; i < attractors.size; i++ )
		{
			if ( isDefined( attractors[ i ] ) )
				attractors[ i ] notify( "kill_poi" );
		}
	}

	self.attractor_array = [];
	self.claimed_attractor_positions = [];
	self.poi_active = false;
	level notify( "zombie_poi_changed" );
}

remove_zombie_point_of_interest()
{
	self deactivate_zombie_point_of_interest();
	self.is_zombie_poi = undefined;
	compact_pois();
}

compact_pois()
{
	if ( !isDefined( level.zombie_pois ) )
	{
		level.zombie_pois = [];
		return;
	}

	kept = [];
	for ( i = 0; i < level.zombie_pois.size; i++ )
	{
		poi = level.zombie_pois[ i ];
		if ( !isDefined( poi ) )
			continue;
		if ( !is_true( poi.is_zombie_poi ) )
			continue;
		kept[ kept.size ] = poi;
	}
	level.zombie_pois = kept;
}

create_zombie_point_of_interest_attractor_positions( num_attract_dists, diff_per_dist, attractor_width )
{
	if ( !isDefined( self.num_poi_attracts ) || !is_true( self.is_zombie_poi ) )
		return;

	if ( !isDefined( num_attract_dists ) )
		num_attract_dists = 4;
	if ( !isDefined( diff_per_dist ) )
		diff_per_dist = 45;
	if ( !isDefined( attractor_width ) )
		attractor_width = 45;

	self.num_attract_dists = num_attract_dists;
	layout = poi_ring_layout( self.num_poi_attracts, num_attract_dists, diff_per_dist, attractor_width );
	built = self poi_fill_rings( self.origin, ( 0, 1, 0 ), layout.distances, layout.max_positions, layout.counts );
	if ( !isDefined( built ) )
		return;

	for ( k = 0; k < built.positions.size; k++ )
		built.positions[ k ].poi = self;

	self.attract_dists = layout.distances;
	self.max_attractor_dist = layout.distances[ layout.distances.size - 1 ] * 1.1;
	self.last_index = built.last_index;
	self.attractor_positions = built.positions;
	self.attract_to_origin = false;

	self notify( "attractor_positions_generated" );
	level notify( "attractor_positions_generated" );
}

poi_ring_layout( num_poi_attracts, num_attract_dists, diff_per_dist, attractor_width )
{
	layout = spawnStruct();
	layout.distances = [];
	layout.max_positions = [];
	layout.counts = [];

	for ( i = 0; i < num_attract_dists; i++ )
	{
		layout.distances[ i ] = diff_per_dist * ( i + 1 );
		layout.max_positions[ i ] = int( 3.14 * 2 * layout.distances[ i ] / attractor_width );
	}

	per_ring = num_poi_attracts / num_attract_dists;
	carry = 0;
	for ( i = 0; i < num_attract_dists; i++ )
	{
		if ( per_ring > ( layout.max_positions[ i ] + carry ) )
		{
			layout.counts[ i ] = layout.max_positions[ i ];
			carry += per_ring - layout.max_positions[ i ];
		}
		else
		{
			layout.counts[ i ] = per_ring + carry;
			carry = 0;
		}
	}

	return layout;
}

poi_fill_rings( origin, forward, distances, max_positions, counts )
{
	last_index = [];
	for ( i = 0; i < distances.size; i++ )
		last_index[ i ] = -1;

	positions = [];
	failed = 0;
	angle_offset = 0;
	prev_last_index = -1;

	for ( j = 0; j < distances.size; j++ )
	{
		if ( ( counts[ j ] + failed ) < max_positions[ j ] )
		{
			counts[ j ] += failed;
			failed = 0;
		}
		else if ( counts[ j ] < max_positions[ j ] )
		{
			counts[ j ] = max_positions[ j ];
			failed = max_positions[ j ] - counts[ j ];
		}

		ring = generated_radius_attract_positions( origin, forward, angle_offset, counts[ j ], distances[ j ] );
		for ( k = 0; k < ring.size; k++ )
		{
			slot = spawnStruct();
			slot.origin = ring[ k ];
			positions[ positions.size ] = slot;
		}

		failed += int( counts[ j ] ) - ring.size;
		angle_offset += 15;
		last_index[ j ] = int( counts[ j ] - failed + prev_last_index );
		prev_last_index = last_index[ j ];

		if ( !isDefined( self ) || !is_true( self.is_zombie_poi ) )
			return undefined;
	}

	built = spawnStruct();
	built.positions = positions;
	built.last_index = last_index;
	return built;
}

generated_radius_attract_positions( origin, forward, offset, num_positions, attract_radius )
{
	result = [];
	if ( num_positions < 1 )
		return result;

	step = 360 / num_positions;
	for ( i = offset; i < 360 + offset; i += step )
	{
		scaled = vector_scale( forward, attract_radius );
		rotated = ( ( cos( i ) * scaled[ 0 ] - sin( i ) * scaled[ 1 ] ),
			( sin( i ) * scaled[ 0 ] + cos( i ) * scaled[ 1 ] ), scaled[ 2 ] );

		pos = poi_ground_trace( origin + rotated + ( 0, 0, 100 ) );
		if ( !isDefined( pos ) )
			continue;

		if ( abs_val( pos[ 2 ] - origin[ 2 ] ) < 60 )
			result[ result.size ] = pos;
	}

	return result;
}

poi_ground_trace( pos )
{
	level.zombie_poi_trace_count++;
	if ( level.zombie_poi_trace_count >= 8 )
	{
		level.zombie_poi_trace_count = 0;
		wait( 0.05 );
	}
	return groundpos( pos );
}

abs_val( v )
{
	if ( v < 0 )
		return 0 - v;
	return v;
}

get_zombie_point_of_interest( origin )
{
	if ( is_true( self.ignore_all_poi ) )
		return undefined;
	if ( !isDefined( level.zombie_pois ) || level.zombie_pois.size == 0 )
		return undefined;

	best_poi = undefined;
	best_dist = 10000 * 10000;

	for ( i = 0; i < level.zombie_pois.size; i++ )
	{
		poi = level.zombie_pois[ i ];
		if ( !isDefined( poi ) || !is_true( poi.is_zombie_poi ) || !is_true( poi.poi_active ) )
			continue;
		if ( self is_ignoring_poi( poi ) )
			continue;

		dist = distanceSquared( origin, poi.origin ) - poi.added_poi_value;

		if ( isDefined( poi.poi_radius ) && dist >= poi.poi_radius )
			continue;
		if ( dist >= best_dist )
			continue;
		if ( !poi can_attract( self ) )
			continue;

		best_poi = poi;
		best_dist = dist;
	}

	if ( !isDefined( best_poi ) )
		return undefined;

	if ( is_true( best_poi._new_ground_trace ) || is_true( best_poi.attract_to_origin ) )
	{
		slot = spawnStruct();
		slot.origin = groundpos( best_poi.origin + ( 0, 0, 100 ) );
		if ( slot.origin[ 2 ] > best_poi.origin[ 2 ] + 60 )
			slot.origin = groundpos( best_poi.origin );
		slot.poi = best_poi;
		return slot;
	}

	return self add_poi_attractor( best_poi );
}

is_ignoring_poi( poi )
{
	if ( !isDefined( self.ignore_poi ) )
		return false;

	for ( i = 0; i < self.ignore_poi.size; i++ )
	{
		if ( isDefined( self.ignore_poi[ i ] ) && self.ignore_poi[ i ] == poi )
			return true;
	}
	return false;
}

can_attract( attractor )
{
	if ( !isDefined( self.attractor_array ) )
		self.attractor_array = [];

	if ( array_contains( self.attractor_array, attractor ) )
		return true;

	if ( isDefined( self.num_poi_attracts ) && self.attractor_array.size >= self.num_poi_attracts )
		return false;

	return true;
}

add_poi_attractor( zombie_poi )
{
	if ( !isDefined( zombie_poi ) )
		return undefined;
	if ( !isDefined( zombie_poi.attractor_array ) )
		zombie_poi.attractor_array = [];
	if ( !isDefined( zombie_poi.claimed_attractor_positions ) )
		zombie_poi.claimed_attractor_positions = [];

	held = self.zombie_poi_claim;
	if ( isDefined( held ) && isDefined( held.poi ) && held.poi == zombie_poi &&
		array_contains( zombie_poi.attractor_array, self ) )
		return held;

	if ( !isDefined( zombie_poi.attractor_positions ) || zombie_poi.attractor_positions.size <= 0 )
		return undefined;
	if ( !isDefined( zombie_poi.last_index ) )
		return undefined;

	bounds = poi_claim_bounds( zombie_poi );
	if ( !isDefined( bounds ) )
		return undefined;

	best_pos = self poi_pick_slot( zombie_poi, bounds );
	if ( !isDefined( best_pos ) )
		return undefined;

	zombie_poi.attractor_array[ zombie_poi.attractor_array.size ] = self;
	zombie_poi.claimed_attractor_positions[ zombie_poi.claimed_attractor_positions.size ] = best_pos;
	self.zombie_poi_claim = best_pos;
	self thread update_poi_on_death( zombie_poi );
	return best_pos;
}

poi_claim_bounds( zombie_poi )
{
	start = -1;
	end = -1;
	prev_boundary = -1;
	for ( i = 0; i < zombie_poi.last_index.size; i++ )
	{
		if ( zombie_poi.claimed_attractor_positions.size < zombie_poi.last_index[ i ] )
		{
			start = prev_boundary + 1;
			end = zombie_poi.last_index[ i ];
			break;
		}
		prev_boundary = zombie_poi.last_index[ i ];
	}

	if ( start < 0 )
		start = 0;
	if ( end < 0 )
		return undefined;
	if ( end >= zombie_poi.attractor_positions.size )
		end = zombie_poi.attractor_positions.size - 1;

	bounds = spawnStruct();
	bounds.start = start;
	bounds.end = end;
	return bounds;
}

poi_pick_slot( zombie_poi, bounds )
{
	best_dist = 10000 * 10000;
	best_pos = undefined;
	for ( i = int( bounds.start ); i <= int( bounds.end ); i++ )
	{
		pos = zombie_poi.attractor_positions[ i ];
		if ( !isDefined( pos ) )
			continue;
		if ( array_contains( zombie_poi.claimed_attractor_positions, pos ) )
			continue;
		dist = distanceSquared( pos.origin, self.origin );
		if ( !isDefined( best_pos ) || dist < best_dist )
		{
			best_dist = dist;
			best_pos = pos;
		}
	}
	return best_pos;
}

remove_poi_attractor( zombie_poi )
{
	if ( !isDefined( zombie_poi ) || !isDefined( zombie_poi.attractor_array ) )
		return;

	remaining = [];
	for ( i = 0; i < zombie_poi.attractor_array.size; i++ )
	{
		a = zombie_poi.attractor_array[ i ];
		if ( isDefined( a ) && a != self )
			remaining[ remaining.size ] = a;
	}
	zombie_poi.attractor_array = remaining;

	claim = self.zombie_poi_claim;
	if ( isDefined( claim ) && isDefined( zombie_poi.claimed_attractor_positions ) )
		zombie_poi.claimed_attractor_positions = array_without( zombie_poi.claimed_attractor_positions, claim );
	self.zombie_poi_claim = undefined;
}

update_poi_on_death( zombie_poi )
{
	self endon( "kill_poi" );
	claim = self.zombie_poi_claim;
	self waittill( "death" );

	if ( !isDefined( zombie_poi ) || !isDefined( zombie_poi.attractor_array ) )
		return;

	alive = [];
	for ( i = 0; i < zombie_poi.attractor_array.size; i++ )
	{
		a = zombie_poi.attractor_array[ i ];
		if ( isDefined( a ) && isAlive( a ) )
			alive[ alive.size ] = a;
	}
	zombie_poi.attractor_array = alive;

	if ( isDefined( claim ) && isDefined( zombie_poi.claimed_attractor_positions ) )
		zombie_poi.claimed_attractor_positions = array_without( zombie_poi.claimed_attractor_positions, claim );
}

invalidate_attractor_pos( position )
{
	if ( !isDefined( position ) )
		return;
	poi = position.poi;
	if ( !isDefined( poi ) )
		return;

	if ( isDefined( poi.attractor_positions ) && array_contains( poi.attractor_positions, position ) )
	{
		index = 0;
		for ( i = 0; i < poi.attractor_positions.size; i++ )
		{
			if ( poi.attractor_positions[ i ] == position )
				index = i;
		}
		if ( isDefined( poi.last_index ) )
		{
			for ( i = 0; i < poi.last_index.size; i++ )
			{
				if ( index <= poi.last_index[ i ] )
					poi.last_index[ i ] = poi.last_index[ i ] - 1;
			}
		}
		poi.attractor_positions = array_without( poi.attractor_positions, position );
		self remove_poi_attractor( poi );
		return;
	}

	if ( !isDefined( self.poi_bad_path_count ) )
		self.poi_bad_path_count = 0;
	self.poi_bad_path_count++;
	if ( self.poi_bad_path_count >= 2 )
	{
		self.poi_bad_path_count = 0;
		self add_poi_to_ignore_list( poi );
		codolprintln( "CoDOL zm poi: ent " + self getEntityNumber() + " cannot path to the poi at " + poi.origin + "; ignoring it" );
	}
}

add_poi_to_ignore_list( poi )
{
	if ( !isDefined( self.ignore_poi ) )
		self.ignore_poi = [];
	if ( !array_contains( self.ignore_poi, poi ) )
		self.ignore_poi[ self.ignore_poi.size ] = poi;
}

remove_poi_from_ignore_list( poi )
{
	if ( isDefined( self.ignore_poi ) )
		self.ignore_poi = array_without( self.ignore_poi, poi );
}

zombie_follow_poi()
{
	position = self get_zombie_point_of_interest( self.origin );

	if ( !isDefined( position ) || !isDefined( position.poi ) || !isDefined( position.origin ) )
	{
		self zombie_release_poi();
		return false;
	}

	poi = position.poi;
	current = self.zombie_poi_current;
	if ( !isDefined( current ) || current != poi )
	{
		self notify( "zombie_poi_changed" );
		self.zombie_poi_current = poi;
		self.zombie_poi_arrived = false;
		if ( !isDefined( level.zombie_poi_retargets ) )
			level.zombie_poi_retargets = 0;
		level.zombie_poi_retargets++;
		codolprintln( "CoDOL zm poi: ent " + self getEntityNumber() + " leaves flesh for the poi at " + poi.origin + " (goal " + position.origin + ", " + int( distance( self.origin, poi.origin ) ) + " units away)" );

		if ( isDefined( poi.initial_attract_func ) )
			self thread [[ poi.initial_attract_func ]]( poi );
		if ( isDefined( poi.arrival_attract_func ) )
			self thread [[ poi.arrival_attract_func ]]( poi );

		self thread poi_bad_path_watch( poi );
	}

	if ( !maps\mp\gametypes\_zombiemode_locomotion::valid( self.zombie_poi_intent ) )
	{
		self.zombie_poi_intent = self maps\mp\gametypes\_zombiemode_locomotion::claim( "poi", position.origin, 32, 1 );
	}
	else
	{
		self maps\mp\gametypes\_zombiemode_locomotion::renew( self.zombie_poi_intent );
		self maps\mp\gametypes\_zombiemode_locomotion::goal( self.zombie_poi_intent, position.origin, 32, !isDefined( self.zombie_poi_goal ) );
	}
	self.zombie_poi_goal = position.origin;

	if ( self maps\mp\gametypes\_zombiemode_locomotion::owns( self.zombie_poi_intent ) &&
		distanceSquared( self.origin, position.origin ) < 48 * 48 )
	{
		if ( !is_true( self.zombie_poi_arrived ) )
		{
			self.zombie_poi_arrived = true;
			self orientMode( "face point", poi.origin );
		}
	}

	return true;
}

zombie_release_poi()
{
	if ( isDefined( self.zombie_poi_current ) || isDefined( self.zombie_poi_goal ) )
	{
		self notify( "zombie_poi_changed" );
		codolprintln( "CoDOL zm poi: ent " + self getEntityNumber() + " returns to flesh" );
	}

	old = self.zombie_poi_current;
	if ( isDefined( old ) )
		self remove_poi_attractor( old );

	self.zombie_poi_current = undefined;
	self.zombie_poi_goal = undefined;
	self.zombie_poi_claim = undefined;

	if ( is_true( self.zombie_poi_arrived ) )
	{
		self.zombie_poi_arrived = false;
		if ( self maps\mp\gametypes\_zombiemode_locomotion::owns( self.zombie_poi_intent ) )
			self orientMode( "face default" );
	}
	self maps\mp\gametypes\_zombiemode_locomotion::release( self.zombie_poi_intent );
	self.zombie_poi_intent = undefined;
}

poi_bad_path_watch( poi )
{
	self endon( "death" );
	self endon( "zombie_poi_changed" );

	for ( ;; )
	{
		self waittill( "bad_path" );
		if ( !isDefined( poi ) )
			return;

		position = self.zombie_poi_claim;
		if ( !isDefined( position ) )
		{
			position = spawnStruct();
			position.poi = poi;
		}
		self invalidate_attractor_pos( position );
		self.zombie_poi_goal = undefined;
	}
}

array_contains( array, item )
{
	if ( !isDefined( array ) || !isDefined( item ) )
		return false;
	for ( i = 0; i < array.size; i++ )
	{
		if ( isDefined( array[ i ] ) && array[ i ] == item )
			return true;
	}
	return false;
}

array_without( array, item )
{
	result = [];
	if ( !isDefined( array ) )
		return result;
	for ( i = 0; i < array.size; i++ )
	{
		if ( !isDefined( array[ i ] ) )
			continue;
		if ( isDefined( item ) && array[ i ] == item )
			continue;
		result[ result.size ] = array[ i ];
	}
	return result;
}

count_dead( list )
{
	total = 0;
	if ( !isDefined( list ) )
		return total;
	for ( i = 0; i < list.size; i++ )
	{
		if ( !isDefined( list[ i ] ) || !isAlive( list[ i ] ) )
			total++;
	}
	return total;
}

zombies_in_radius( origin, radius )
{
	result = [];
	if ( !isDefined( level.zombies ) )
		return result;
	limit = radius * radius;
	for ( i = 0; i < level.zombies.size; i++ )
	{
		z = level.zombies[ i ];
		if ( !isDefined( z ) || !isAlive( z ) )
			continue;
		if ( distanceSquared( z.origin, origin ) <= limit )
			result[ result.size ] = z;
	}
	return result;
}
