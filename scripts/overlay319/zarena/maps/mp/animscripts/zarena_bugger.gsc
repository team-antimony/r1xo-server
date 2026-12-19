/* THE ISLAND FLYER ("bugger" / poison mosquito): two-entity presentation.
 *
 * WHY TWO ENTITIES.
 *
 * MEASURED facts that force this shape:
 *   - animtrees/zombie_bugger.atr is 63 bytes and holds ONLY two bare clip
 *     names (zom_parasite_spawner_idle, zom_parasite_missile_idle) with no
 *     named node at all. It is a prop clip list, like script_model.atr.
 *   - The model c_zom_parasite is a 124-bone quadruped; its own two clips are
 *     122 and 123 bone tracks.
 *   - Every ai_zombie_flier_attack_v1..v6 clip lives in generic_human and is
 *     authored for the HUMANOID rig. Asking this model to play them aborts the
 *     client with "25 j_spine4 <ent>".
 *   - setanimknoball needs a root that is a strict ancestor of the clip; a flat
 *     clip list has no such node.
 *   - scriptModelPlayAnim refuses anything that is not
 *     eType == ET_SCRIPTMOVER && classname == script_model.
 *
 * So the creature cannot animate as an actor. The original island build put it
 * on screen as a SCRIPT MODEL playing its own pose.
 *
 * The compromise here keeps both halves:
 *   ACTOR (invisible)  -- AI brain: flight path, target selection, the guided
 *                         bug missile, damage, death. Uses the ordinary
 *                         humanoid zombie model so the client never pairs a
 *                         quadruped skeleton with a humanoid tree.
 *   PROP  (visible)    -- c_zom_parasite wearing its own pose, LINKED to the
 *                         actor so the engine follows it every frame.
 *
 * The animscript declares generic_human (the actor's tree) and drives the prop
 * by NAME through scriptModelPlayAnim, so no %token is ever validated against
 * the wrong tree. */
#include maps\mp\gametypes\_zombiemode_utility;
#using_animtree( "generic_human" );

/* PRESENTATION RESOURCES. The island zone carries effects named for this
 * creature itself, and the sound bank carries its own aliases:
 *
 *   maps/za_island/fx_bug_explode        -- the burst
 *   maps/za_island/za_bug_glow           -- its body glow
 *   zmb_bugger_exp     -> zmbarena/zmb_bugger_exp_1.wav + _exp_2.wav
 *   zmb_bugger_fire    -> zmbarena/zmb_bugger_fire.wav
 *   zmb_bugger_fly_lp  -> zmbarena/zmb_bugger_fly_lp.wav
 *
 * MEASURED from the zone: zmb_bugger_exp is a 2-variant random at 500-1500
 * units, non-looping; zmb_bugger_fly_lp is the only looping alias. */

precache()
{
	level.zarena_bugger_ready = false;
	/* Set the movement speed BEFORE any early return below. The two guards that
	 * follow can bail out of precache, and the movement functions multiply by
	 * this value unconditionally; leaving it undefined would turn every step
	 * into an undefined arithmetic error rather than a missing feature. */
	level.zarena_bugger_speed = 240;
	if ( !codol_isModelMounted( "c_zom_parasite" ) )
		return;
	precacheModel( "c_zom_parasite" );
	precacheModel( "tag_origin" );
	/* Only the idle pose is precached: MEASURED, zom_parasite_missile_idle is
	 * not a member of exactly one declared animtree (the server reports
	 * "cannot play animation ... (it is not in exactly one declared
	 * animtree)"), so asking the prop for it is refused and leaves the prop
	 * frozen wherever the attack started. The attack therefore reuses the idle
	 * pose, which IS addressable, and sells the beat with the muzzle sound and
	 * the missile itself. */
	precacheMpAnim( "zom_parasite_spawner_idle" );
	weapon = "zombie_bugger_bug_missile";
	if ( getWeaponIndexFromName( weapon ) <= 0 )
		return;
	precacheItem( weapon );
	level.zarena_bugger_exp_fx = loadFX( "maps/za_island/fx_bug_explode" );
	level.zarena_bugger_glow_fx = loadFX( "maps/za_island/za_bug_glow" );

	/* ENGAGEMENT BAND. LOCAL tuning values, not recovered from the original
	 * build: the island data records no range for this creature, and the only
	 * shipped weapon is a guided missile, which says nothing about when the AI
	 * chose to release it.
	 *
	 * MEASURED against the arena's own scale: the player react/melee reach in
	 * this tree is 64 units and the zombies' crow-flies engagement max is 128
	 * (_zarena_pve.gsc setEngagementMaxDist). 900 was roughly seven times the
	 * zombie engagement distance and read as "it shoots me from across the
	 * beach", so the default is now 420: about 3.3x the zombie engagement max,
	 * comfortably inside missile range but clearly a mid-range threat.
	 *
	 * Both figures are dvar-overridable for testing without a rebuild:
	 *   set zarena_bugger_fire_range 420
	 *   set zarena_bugger_min_range  220
	 * A value <= 0 keeps the built-in default. */
	range = getDvarInt( "zarena_bugger_fire_range", 420 );
	if ( range <= 0 )
		range = 420;
	backoff = getDvarInt( "zarena_bugger_min_range", 220 );
	if ( backoff <= 0 )
		backoff = 220;
	/* The backoff must stay strictly inside the fire band, or the creature
	 * would retreat the moment it became able to shoot. */
	if ( backoff >= range )
		backoff = range / 2;
	level.zarena_bugger_fire_range_sq = range * range;
	level.zarena_bugger_min_range_sq = backoff * backoff;
	level.zarena_bugger_hover_offset = ( 0, 0, 160 );
	/* One speed for every movement path (patrol legs, glide, retreat), in
	 * units per second, so the creature never changes pace between them.
	 * dvar-overridable for testing like the range band. */
	speed = getDvarInt( "zarena_bugger_speed", 240 );
	if ( speed <= 0 )
		speed = 240;
	level.zarena_bugger_speed = speed;
	codolprintln( "CoDOL zarena flyer: fire within " + range + ", back off under " + backoff );
	level.zarena_bugger_ready = true;
}

// Three cave entry routes from the island addon. Reuse their first flight legs
// before handing movement over to the target-facing attack loop.
route( ordinal )
{
	points = [];
	if ( ordinal % 3 == 0 )
	{
		points[ 0 ] = ( -3598, 560, 1502 );
		points[ 1 ] = ( -3390, 0, 1166 );
		points[ 2 ] = ( -3246, -112, 934 );
		points[ 3 ] = ( -3054, -256, 866 );
	}
	else if ( ordinal % 3 == 1 )
	{
		points[ 0 ] = ( -3758, -2048, 602 );
		points[ 1 ] = ( -3643, -945, 509 );
		points[ 2 ] = ( -3630, -752, 634 );
		points[ 3 ] = ( -3502, -528, 666 );
	}
	else
	{
		points[ 0 ] = ( -4414, -960, 766 );
		points[ 1 ] = ( -4264.5, -861, 966 );
		points[ 2 ] = ( -4032, -670, 866 );
		points[ 3 ] = ( -3829.5, -513.5, 766 );
	}
	return points;
}

