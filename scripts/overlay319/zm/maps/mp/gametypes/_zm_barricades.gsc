// Clean-room ZM window barricades using engine animScripted + negotiation traversal.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;
#using_animtree( "generic_human" );

init_barricades()
{
	level.zm_barriers = [];
	level.zm_woodhit_fx = loadFx( "impacts/fx_large_woodhit" );
	goals = common_scripts\utility::getstructarray( "exterior_goal", "targetname" );
	if ( !isDefined( goals ) )
	{
		return;
	}
	for ( i = 0; i < goals.size; i++ )
	{
		bar = zm_build_barrier( goals[ i ] );
		if ( isDefined( bar ) )
		{
			level.zm_barriers[ level.zm_barriers.size ] = bar;
			bar thread barricade_repair_think();
		}
	}
	zm_log( "barricades initialized: " + level.zm_barriers.size );
}

zm_barrier_inward( bar )
{
	inward = anglesToForward( bar.angles );
	inward = ( inward[ 0 ], inward[ 1 ], 0 );
	if ( isDefined( bar.clip ) )
	{
		delta = ( bar.clip.origin[ 0 ] - bar.origin[ 0 ], bar.clip.origin[ 1 ] - bar.origin[ 1 ], 0 );
		if ( lengthSquared( delta ) > 4 )
		{
			return vectorNormalize( delta );
		}
	}
	if ( lengthSquared( inward ) > 0.001 )
	{
		return vectorNormalize( inward );
	}
	return ( 1, 0, 0 );
}

zm_barrier_attack_center( bar )
{
	refOrigin = undefined;
	if ( isDefined( bar.clip ) )
	{
		refOrigin = bar.clip.origin;
	}
	else if ( bar.chunks.size > 0 )
	{
		refOrigin = bar.chunks[ 0 ].origin;
	}
	if ( !isDefined( refOrigin ) )
	{
		return bar.origin;
	}
	delta = ( refOrigin[ 0 ] - bar.origin[ 0 ], refOrigin[ 1 ] - bar.origin[ 1 ], 0 );
	shift = length( delta ) - 32;
	if ( shift < 0 )
	{
		shift = 0;
	}
	if ( shift > 24 )
	{
		shift = 24;
	}
	return bar.origin + bar.inward * shift;
}

zm_build_barrier_spots( bar )
{
	center = zm_barrier_attack_center( bar );
	right = ( bar.inward[ 1 ], 0 - bar.inward[ 0 ], 0 );
	bar.attack_origin = zm_safe_ground( center );
	bar.attack_spots = [];
	bar.attack_spots[ 0 ] = bar.attack_origin;
	bar.attack_spots[ 1 ] = zm_safe_ground( center - right * 22 );
	bar.attack_spots[ 2 ] = zm_safe_ground( center + right * 22 );
	bar.attack_spots_taken = [];
	bar.attack_spots_taken[ 0 ] = false;
	bar.attack_spots_taken[ 1 ] = false;
	bar.attack_spots_taken[ 2 ] = false;
	bar.attack_spot_sides = [];
	bar.attack_spot_sides[ 0 ] = "m";
	bar.attack_spot_sides[ 1 ] = "l";
	bar.attack_spot_sides[ 2 ] = "r";
	bar.face_angles = vectorToAngles( bar.inward );
}