/* The active package also authors a Bugger in fortress wave16. Cave entry
 * coordinates are outside that region. Start from the wave's already checked
 * authored ground entrance and admit only a clear airborne route to a live
 * player on the same navigation component. Failure keeps the spawn budget. */
fortress_route( origin, actor )
{
	points = [];
	if ( level.gameEnded || level.zarena_region != "fortress" || origin[ 0 ] < -2400 || !canSpawn( origin ) )
		return points;
	anchor = maps\mp\gametypes\_zarena_pve::closest_player( origin );
	if ( !isDefined( anchor ) || !isAlive( anchor ) ||
	     ( isDefined( anchor.laststand ) && anchor.laststand ) || anchor.origin[ 0 ] < -2400 )
		return points;
	component = codol_navcomponent( origin );
	if ( component < 0 || component != codol_navcomponent( anchor.origin ) )
		return points;
	budget = spawnstruct();
	budget.traces = 0;
	budget.limit = 4096;
	budget.actor = actor;
	end = anchor.origin + level.zarena_bugger_hover_offset;
	if ( !fortress_endpoint( end, budget ) )
		return points;
	// Prefer the existing direct route. The same per-request script trace
	// budget also covers floor queries, detour search and final verification.
	for ( lift = 64; lift <= 160; lift = lift + 32 )
	{
		start = origin + ( 0, 0, lift );
		if ( !fortress_endpoint( start, budget ) || codol_navcomponent( start ) != component ||
		     !fortress_ascent( origin + ( 0, 0, 32 ), start, anchor, budget ) ||
		     !fortress_trace( start, end, anchor, budget ) )
			continue;
		points[ 0 ] = start;
		points[ 1 ] = end;
		codolprintln( "CoDOL zarena flyer: verified fortress route " + start + " -> " + end );
		return points;
	}
	return fortress_detour( origin, anchor, component, budget );
}

/* Only the map's original node coordinates are cached. Floor, component,
 * endpoint hulls and visibility remain live for each request, including after
 * a door or clip brush changes. Class-2 nodes are returned by getAllNodes();
 * getNodeArray does not accept classname as its native lookup key. */
fortress_raw_nodes()
{
	if ( isDefined( level.zarena_bugger_fortress_raw_nodes ) )
		return level.zarena_bugger_fortress_raw_nodes;
	points = [];
	nodes = getAllNodes();
	if ( nodes.size > 8192 )
		return points;
	for ( i = 0; i < nodes.size; i++ )
	{
		if ( isDefined( nodes[ i ].origin ) && nodes[ i ].origin[ 0 ] >= -2400 )
			points[ points.size ] = nodes[ i ].origin;
	}
	level.zarena_bugger_fortress_raw_nodes = points;
	return points;
}

fortress_trace( from, to, anchor, budget )
{
	if ( budget.traces >= budget.limit )
		return false;
	budget.traces++;
	if ( isDefined( budget.actor ) )
	{
		trace = budget.actor codol_actorHullTrace( from, to );
		return trace[ "passed" ];
	}
	return bulletTracePassed( from, to, false, anchor );
}

/* Before an actor exists the picker can only prefilter the authored entrance.
 * Actual admission uses the live actor's bounds and clip mask, including both
 * solid flags. No hull or collision result is cached between requests. */
fortress_endpoint( point, budget )
{
	if ( !isDefined( budget.actor ) )
		return canSpawn( point );
	if ( budget.traces >= budget.limit )
		return false;
	budget.traces++;
	trace = budget.actor codol_actorHullTrace( point, point );
	return trace[ "passed" ];
}

/* Spawn directly occupies the first airborne point. This provenance ray is
 * not a swept takeoff: no actor moves from the ground+32 point to that lift.
 * Every actual flight edge uses fortress_trace and the live actor hull. */
fortress_ascent( from, to, anchor, budget )
{
	if ( budget.traces >= budget.limit )
		return false;
	budget.traces++;
	return bulletTracePassed( from, to, false, anchor );
}

fortress_floor( base, budget )
{
	if ( budget.traces >= budget.limit )
		return undefined;
	budget.traces++;
	trace = bulletTrace( base + ( 0, 0, 24 ), base - ( 0, 0, 96 ), false, undefined );
	if ( !isDefined( trace ) || trace[ "fraction" ] >= 1 || trace[ "normal" ][ 2 ] < 0.5 )
		return undefined;
	return trace[ "position" ] + ( 0, 0, 8 );
}

/* The 2026-11-28 headless spatial probe covered all 167 fortress component
 * nodes, without truncation. One first legal lift per map node retained the
 * full region and found a route around the wall that blocks all 13 authored
 * entrances' straight approaches. No new map coordinates are introduced.
 *
 * The picker uses player-box endpoints and center rays as a prefilter. Once
 * the native actor exists, endpoints and every actual flight edge use its
 * actual box/mask. The flight loop rechecks each step with the same hull.
 * Every exposed script trace, including the final path check, shares 4096
 * calls. Over-capacity or exhausted searches return no route, never a prefix. */
fortress_detour( origin, anchor, component, budget )
{
	points = [];
	starts = [];
	for ( lift = 64; lift <= 160; lift = lift + 32 )
	{
		point = origin + ( 0, 0, lift );
		if ( !fortress_endpoint( point, budget ) || codol_navcomponent( point ) != component ||
		     !fortress_ascent( origin + ( 0, 0, 32 ), point, anchor, budget ) )
			continue;
		starts[ starts.size ] = points.size;
		points[ points.size ] = point;
	}
	if ( starts.size < 1 )
		return [];
	raw = fortress_raw_nodes();
	for ( number = 0; number < raw.size; number++ )
	{
		base = raw[ number ];
		if ( codol_navcomponent( base ) != component )
			continue;
		ground = fortress_floor( base, budget );
		if ( !isDefined( ground ) || !canSpawn( ground ) || codol_navcomponent( ground ) != component )
			continue;
		for ( lift = 64; lift <= 160; lift = lift + 32 )
		{
			point = ground + ( 0, 0, lift );
			if ( !fortress_endpoint( point, budget ) || codol_navcomponent( point ) != component ||
			     !fortress_ascent( ground + ( 0, 0, 32 ), point, anchor, budget ) )
				continue;
			// Reserve one slot for the target. Refuse overflow rather than
			// discarding later map nodes and silently losing spatial coverage.
			if ( points.size >= 255 )
				return [];
			points[ points.size ] = point;
			break;
		}
		if ( budget.traces >= budget.limit )
			return [];
	}
	end = anchor.origin + level.zarena_bugger_hover_offset;
	if ( !fortress_endpoint( end, budget ) || codol_navcomponent( end ) != component )
		return [];
	points[ points.size ] = end;
	path = fortress_graph_path( points, starts, anchor, budget );
	if ( path.size < 2 || !canSpawn( origin ) ||
	     !fortress_ascent( origin + ( 0, 0, 32 ), path[ 0 ], anchor, budget ) )
		return [];
	codolprintln( "CoDOL zarena flyer: verified fortress detour " + path.size + " points with " + budget.traces + " script traces" );
	return path;
}

/* Multi-source BFS over at most 256 live endpoints. All possible directed
 * edges within 384 units are considered in stable map order; there is no
 * nearest-neighbor truncation or cached visibility to hide a valid detour. */
fortress_graph_path( points, starts, anchor, budget )
{
	if ( points.size < 2 || points.size > 256 || starts.size < 1 || starts.size > 4 )
		return [];
	parents = [];
	visited = [];
	legal = [];
	queue = [];
	for ( i = 0; i < points.size; i++ )
	{
		parents[ i ] = -1;
		visited[ i ] = false;
		legal[ i ] = fortress_endpoint( points[ i ], budget );
	}
	for ( i = 0; i < starts.size; i++ )
	{
		index = starts[ i ];
		if ( index < 0 || index >= points.size || !legal[ index ] || visited[ index ] )
			continue;
		visited[ index ] = true;
		queue[ queue.size ] = index;
	}
	goal = points.size - 1;
	if ( !legal[ goal ] )
		return [];
	head = 0;
	found = false;
	while ( head < queue.size && !found )
	{
		current = queue[ head ];
		head++;
		for ( next = 0; next < points.size; next++ )
		{
			if ( visited[ next ] || !legal[ next ] ||
			     distanceSquared( points[ current ], points[ next ] ) > 147456 )
				continue;
			if ( budget.traces >= budget.limit )
				return [];
			if ( !fortress_trace( points[ current ], points[ next ], anchor, budget ) )
				continue;
			visited[ next ] = true;
			parents[ next ] = current;
			queue[ queue.size ] = next;
			if ( next == goal )
			{
				found = true;
				break;
			}
		}
	}
	if ( !found )
		return [];
	reverse = [];
	index = goal;
	while ( index >= 0 )
	{
		if ( reverse.size >= 256 )
			return [];
		reverse[ reverse.size ] = points[ index ];
		index = parents[ index ];
	}
	path = [];
	for ( i = reverse.size - 1; i >= 0; i-- )
	{
		point = reverse[ i ];
		if ( !fortress_endpoint( point, budget ) )
			return [];
		if ( path.size > 0 && !fortress_trace( path[ path.size - 1 ], point, anchor, budget ) )
			return [];
		path[ path.size ] = point;
	}
	return path;
}

/* Cave routes still start at the authored entrance. Validate the complete
 * live actor path before moving: the route2 center ray crosses a corner whose
 * actual actor endpoint is solid. A query-only detour uses original map nodes,
 * a bounded multi-height directed graph and the existing4096-query budget. */
cavern_raw_nodes()
{
	if ( isDefined( level.zarena_bugger_cavern_raw_nodes ) )
		return level.zarena_bugger_cavern_raw_nodes;
	points = [];
	nodes = getAllNodes();
	if ( nodes.size > 8192 )
		return points;
	for ( i = 0; i < nodes.size; i++ )
	{
		if ( isDefined( nodes[ i ].origin ) )
			points[ points.size ] = nodes[ i ].origin;
	}
	level.zarena_bugger_cavern_raw_nodes = points;
	return points;
}

/* The cave's239-node component needs all six0/32/64/96/128/160 lifts.
 * Higher layers preserve route2's first outgoing edges; the0/32 layers cross
 * its low-ceiling passage. About1200 live lifts fit the bounded1536-point graph.
 * Keeping only the first legal height or only64..160 disconnects that route.
 * Spatial buckets restrict
 * directed edge candidates to adjacent384-unit cells; the shared4096 native
 * query budget and65536 search-step budget fail closed, never to a prefix. */
cavern_graph_key( point )
{
	return int( point[ 0 ] / 384 ) + "_" + int( point[ 1 ] / 384 ) + "_" + int( point[ 2 ] / 384 );
}

cavern_failure( reason, budget )
{
	codolprintln( "CoDOL zarena flyer: rejected cavern detour reason " + reason + " traces " + budget.traces + "/" + budget.limit + " nodes " + budget.graph_points + " steps " + budget.graph_steps + " expanded " + budget.graph_expanded + " from actual " + budget.from );
	return [];
}

cavern_box_distance( point, box )
{
	dx = max( max( box.min_x - point[ 0 ], point[ 0 ] - box.max_x ), 0 );
	dy = max( max( box.min_y - point[ 1 ], point[ 1 ] - box.max_y ), 0 );
	dz = max( max( box.min_z - point[ 2 ], point[ 2 ] - box.max_z ), 0 );
	return dx * dx + dy * dy + dz * dz;
}

cavern_heuristic( point, points, budget )
{
	nearest = 1000000000;
	first_box = -1;
	for ( number = 0; number < budget.cavern_goal_boxes.size; number++ )
	{
		budget.graph_steps++;
		if ( budget.graph_steps > 65536 )
			return 1000000000;
		box = budget.cavern_goal_boxes[ number ];
		lower = cavern_box_distance( point, box );
		if ( lower < nearest )
		{
			nearest = lower;
			first_box = number;
		}
	}
	if ( first_box < 0 )
		return 1000000000;
	nearest = 1000000000;
	// Visit the closest bounding box first, then prune only boxes whose
	// mathematical lower bound cannot improve the exact nearest goal.
	for ( pass = -1; pass < budget.cavern_goal_boxes.size; pass++ )
	{
		number = pass;
		if ( pass < 0 )
			number = first_box;
		else if ( pass == first_box )
			continue;
		budget.graph_steps++;
		if ( budget.graph_steps > 65536 )
			return 1000000000;
		box = budget.cavern_goal_boxes[ number ];
		if ( cavern_box_distance( point, box ) >= nearest )
			continue;
		for ( goal_index = 0; goal_index < box.indices.size; goal_index++ )
		{
			budget.graph_steps++;
			if ( budget.graph_steps > 65536 )
				return 1000000000;
			index = box.indices[ goal_index ];
			nearest = min( nearest, distanceSquared( point, points[ index ] ) );
		}
	}
	return sqrt( nearest );
}

cavern_heap_less( left, right, costs, heuristics )
{
	left_score = costs[ left ] + heuristics[ left ];
	right_score = costs[ right ] + heuristics[ right ];
	return left_score < right_score || ( left_score == right_score && left < right );
}