zm_build_barrier( goal )
{
	if ( !isDefined( goal.target ) || goal.target == "" )
	{
		return undefined;
	}
	chunks = getEntArray( goal.target, "targetname" );
	if ( chunks.size < 1 )
	{
		return undefined;
	}
	bar = spawnStruct();
	bar.origin = goal.origin;
	bar.angles = ( 0, 0, 0 );
	if ( isDefined( goal.angles ) )
	{
		bar.angles = goal.angles;
	}
	bar.chunks = [];
	bar.clip = undefined;
	bar.intact = 0;
	for ( c = 0; c < chunks.size; c++ )
	{
		chunk = chunks[ c ];
		if ( isDefined( chunk.script_noteworthy ) && chunk.script_noteworthy == "clip" )
		{
			bar.clip = chunk;
			continue;
		}
		if ( isDefined( chunk.script_noteworthy ) && chunk.script_noteworthy == "c4_point" )
		{
			continue;
		}
		if ( isDefined( chunk.classname ) && chunk.classname == "script_origin" )
		{
			continue;
		}
		chunk.zm_orig_origin = chunk.origin;
		chunk.zm_orig_angles = chunk.angles;
		chunk.zm_destroyed = false;
		chunk show();
		chunk solid();
		bar.chunks[ bar.chunks.size ] = chunk;
		bar.intact = bar.intact + 1;
	}
	if ( bar.chunks.size < 1 )
	{
		return undefined;
	}
	if ( isDefined( bar.clip ) )
	{
		bar.clip disconnectpaths();
		bar.clip.paths_open = false;
	}
	bar.inward = zm_barrier_inward( bar );
	bar.inside_point = zm_safe_ground( bar.origin + bar.inward * 80 );
	zm_build_barrier_spots( bar );
	return bar;
}

zm_closest_barrier( origin )
{
	if ( !isDefined( level.zm_barriers ) || level.zm_barriers.size < 1 )
	{
		return undefined;
	}
	best = undefined;
	bestDist = 999999999;
	for ( i = 0; i < level.zm_barriers.size; i++ )
	{
		bar = level.zm_barriers[ i ];
		d = distanceSquared( origin, bar.origin );
		if ( d < bestDist )
		{
			bestDist = d;
			best = bar;
		}
	}
	return best;
}

barricade_repair_think()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		wait( 0.4 );
		if ( self.intact >= self.chunks.size )
		{
			continue;
		}
		players = zm_get_valid_players();
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( distanceSquared( p.origin, self.origin ) > 12100 )
			{
				continue;
			}
			if ( !p useButtonPressed() )
			{
				continue;
			}
			self zm_repair_one( p );
			wait( 0.75 );
			break;
		}
	}
}

zm_repair_one( player )
{
	if ( self.intact >= self.chunks.size )
	{
		return;
	}
	idx = self.intact;
	chunk = self.chunks[ idx ];
	self.intact = idx + 1;
	chunk.zm_destroyed = false;
	chunk show();
	chunk solid();
	if ( isDefined( chunk.zm_orig_origin ) )
	{
		chunk moveTo( chunk.zm_orig_origin, 0.25, 0.05, 0.05 );
		chunk rotateTo( chunk.zm_orig_angles, 0.25, 0.05, 0.05 );
	}
	if ( self.intact >= self.chunks.size && isDefined( self.clip ) )
	{
		self.clip disconnectpaths();
		self.clip.paths_open = false;
	}
	zm_reward_barrier_repair( player );
}

zm_reward_barrier_repair( player )
{
	cap = int( zm_get_var( "rebuild_barrier_cap_per_round", 500 ) );
	if ( !isDefined( player.zm_barrier_reward ) )
	{
		player.zm_barrier_reward = 0;
	}
	if ( player.zm_barrier_reward >= cap )
	{
		return;
	}
	reward = 10;
	if ( cap - player.zm_barrier_reward < reward )
	{
		reward = cap - player.zm_barrier_reward;
	}
	player.zm_barrier_reward = player.zm_barrier_reward + reward;
	player maps\mp\gametypes\_zm_score::add_energy( reward );
}