cavern_graph_path( points, anchor, budget )
{
	budget.graph_points = points.size;
	budget.graph_steps = 0;
	budget.graph_expanded = 0;
	if ( points.size < 2 || points.size > 1536 || !isDefined( budget.actor ) )
		return cavern_failure( "graph_input", budget );
	buckets = [];
	parents = [];
	costs = [];
	open = [];
	closed = [];
	heuristics = [];
	slots = [];
	goal = points.size - 1;
	multiple_goals = isDefined( budget.cavern_goals );
	budget.cavern_goal_boxes = [];
	goal_boxes = [];
	for ( i = 0; i < points.size; i++ )
	{
		key = cavern_graph_key( points[ i ] );
		if ( !isDefined( buckets[ key ] ) )
			buckets[ key ] = [];
		bucket = buckets[ key ];
		bucket[ bucket.size ] = i;
		buckets[ key ] = bucket;
		parents[ i ] = -1;
		costs[ i ] = 1000000000;
		open[ i ] = false;
		closed[ i ] = false;
		slots[ i ] = -1;
		heuristics[ i ] = distance( points[ i ], points[ goal ] );
		if ( multiple_goals )
		{
			heuristics[ i ] = -1;
			if ( budget.cavern_goals[ i ] )
			{
				if ( !isDefined( goal_boxes[ key ] ) )
				{
					box = spawnstruct();
					box.min_x = points[ i ][ 0 ];
					box.max_x = points[ i ][ 0 ];
					box.min_y = points[ i ][ 1 ];
					box.max_y = points[ i ][ 1 ];
					box.min_z = points[ i ][ 2 ];
					box.max_z = points[ i ][ 2 ];
					box.indices = [];
					goal_boxes[ key ] = box;
					budget.cavern_goal_boxes[ budget.cavern_goal_boxes.size ] = box;
				}
				box = goal_boxes[ key ];
				box.min_x = min( box.min_x, points[ i ][ 0 ] );
				box.max_x = max( box.max_x, points[ i ][ 0 ] );
				box.min_y = min( box.min_y, points[ i ][ 1 ] );
				box.max_y = max( box.max_y, points[ i ][ 1 ] );
				box.min_z = min( box.min_z, points[ i ][ 2 ] );
				box.max_z = max( box.max_z, points[ i ][ 2 ] );
				indices = box.indices;
				indices[ indices.size ] = i;
				box.indices = indices;
			}
		}
	}
	if ( multiple_goals )
		heuristics[ 0 ] = cavern_heuristic( points[ 0 ], points, budget );
	costs[ 0 ] = 0;
	open[ 0 ] = true;
	frontier = [];
	frontier[ 0 ] = 0;
	frontier_count = 1;
	slots[ 0 ] = 0;
	for ( ;; )
	{
		if ( frontier_count < 1 )
			return cavern_failure( "graph_disconnected", budget );
		current = frontier[ 0 ];
		if ( ( !multiple_goals && current == goal ) ||
		     ( multiple_goals && budget.cavern_goals[ current ] ) )
		{
			goal = current;
			break;
		}
		// A bounded decrease-key min heap avoids rescanning the full live
		// frontier for every expansion. Stable node-index ties preserve order.
		frontier_count--;
		slots[ current ] = -1;
		if ( frontier_count > 0 )
		{
			frontier[ 0 ] = frontier[ frontier_count ];
			slots[ frontier[ 0 ] ] = 0;
			slot = 0;
			for ( ;; )
			{
				budget.graph_steps++;
				if ( budget.graph_steps > 65536 )
					return cavern_failure( "search_step_budget", budget );
				child = slot * 2 + 1;
				if ( child >= frontier_count )
					break;
				if ( child + 1 < frontier_count && cavern_heap_less( frontier[ child + 1 ], frontier[ child ], costs, heuristics ) )
					child++;
				if ( !cavern_heap_less( frontier[ child ], frontier[ slot ], costs, heuristics ) )
					break;
				temporary = frontier[ slot ];
				frontier[ slot ] = frontier[ child ];
				frontier[ child ] = temporary;
				slots[ frontier[ slot ] ] = slot;
				slots[ frontier[ child ] ] = child;
				slot = child;
			}
		}
		open[ current ] = false;
		closed[ current ] = true;
		budget.graph_expanded++;
		cell_x = int( points[ current ][ 0 ] / 384 );
		cell_y = int( points[ current ][ 1 ] / 384 );
		cell_z = int( points[ current ][ 2 ] / 384 );
		for ( x = -1; x <= 1; x++ )
		{
			for ( y = -1; y <= 1; y++ )
			{
				for ( z = -1; z <= 1; z++ )
				{
					key = ( cell_x + x ) + "_" + ( cell_y + y ) + "_" + ( cell_z + z );
					if ( !isDefined( buckets[ key ] ) )
						continue;
					bucket = buckets[ key ];
					for ( neighbor = 0; neighbor < bucket.size; neighbor++ )
					{
						budget.graph_steps++;
						if ( budget.graph_steps > 65536 )
							return cavern_failure( "search_step_budget", budget );
						next = bucket[ neighbor ];
						if ( closed[ next ] || distanceSquared( points[ current ], points[ next ] ) > 147456 )
							continue;
						cost = costs[ current ] + distance( points[ current ], points[ next ] );
						if ( cost >= costs[ next ] )
							continue;
						if ( budget.traces >= budget.limit )
							return cavern_failure( "query_budget", budget );
						if ( !fortress_trace( points[ current ], points[ next ], anchor, budget ) )
							continue;
						if ( multiple_goals && heuristics[ next ] < 0 )
							heuristics[ next ] = cavern_heuristic( points[ next ], points, budget );
						if ( budget.graph_steps > 65536 )
							return cavern_failure( "search_step_budget", budget );
						parents[ next ] = current;
						costs[ next ] = cost;
						if ( !open[ next ] )
						{
							frontier[ frontier_count ] = next;
							slots[ next ] = frontier_count;
							frontier_count++;
						}
						open[ next ] = true;
						slot = slots[ next ];
						while ( slot > 0 )
						{
							budget.graph_steps++;
							if ( budget.graph_steps > 65536 )
								return cavern_failure( "search_step_budget", budget );
							parent_slot = int( ( slot - 1 ) / 2 );
							if ( !cavern_heap_less( frontier[ slot ], frontier[ parent_slot ], costs, heuristics ) )
								break;
							temporary = frontier[ slot ];
							frontier[ slot ] = frontier[ parent_slot ];
							frontier[ parent_slot ] = temporary;
							slots[ frontier[ slot ] ] = slot;
							slots[ frontier[ parent_slot ] ] = parent_slot;
							slot = parent_slot;
						}
					}
				}
			}
		}
	}
	reverse = [];
	index = goal;
	while ( index >= 0 )
	{
		if ( reverse.size >= 1536 )
			return cavern_failure( "path_capacity", budget );
		reverse[ reverse.size ] = points[ index ];
		index = parents[ index ];
	}
	path = [];
	for ( i = reverse.size - 1; i >= 0; i-- )
	{
		point = reverse[ i ];
		if ( !fortress_endpoint( point, budget ) )
			return cavern_failure( "final_endpoint_or_budget", budget );
		if ( path.size > 0 && !fortress_trace( path[ path.size - 1 ], point, anchor, budget ) )
			return cavern_failure( "final_edge_or_budget", budget );
		path[ path.size ] = point;
	}
	return path;
}

// A live player may stand beneath a ceiling that blocks the usual+160
// hover point. Keep the preferred height, then query lower same-component
// endpoints; a clear target point never waives the complete swept route.
cavern_target_point( target, component, budget )
{
	for ( lift = 160; lift >= 0; lift = lift - 32 )
	{
		point = target.origin + ( 0, 0, lift );
		if ( codol_navcomponent( point ) == component && fortress_endpoint( point, budget ) )
			return point;
	}
	return undefined;
}

cavern_detour( target, budget )
{
	if ( level.gameEnded || level.zarena_region != "cavern" || !isAlive( self ) ||
	     !isDefined( target ) || !isAlive( target ) ||
	     ( isDefined( target.laststand ) && target.laststand ) )
		return [];
	// Failed searches may retry after a live obstacle moves, at most once a
	// second. Cache only this retry time, never a collision result or path.
	if ( isDefined( self.zarena_bugger_cavern_replan_at ) && getTime() < self.zarena_bugger_cavern_replan_at )
		return [];
	self.zarena_bugger_cavern_replan_at = getTime() + 1000;
	if ( !isDefined( budget ) )
	{
		budget = spawnstruct();
		budget.traces = 0;
		budget.limit = 4096;
		budget.actor = self;
	}
	from = self.origin;
	budget.from = from;
	budget.graph_points = 0;
	budget.graph_steps = 0;
	budget.graph_expanded = 0;
	component = codol_navcomponent( target.origin );
	if ( component < 0 || codol_navcomponent( from ) != component )
		return cavern_failure( "component", budget );
	if ( !fortress_endpoint( from, budget ) )
		return cavern_failure( "start_endpoint_or_budget", budget );
	end = cavern_target_point( target, component, budget );
	if ( isDefined( end ) && fortress_trace( from, end, target, budget ) )
	{
		direct = [];
		direct[ 0 ] = from;
		direct[ 1 ] = end;
		return direct;
	}
	points = [];
	points[ 0 ] = from;
	raw = cavern_raw_nodes();
	for ( number = 0; number < raw.size; number++ )
	{
		base = raw[ number ];
		if ( codol_navcomponent( base ) != component )
			continue;
		ground = fortress_floor( base, budget );
		if ( !isDefined( ground ) || codol_navcomponent( ground ) != component )
			continue;
		for ( lift = 0; lift <= 160; lift = lift + 32 )
		{
			point = ground + ( 0, 0, lift );
			if ( !fortress_endpoint( point, budget ) || codol_navcomponent( point ) != component )
				continue;
			if ( points.size >= 1535 )
			{
				budget.graph_points = points.size;
				return cavern_failure( "node_capacity", budget );
			}
			points[ points.size ] = point;
		}
		if ( budget.traces >= budget.limit )
		{
			budget.graph_points = points.size;
			return cavern_failure( "query_budget_collect", budget );
		}
	}
	if ( isDefined( end ) )
		points[ points.size ] = end;
	// A low ceiling or the player's own hull may block every point directly
	// above them. Any live map lift in the original firing band with a clear
	// eye ray is a real engagement endpoint, never a virtual graph edge.
	budget.cavern_goals = [];
	budget.cavern_goal_range = sqrt( level.zarena_bugger_fire_range_sq );
	goal_count = 0;
	for ( i = 0; i < points.size; i++ )
	{
		budget.cavern_goals[ i ] = false;
		if ( distanceSquared( points[ i ], target.origin ) > level.zarena_bugger_fire_range_sq )
			continue;
		if ( budget.traces >= budget.limit )
			return cavern_failure( "query_budget_goals", budget );
		if ( !fortress_ascent( points[ i ] + ( 0, 0, 40 ), target.origin + ( 0, 0, 40 ), target, budget ) )
			continue;
		budget.cavern_goals[ i ] = true;
		goal_count++;
	}
	budget.graph_points = points.size;
	if ( goal_count < 1 )
		return cavern_failure( "no_live_engagement_endpoint", budget );
	path = cavern_graph_path( points, target, budget );
	if ( path.size < 2 )
		return [];
	if ( distanceSquared( path[ 0 ], from ) > 0 || distanceSquared( self.origin, from ) > 0 )
		return cavern_failure( "actual_start_changed", budget );
	codolprintln( "CoDOL zarena flyer: verified cavern detour " + path.size + " points with " + budget.traces + " script traces nodes " + budget.graph_points + " steps " + budget.graph_steps + " expanded " + budget.graph_expanded + " goals " + goal_count + " from actual " + from );
	return path;
}

cavern_entry_path( points, target )
{
	if ( points.size < 2 || level.gameEnded || level.zarena_region != "cavern" || !isAlive( self ) ||
	     !isDefined( target ) || !isAlive( target ) ||
	     ( isDefined( target.laststand ) && target.laststand ) )
		return [];
	component = codol_navcomponent( target.origin );
	if ( component < 0 || codol_navcomponent( self.origin ) != component )
		return [];
	budget = spawnstruct();
	budget.traces = 0;
	budget.limit = 4096;
	budget.actor = self;
	path = [];
	path[ 0 ] = self.origin;
	valid = fortress_endpoint( self.origin, budget );
	for ( i = 1; i < points.size && valid; i++ )
	{
		if ( !fortress_endpoint( points[ i ], budget ) ||
		     !fortress_trace( path[ path.size - 1 ], points[ i ], target, budget ) )
		{
			valid = false;
			break;
		}
		path[ path.size ] = points[ i ];
	}
	if ( valid )
		return path;
	return self cavern_detour( target, budget );
}

/* Create the visible creature and LINK it to the actor.
 *
 * enableLinkTo() is NOT called: MEASURED, spawn("script_model") already has
 * that state set, and calling it raises "entity already has linkTo enabled"
 * as a script runtime error. That error aborted spawn_visual() partway, which
 * left self.zarena_bugger_visual unset and the visible model alive forever --
 * the corpse-with-animation report. linkTo() alone is what the other arena
 * props do (see _zombiemode_weapon_cymbal_monkey.gsc:110, which links a
 * spawned model straight to its parent).
 *
 * WHY LINK AND NOT A TELEPORT LOOP. Teleporting the prop every 0.05 s made the
 * client interpolate between snapshots, so the visible mesh lagged the hitbox
 * -- the ghosting seen in game. A link is resolved by the engine every frame
 * from the actor's interpolated origin, so there is nothing to lag. */
/* Create the visible creature.
 *
 * DO NOT linkTo THE ACTOR. MEASURED: linking the prop to the hidden brain
 * actor made the client's snapshot builder reject every frame once the bat was
 * alive -- "captured player links rejected ... no native frame for sequence
 * N", 190 rejections in one match, and the earlier runs with no link had zero.
 * The reason is visible in the same log: "entity 316 published unlinked: its
 * parent 313 is not in the snapshot". An actor that has been hide()n is not a
 * snapshot entity, so a link whose parent is absent can never resolve, and the
 * whole snapshot for that client fails.
 *
 * The prop is therefore positioned by the sync thread below. */
spawn_visual()
{
	if ( !level.zarena_bugger_ready )
		return undefined;
	prop = spawn( "script_model", self.origin );
	if ( !isDefined( prop ) )
		return undefined;
	prop setModel( "c_zom_parasite" );
	prop notSolid();
	prop.angles = self.angles;
	/* MEASURED WORKING CONFIGURATION (14:16 run, 420-range build): the prop
	 * plays its own pose by NAME with this file declaring generic_human. That
	 * run logged "captured ent 316 clip zom_parasite_spawner_idle ncs 1054
	 * tree 12 bones 122" and had zero "cannot play animation" warnings.
	 *
	 * Do NOT switch this file to #using_animtree("zombie_bugger") with a
	 * %token here: that reverted the working behaviour. */
	prop scriptModelPlayAnim( "zom_parasite_spawner_idle" );
	self.zarena_bugger_visual = prop;
	return prop;
}