zm_animate_plank_pull( chunk, outward )
{
	if ( !isDefined( chunk ) )
	{
		return;
	}
	chunk notSolid();
	if ( isDefined( level.zm_woodhit_fx ) )
	{
		playFx( level.zm_woodhit_fx, chunk.origin );
	}
	dest = chunk.origin + outward * 36 + ( 0, 0, -24 );
	chunk moveTo( dest, 0.35, 0.05, 0.05 );
	chunk rotateTo( chunk.angles + ( 25, randomInt( 60 ) - 30, 35 ), 0.35 );
	wait( 0.35 );
	if ( isDefined( chunk ) && isDefined( chunk.zm_destroyed ) && chunk.zm_destroyed )
	{
		chunk hide();
	}
}

zm_tear_one( barrier )
{
	if ( !isDefined( barrier ) || barrier.intact <= 0 )
	{
		return false;
	}
	idx = barrier.intact - 1;
	chunk = barrier.chunks[ idx ];
	barrier.intact = idx;
	chunk.zm_destroyed = true;
	outward = ( 0 - barrier.inward[ 0 ], 0 - barrier.inward[ 1 ], 0 );
	level thread zm_animate_plank_pull( chunk, outward );
	if ( barrier.intact <= 0 && isDefined( barrier.clip ) )
	{
		barrier.clip connectpaths();
		barrier.clip.paths_open = true;
	}
	return true;
}

zm_claim_attack_spot( barrier )
{
	for ( i = 0; i < barrier.attack_spots_taken.size; i++ )
	{
		if ( !barrier.attack_spots_taken[ i ] )
		{
			barrier.attack_spots_taken[ i ] = true;
			self.zm_claimed_barrier = barrier;
			self.zm_claimed_spot = i;
			self thread zm_release_spot_on_death( barrier, i );
			return i;
		}
	}
	return 0;
}

zm_release_attack_spot()
{
	if ( isDefined( self.zm_claimed_barrier ) && isDefined( self.zm_claimed_spot ) )
	{
		self.zm_claimed_barrier.attack_spots_taken[ self.zm_claimed_spot ] = false;
	}
	self.zm_claimed_barrier = undefined;
	self.zm_claimed_spot = undefined;
}

zm_release_spot_on_death( barrier, slot )
{
	self endon( "zm_spot_released" );
	self waittill( "death" );
	if ( isDefined( barrier ) && isDefined( barrier.attack_spots_taken ) )
	{
		barrier.attack_spots_taken[ slot ] = false;
	}
}

release_to_hunt()
{
	self notify( "zm_spot_released" );
	self zm_release_attack_spot();
	self.allowpain = true;
	self.goalradius = 32;
	self.ignoreall = false;
	self.ignoreme = false;
	self.safetochangescript = true;
	p = zm_get_closest_player( self.origin );
	if ( isDefined( p ) )
	{
		self.favoriteenemy = p;
		self setGoalPos( p.origin );
	}
}

zm_resolve_spawn_target( spawnPoint )
{
	desired = spawnPoint.origin;
	if ( !isDefined( spawnPoint.target ) || spawnPoint.target == "" )
	{
		return desired;
	}
	ent = getEnt( spawnPoint.target, "targetname" );
	if ( isDefined( ent ) )
	{
		return ent.origin;
	}
	node = getNode( spawnPoint.target, "targetname" );
	if ( isDefined( node ) )
	{
		return node.origin;
	}
	st = common_scripts\utility::getstruct( spawnPoint.target, "targetname" );
	if ( isDefined( st ) )
	{
		return st.origin;
	}
	return desired;
}

zm_point_clear_for_zombie( selfEnt, pos )
{
	players = zm_get_valid_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( distanceSquared( players[ i ].origin, pos ) < 2304 )
		{
			return false;
		}
	}
	if ( isDefined( level.zm_zombies ) )
	{
		for ( i = 0; i < level.zm_zombies.size; i++ )
		{
			z = level.zm_zombies[ i ];
			if ( isDefined( z ) && isAlive( z ) && z != selfEnt && distanceSquared( z.origin, pos ) < 1296 )
			{
				return false;
			}
		}
	}
	return true;
}