sync_visual()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	prop = self.zarena_bugger_visual;
	/* WHY 0.01 AND NOT A COARSE WAIT. The prop is the only thing the player
	 * sees (the actor is hidden), so it must track the actor as tightly as the
	 * script VM allows. 0.01 is below the server frame time, which makes this
	 * run once per frame -- the tightest cadence available from script.
	 *
	 * This copies the actor's CURRENT origin, and the actor itself only moves
	 * on its own 0.05 s cadence, so between those samples the prop holds a
	 * fixed position. That is fine now that the wire carries an interpolating
	 * trajectory (see CODOL_OverlayEngineTrajectories): the client slides the
	 * prop between the two published origins instead of snapping to each one,
	 * so the prop's own sampling rate no longer shows up as stutter. */
	for ( ;; )
	{
		if ( level.gameEnded || !isDefined( self ) || !isAlive( self ) )
			return;
		if ( !isDefined( prop ) )
			return;
		prop.origin = self.origin;
		prop.angles = self.angles;
		wait 0.01;
	}
}

/* Remove the visible creature. Called from death() and from the wave-cleanup
 * path so a retirement can never leave the model standing. */
destroy_visual()
{
	prop = self.zarena_bugger_visual;
	self.zarena_bugger_visual = undefined;
	if ( !isDefined( prop ) )
		return;
	prop delete();
}

/* THE PROP GUARD. Runs on LEVEL and owns nothing but a reference, so no
 * per-actor animscript event can kill it.
 *
 * MEASURED 2026-11-24: CODOL_ActorSwitchScript notifies "killanimscript" on
 * every animscript replacement, and death() itself ends on that event. A hit
 * that arrives during the death tail therefore aborted death() *before* its
 * cleanup, leaving the prop standing -- the "killed it and the corpse is still
 * there, still flapping" report. watch_enemy_death() covers the "death" notify
 * once, but it can only run after the notify exists, so a prop whose owner
 * vanished any other way (wave retirement, game end, script error) survived.
 *
 * This polls the owner instead. TWO PHASES:
 *   1. While the actor lives, it only watches.
 *   2. Once the actor is dead it WAITS for death() to do its own cleanup --
 *      death() reads the prop's position to place the burst, so deleting first
 *      would move the explosion to the invisible actor's origin. Only if the
 *      prop is still standing after that window does this force the delete,
 *      which is the "death() was aborted midway" case.
 * It also clears the owner's field, so no other caller can double delete(). */
visual_guard( owner )
{
	for ( ;; )
	{
		if ( level.gameEnded || !isDefined( owner ) )
			break;
		if ( !isAlive( owner ) )
			break;
		if ( !isDefined( owner.zarena_bugger_visual ) )
			return;
		wait 0.1;
	}
	/* Let death() run first: it owns the burst position and the sound. It
	 * clears the field itself when it succeeds, so a normal death normally
	 * leaves nothing here. */
	tries = 0;
	while ( isDefined( owner ) && isDefined( owner.zarena_bugger_visual ) && tries < 12 )
	{
		wait 0.1;
		tries = tries + 1;
	}
	if ( !isDefined( owner ) )
		return;
	prop = owner.zarena_bugger_visual;
	owner.zarena_bugger_visual = undefined;
	if ( isDefined( prop ) )
	{
		prop delete();
		codolprintln( "CoDOL zarena flyer: death() left the visual behind; guard removed it" );
	}
}

fly( points )
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	/* The actor keeps its humanoid model so the client never pairs the
	 * quadruped with generic_human; it is hidden and the linked prop carries
	 * the silhouette. */
	prop = spawn_visual();
	self hide();
	/* STOP THE NATIVE GROUND AI. MEASURED from a live run: with the ordinary
	 * actor flags the native frame kept selecting dog_move and publishing a
	 * ground goal ("goal set x1 (-8582 -123 107)"), so the creature was WALKING
	 * to the player while this thread also teleported it.
	 *
	 * ignoreall is what the wraith uses for the same reason
	 * (zarena_wraith.gsc:58): it clears the threat so the native locomotion
	 * stops issuing goals, and this thread owns the position instead.
	 * meleeAttackDist 0 removes the swing range as well, so contact never
	 * resolves to the humanoid melee animation. */
	self.ignoreall = true;
	self.meleeAttackDist = 0;
	self.pathEnemyFightDist = 0;
	self.stopAnimDistSq = 0;
	self.disableArrivals = true;
	self.disableExits = true;

	/* THE SCRIPT OWNS FLIGHT. flight_leg(), glide_to_range() and retreat_from()
	 * sweep the actor's live hull and destination before each teleport. The old
	 * nogravity+noclip pair selected native scriptAnimMode 5; the native frame
	 * still applied animation root motion in that mode, outside those checked
	 * steps. Live logs showed the hidden actor drift into a solid and every
	 * subsequent cavern replan fail its start-hull check before searching.
	 *
	 * nophysics maps to native mode 8: ActorAdvanceGoalAnimation clears velocity
	 * and returns before applying root motion or physics. The hidden brain stays
	 * at the checked script position while its separate visual prop is animated.
	 * Keep the mode on an independent thread because a native animscript switch
	 * resets the override; death and game-end still own thread shutdown. */
	self animmode( "nophysics" );
	self thread keep_scripted_flight_mode();
	if ( isDefined( prop ) )
	{
		self thread sync_visual();
		level thread visual_guard( self );
	}
	if ( soundExists( "zmb_bugger_fly_lp" ) )
		self playLoopSound( "zmb_bugger_fly_lp" );
	entrance = points;
	if ( isDefined( self.zarena_bugger_admitted_entry ) )
	{
		entrance = self.zarena_bugger_admitted_entry;
		self.zarena_bugger_admitted_entry = undefined;
	}
	else if ( level.zarena_region == "cavern" )
	{
		anchor = maps\mp\gametypes\_zarena_pve::closest_player( self.origin );
		entrance = self cavern_entry_path( points, anchor );
	}
	for ( i = 1; i < entrance.size; i++ )
	{
		if ( !self flight_leg( entrance[ i ] ) )
			break;
	}
	for ( ;; )
	{
		if ( level.gameEnded || !isAlive( self ) )
			return;
		target = maps\mp\gametypes\_zarena_pve::closest_player( self.origin );
		if ( isDefined( target ) && !target.laststand )
		{
			dist = distanceSquared( self.origin, target.origin );
			/* ATTACK ONLY INSIDE RANGE. Without the band the creature fired at
			 * any distance the sight trace allowed, which is why it engaged
			 * from far away. Inside it fires; outside it closes on the player;
			 * inside the minimum it backs off, so the fight stays ranged. */
			if ( dist <= level.zarena_bugger_fire_range_sq )
			{
				if ( dist < level.zarena_bugger_min_range_sq )
					self retreat_from( target );
				if ( self canSee( target ) )
				{
					/* THE DEATH RACE. MEASURED: the "killed it but it kept
					 * casting" report came from this arm. The actor can die
					 * while this thread sits in the 1.5 s wait below; the
					 * "death" event ends fly(), but a shot already in flight
					 * through fire() still launched, and health reaching 0
					 * does not stop the wait from resuming. Re-testing right
					 * before the launch is what actually closes it, and the
					 * same test at the top of the loop covers the wake-up. */
					if ( isAlive( self ) )
						self fire( target );
					wait 1.5;
					continue;
				}
			}
			else
			{
				self glide_to_range( target );
				continue;
			}
		}
		i = 1 + ( i % ( points.size - 1 ) );
		self flight_leg( points[ i ] );
		wait 0.1;
	}
}

/* Reassert script-owned flight mode after a native animscript replacement.
 * CODOL_ActorSwitchScript clears scriptAnimMode on replacement. This actor
 * thread deliberately does not end on "killanimscript"; death and game-end
 * still end it through the explicit lifetime signals below. Native movement
 * stays disabled while the hull-checked flight functions own every position
 * change. */
keep_scripted_flight_mode()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		if ( level.gameEnded || !isAlive( self ) )
			return;
		self animmode( "nophysics" );
		wait 0.1;
	}
}

/* Fly toward the player and stop as soon as the creature is inside firing range.
 *
 * TIME-BASED STEPS, NOT FIXED ONES. MEASURED 2026-11-24 (second stutter pass):
 * a fixed "12 units then wait 0.05" ties the distance to the frame COUNT, not to
 * elapsed time. wait 0.05 on a 20 Hz server is normally exactly one frame, but
 * any frame that overruns turns that wait into two frames -- the creature then
 * travels 12 units in 100 ms instead of 50 and the velocity visibly dips. That
 * uneven cadence is what was left after the trajectory fix (the client now
 * interpolates, but it was interpolating towards an irregularly-spaced
 * staircase).
 *
 * Integrating against getTime() keeps the SPEED constant instead: a long frame
 * yields a proportionally larger step, so the interpolated motion is a straight
 * line at a steady rate whatever the server's frame timing does. */
glide_to_range( target )
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	guard = 0;
	last = getTime();
	for ( ;; )
	{
		if ( level.gameEnded || !isAlive( self ) || !isDefined( target ) || !isAlive( target ) )
			return;
		from = self.origin;
		dest = target.origin + level.zarena_bugger_hover_offset;
		delta = dest - from;
		dist = length( delta );
		if ( dist <= 4 )
			return;
		/* Already in the band: stop gliding and let the caller fire. */
		if ( distanceSquared( self.origin, target.origin ) <= level.zarena_bugger_fire_range_sq )
			return;
		now = getTime();
		dt = ( now - last ) / 1000.0;
		last = now;
		/* First pass has no elapsed time, and a hitch can hand back an absurd
		 * one: clamp to the sane frame range so a stall cannot warp the
		 * creature across the arena. */
		if ( dt < 0.016 )
			dt = 0.016;
		if ( dt > 0.25 )
			dt = 0.25;
		step = min( dist, level.zarena_bugger_speed * dt );
		next = from + vectorNormalize( delta ) * step;
		if ( !flight_step_clear( from, next ) )
		{
			if ( level.zarena_region == "cavern" )
			{
				path = self cavern_detour( target );
				for ( leg = 1; leg < path.size; leg++ )
				{
					if ( !self flight_leg( path[ leg ] ) )
						break;
				}
			}
			// The caller immediately retries a distant target; yield when a
			// wall blocks the first step so it cannot spin within one frame.
			wait 0.05;
			return;
		}
		self teleport( next, vectorToAngles( delta ) );
		wait 0.05;
		guard = guard + 1;
		/* Safety: never spin forever if the player outruns the creature. The
		 * outer loop re-acquires the target anyway. */
		if ( guard > 600 )
			return;
	}
}

/* Back away when the player gets too close, so the fight stays ranged.
 *
 * GSC forbids assigning to one component of a vector ("vector components
 * cannot be individually changed"), which line-wise used to be
 * `away[2] = 0`. Build the flattened vector with a whole-value constructor
 * instead. The bug aborted the fly() thread mid-loop while the actor stayed
 * alive, which looked like "killed but still casting".
 *
 * The retreat is a short time-based glide, not one 48-unit teleport: a single
 * jump is exactly the hard step the glide was rewritten to avoid, and it was
 * the most visible remaining one because it fires every time the player closes
 * in. It shares the creature's speed and step logic. */
retreat_from( target )
{
	from = self.origin;
	delta = from - target.origin;
	away = ( delta[ 0 ], delta[ 1 ], 0 );
	if ( length( away ) < 1 )
		away = ( 0, 0, 1 );
	dir = vectorNormalize( away );
	want = from + dir * 48;
	last = getTime();
	/* Bounded: the retreat is one short dash, never a new patrol loop. */
	for ( guard = 0; guard < 40; guard++ )
	{
		if ( level.gameEnded || !isAlive( self ) )
			return;
		here = self.origin;
		remaining = want - here;
		if ( length( remaining ) <= 4 )
			return;
		now = getTime();
		dt = ( now - last ) / 1000.0;
		last = now;
		if ( dt < 0.016 )
			dt = 0.016;
		if ( dt > 0.25 )
			dt = 0.25;
		move = min( length( remaining ), level.zarena_bugger_speed * dt );
		next = here + vectorNormalize( remaining ) * move;
		if ( !flight_step_clear( here, next ) )
			return;
		self teleport( next, vectorToAngles( away * -1 ) );
		wait 0.05;
	}
}

/* Query only: the native method fixes hull, mask and ignored entity to self.
 * Both a full sweep and destination occupancy must pass before teleport. */
flight_step_clear( from, to )
{
	trace = self codol_actorHullTrace( from, to );
	if ( !trace[ "passed" ] )
		return false;
	trace = self codol_actorHullTrace( to, to );
	return trace[ "passed" ];
}

/* Patrol leg. Time-based for the same reason as glide_to_range(): a fixed step
 * per frame makes the speed depend on the server's frame timing. */
flight_leg( destination )
{
	last = getTime();
	for ( step = 0; step < 320; step++ )
	{
		start = self.origin;
		delta = destination - start;
		dist = length( delta );
		if ( dist <= 4 )
			return true;
		now = getTime();
		dt = ( now - last ) / 1000.0;
		last = now;
		if ( dt < 0.016 )
			dt = 0.016;
		if ( dt > 0.25 )
			dt = 0.25;
		move = min( dist, level.zarena_bugger_speed * dt );
		next = start + vectorNormalize( delta ) * move;
		if ( !flight_step_clear( start, next ) )
			return false;
		self teleport( next, vectorToAngles( delta ) );
		wait 0.05;
	}
	return false;
}

/* Launch one guided bug. The launch point is taken at fire time from the LIVE
 * actor origin, which is what keeps the projectile attached to the creature
 * instead of being dropped at a stale position. (The dog's breath fire reads a
 * model tag the same way -- zm_dog.gsc uses getTagOrigin("tag_breath_fx").) */