zm_any_player_sees_me()
{
	players = zm_get_valid_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( distanceSquared( self.origin, players[ i ].origin ) <= 160000 )
		{
			return true;
		}
	}
	return false;
}

zombie_walk_to_spot( spot )
{
	self.zm_walk_failed = false;
	self.goalradius = 8;
	self setGoalPos( spot );
	start = getTime();
	bestDist = distance( self.origin, spot );
	lastProgress = start;
	while ( isDefined( self ) && isAlive( self ) && distanceSquared( self.origin, spot ) > 196 )
	{
		now = getTime();
		curDist = distance( self.origin, spot );
		if ( curDist < bestDist - 8 )
		{
			bestDist = curDist;
			lastProgress = now;
		}
		if ( curDist <= 24 && now - lastProgress >= 1200 )
		{
			break;
		}
		if ( ( now - lastProgress >= 18000 || now - start >= 60000 ) && !self zm_any_player_sees_me() )
		{
			self.zm_walk_failed = true;
			return false;
		}
		wait( 0.15 );
	}
	return isDefined( self ) && isAlive( self ) && distanceSquared( self.origin, spot ) <= 625;
}

zombie_pick_scripted_tear( side )
{
	if ( isDefined( self.has_legs ) && !self.has_legs )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "boardtear_crawl" );
	}
	group = "boardtear_" + side;
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( group );
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "boardtear_m" );
	}
	return clip;
}

zombie_try_window_reach_attack( barrier, spot )
{
	near = zm_get_closest_player( barrier.origin );
	if ( !isDefined( near ) || distanceSquared( near.origin, barrier.origin ) > 8464 )
	{
		return false;
	}
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "window_attack" );
	if ( !isDefined( clip ) )
	{
		return false;
	}
	self.allowpain = false;
	self animscripted( "window_attack", spot, barrier.face_angles, clip, "normal", %body, 1.0, 0.3 );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.2 )
	{
		len = 1.0;
	}
	self zombie_wait_scripted_note( "window_attack", "fire", len, near, undefined );
	return true;
}

zombie_wait_scripted_note( flag, targetNote, maxLen, meleeTarget, barrier )
{
	state = spawnStruct();
	state.hit = false;
	state.done = false;
	self thread zm_scripted_note_listener( flag, targetNote, state, meleeTarget, barrier );
	self thread zm_scripted_note_timeout( state, maxLen );
	while ( !state.done && isDefined( self ) && isAlive( self ) )
	{
		wait( 0.05 );
	}
	state notify( "stop_scripted_wait" );
	return state.hit;
}

zm_scripted_note_listener( flag, targetNote, state, meleeTarget, barrier )
{
	self endon( "death" );
	state endon( "stop_scripted_wait" );
	for ( ;; )
	{
		self waittill( flag, note );
		if ( !isDefined( note ) || note == "end" || note == "finish" )
		{
			state.done = true;
			return;
		}
		if ( note == targetNote && !state.hit )
		{
			state.hit = true;
			if ( isDefined( meleeTarget ) && isAlive( meleeTarget ) && distanceSquared( self.origin, meleeTarget.origin ) <= 6400 )
			{
				meleeTarget doDamage( 50, self.origin, self, self, 0, "MOD_MELEE", 0, "zombie_melee" );
			}
			if ( targetNote == "board" && isDefined( barrier ) && barrier.intact > 0 )
			{
				zm_tear_one( barrier );
			}
		}
	}
}

zm_scripted_note_timeout( state, maxLen )
{
	self endon( "death" );
	state endon( "stop_scripted_wait" );
	wait( maxLen );
	state.done = true;
}