fire( target )
{
	if ( !isDefined( target ) || level.gameEnded )
		return;
	/* THE DEAD DO NOT SHOOT. MEASURED: "after it died it kept using its skill"
	 * was a missile that left after the killing hit. fly() tests liveness before
	 * calling this, but the actor can reach 0 health inside that same frame --
	 * between the caller's test and this launch -- so the launch itself has to
	 * be gated. A corpse (or a body mid-death-animation) must never fire. */
	if ( !isAlive( self ) || self.health <= 0 )
		return;
	self teleport( self.origin, vectorToAngles( target.origin - self.origin ) );
	start = self.origin;
	if ( isDefined( self.zarena_bugger_visual ) && isDefined( self.zarena_bugger_visual.origin ) )
		start = self.zarena_bugger_visual.origin;
	start = start + ( 0, 0, 24 );
	if ( self codol_zarenaBuggerMissile( start, target.origin + ( 0, 0, 40 ), target ) )
	{
		if ( soundExists( "zmb_bugger_fire" ) )
			self playSound( "zmb_bugger_fire" );
		codolprintln( "CoDOL zarena: island flyer launched missile" );
	}
}

/* DEATH: the creature bursts and DISAPPEARS. zmb_bugger_exp is its own alias
 * (a two-variant random of explosion samples) and maps/za_island/fx_bug_explode
 * is the effect named for it.
 *
 * The visible prop MUST be deleted here. Native death turns the actor into a
 * corpse and ends this thread, so nothing else would ever remove the linked
 * model -- that is exactly the "corpse still standing with its animation
 * playing" report.
 *
 * KILL THE PROP BEFORE THE WAIT, not after. MEASURED 2026-11-24: the native
 * corpse path only runs once this thread has ENDED (CODOL_ActorRunFrame turns
 * the actor into ET_ACTOR_CORPSE when the death script's thread is dead), so
 * the 0.35 s tail here keeps a live, animating, hit-testable body in the world.
 * Everything the player sees on a dead flyer is the PROP, so deleting it first
 * makes the kill read instantly while the invisible actor finishes its tail. */
death()
{
	self endon( "killanimscript" );
	self.safeToChangeScript = false;
	self stopLoopSound();
	/* THE INVISIBLE CORPSE, RE-HIDDEN FIRST. MEASURED 2026-11-24: this actor is
	 * the hidden half of a two-entity creature, so when the native death path
	 * finishes it turns THIS actor into ET_ACTOR_CORPSE and the snapshot
	 * publishes it with its model (codol_engine_state.c:2569 copies
	 * s.index=model and the attach words). This normal death path keeps the
	 * actor for the native corpse lifecycle; without hide(), the body would
	 * stay. Re-hiding is what the original build did: zombie_death.gsc's own
	 * history note says the early hide() made a killed bat "just vanish",
	 * which is the desired look for a creature that bursts in mid-air.
	 *
	 * hide() sets SVF_NOCLIENT, and sv_snapshot.c:1416 skips any entity that
	 * carries it, so the corpse stops being sent at all: no standing invisible
	 * body to walk into, no corpse slot held. ActorBecomeCorpse does not reset
	 * r.svFlags, so the flag survives the type change. The actor itself is
	 * recycled by the corpse ring as new actors spawn.
	 *
	 * Done before anything that can be interrupted: a hit during the death tail
	 * notifies killanimscript, and everything below is allowed to be cut short
	 * -- the invisibility must not be. */
	self hide();
	origin = self.origin;
	if ( isDefined( self.zarena_bugger_visual ) && isDefined( self.zarena_bugger_visual.origin ) )
		origin = self.zarena_bugger_visual.origin;
	self destroy_visual();
	/* Own the burst on a carrier so it cannot outlive the creature. A bare
	 * playFX leaves an unowned instance behind; the carrier is explicitly
	 * stopped and deleted. The thread runs on LEVEL, not self: death() ends on
	 * killanimscript, and a self-owned thread would be killed mid-effect,
	 * leaking the carrier. */
	if ( isDefined( level.zarena_bugger_exp_fx ) && level.zarena_bugger_exp_fx > 0 )
		level thread burst_fx( origin );
	if ( soundExists( "zmb_bugger_exp" ) )
		playSoundAtPosition( "zmb_bugger_exp", origin );
	else
		codolprintln( "CoDOL zarena: zmb_bugger_exp alias is not present in this zone" );
	wait( 0.35 );
}

/* A bounded burst: play on a tag_origin carrier, stop it, delete the carrier. */
burst_fx( origin )
{
	carrier = spawn( "script_model", origin );
	if ( !isDefined( carrier ) )
		return;
	carrier setModel( "tag_origin" );
	carrier notSolid();
	wait 0.05;
	playFxOnTag( level.zarena_bugger_exp_fx, carrier, "tag_origin" );
	wait 1.0;
	stopFxOnTag( level.zarena_bugger_exp_fx, carrier, "tag_origin" );
	wait 0.05;
	carrier delete();
}

/* HIT REACTION. No island tree declares a flinch clip for this creature, so the
 * reaction is the measured glow flash on the visible body.
 *
 * CARRIER + stopFxOnTag, not a bare playFX. A bare playFX per hit leaves an
 * effect instance with no owner: if the effect has any looping component it
 * stays in the world forever, which is the floating glow left behind after the
 * creature moved on. zm_dog.gsc:60-98 is the same pattern for the dog's breath
 * -- spawn a tag_origin carrier, play on the tag, move the carrier, then stop
 * on the tag and delete the carrier. */
pain()
{
	if ( level.gameEnded || !isAlive( self ) )
		return;
	if ( isDefined( self.zarena_bugger_pain_until ) && getTime() < self.zarena_bugger_pain_until )
		return;
	if ( !isDefined( level.zarena_bugger_glow_fx ) || level.zarena_bugger_glow_fx <= 0 )
		return;
	/* One flash per window; a second hit inside it is ignored rather than
	 * stacking another carrier. */
	self.zarena_bugger_pain_until = getTime() + 600;
	level thread glow_flash( self );
}

/* Runs on LEVEL and takes the creature as an argument, so a death or script
 * kill during the 0.35 s window cannot abort it between playFxOnTag and
 * carrier delete() -- that would leak the carrier and leave the glow behind. */
glow_flash( owner )
{
	origin = ( 0, 0, 0 );
	if ( isDefined( owner ) )
		origin = owner.origin;
	if ( isDefined( owner ) && isDefined( owner.zarena_bugger_visual ) &&
	     isDefined( owner.zarena_bugger_visual.origin ) )
		origin = owner.zarena_bugger_visual.origin;
	carrier = spawn( "script_model", origin );
	if ( !isDefined( carrier ) )
		return;
	carrier setModel( "tag_origin" );
	carrier notSolid();
	/* Let the carrier reach the client before its tagged event, as the dog's
	 * breath effect does. */
	wait 0.05;
	playFxOnTag( level.zarena_bugger_glow_fx, carrier, "tag_origin" );
	wait 0.25;
	stopFxOnTag( level.zarena_bugger_glow_fx, carrier, "tag_origin" );
	wait 0.05;
	carrier delete();
}