zombie_tear_one_cycle( barrier, spot, side )
{
	clip = self zombie_pick_scripted_tear( side );
	if ( !isDefined( clip ) )
	{
		wait( 0.5 );
		zm_tear_one( barrier );
		return;
	}
	rate = 1.0;
	if ( isDefined( self.animplaybackrate ) )
	{
		rate = self.animplaybackrate;
	}
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.2 )
	{
		len = 1.6;
	}
	if ( rate > 0.1 )
	{
		len = len / rate;
	}
	self animscripted( "tear_anim", spot, barrier.face_angles, clip, "normal", %body, rate, 0.3 );
	hit = self zombie_wait_scripted_note( "tear_anim", "board", len + 0.1, undefined, barrier );
	if ( !hit && isDefined( self ) && isAlive( self ) && barrier.intact > 0 )
	{
		zm_tear_one( barrier );
	}
}

zombie_tear_barrier( barrier, slot )
{
	spot = barrier.attack_spots[ slot ];
	side = barrier.attack_spot_sides[ slot ];
	self.allowpain = false;
	while ( barrier.intact > 0 )
	{
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return false;
		}
		if ( distanceSquared( self.origin, spot ) > 1024 )
		{
			self stopanimscripted();
			self.allowpain = true;
			return false;
		}
		if ( randomInt( 100 ) < 35 && self zombie_try_window_reach_attack( barrier, spot ) )
		{
			continue;
		}
		self zombie_tear_one_cycle( barrier, spot, side );
	}
	if ( isDefined( self ) && isAlive( self ) )
	{
		self stopanimscripted();
		self.allowpain = true;
		return true;
	}
	return false;
}

zombie_fallback_climb_in( barrier )
{
	self endon( "death" );
	level endon( "game_ended" );
	wait( 5.5 );
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return;
	}
	if ( distanceSquared( self.origin, barrier.attack_origin ) > 3600 )
	{
		return;
	}
	dest = zm_safe_ground( barrier.inside_point + ( 0, 0, 12 ) );
	if ( !zm_point_clear_for_zombie( self, dest ) )
	{
		return;
	}
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "traverse_walk" );
	if ( isDefined( clip ) )
	{
		self.allowpain = false;
		self animscripted( "fallback_climb", barrier.attack_origin, barrier.face_angles, clip, "noclip", %body, 1.0, 0.2 );
		len = getAnimLength( clip );
		if ( !isDefined( len ) || len <= 0.2 )
		{
			len = 1.1;
		}
		wait( len * 0.85 );
		if ( isDefined( self ) && isAlive( self ) )
		{
			self stopanimscripted();
			self.allowpain = true;
		}
	}
	if ( isDefined( self ) && isAlive( self ) && distanceSquared( self.origin, barrier.inside_point ) > 2304 )
	{
		self forceTeleport( dest, ( 0, barrier.face_angles[ 1 ], 0 ) );
	}
}

zombie_enter( spawnPoint )
{
	level endon( "game_ended" );
	self endon( "death" );

	self.ignoreall = true;
	desired = zm_resolve_spawn_target( spawnPoint );
	barrier = zm_closest_barrier( desired );
	if ( !isDefined( barrier ) )
	{
		self release_to_hunt();
		return;
	}
	slot = self zm_claim_attack_spot( barrier );
	spot = barrier.attack_spots[ slot ];
	reached = self zombie_walk_to_spot( spot );
	if ( !reached )
	{
		self zombie_handle_enter_abort();
		return;
	}
	if ( barrier.intact > 0 && !self zombie_tear_barrier( barrier, slot ) )
	{
		self zombie_handle_enter_abort();
		return;
	}
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return;
	}
	self release_to_hunt();
	self thread zombie_fallback_climb_in( barrier );
}

zombie_handle_enter_abort()
{
	self notify( "zm_spot_released" );
	self zm_release_attack_spot();
	self.allowpain = true;
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return;
	}
	if ( isDefined( self.zm_walk_failed ) && self.zm_walk_failed && !self zm_any_player_sees_me() )
	{
		self.ignoreall = false;
		self maps\mp\gametypes\_zm_spawner::zm_recycle_zombie();
		return;
	}
	self release_to_hunt();
}
