// Clean-room ZM window barricades, repair, and zombie entrance handling.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_barricades()
{
	level.zm_barriers = [];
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
	}
	// Retail 3.19 exterior_goal structs sit outside the window facing inward toward the clip brush.
	bar.inward = zm_barrier_inward( bar );
	bar.attack_origin = zm_safe_ground( bar.origin );
	bar.inside_point = zm_safe_ground( bar.origin + bar.inward * 80 );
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
	chunk show();
	chunk solid();
	chunk.zm_destroyed = false;
	if ( self.intact >= self.chunks.size && isDefined( self.clip ) )
	{
		self.clip disconnectpaths();
		self.clip.paths_open = false;
	}
	cap = int( zm_get_var( "rebuild_barrier_cap_per_round", 500 ) );
	if ( !isDefined( player.zm_barrier_reward ) )
	{
		player.zm_barrier_reward = 0;
	}
	if ( player.zm_barrier_reward < cap )
	{
		reward = 10;
		if ( cap - player.zm_barrier_reward < reward )
		{
			reward = cap - player.zm_barrier_reward;
		}
		player.zm_barrier_reward = player.zm_barrier_reward + reward;
		player maps\mp\gametypes\_zm_score::add_energy( reward );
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
	chunk notSolid();
	chunk hide();
	if ( barrier.intact <= 0 && isDefined( barrier.clip ) )
	{
		barrier.clip connectpaths();
		barrier.clip.paths_open = true;
	}
	return true;
}

release_to_hunt()
{
	self.goalradius = 32;
	self.ignoreall = false;
	self.ignoreme = false;
	self.safetochangescript = true;
	p = zm_get_closest_player( self.origin );
	if ( isDefined( p ) )
	{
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

zombie_player_within( distSq )
{
	near = zm_get_closest_player( self.origin );
	return isDefined( near ) && distanceSquared( self.origin, near.origin ) <= distSq;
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

zombie_walk_to_barrier( barrier )
{
	self.zm_walk_failed = false;
	self.goalradius = 24;
	self setGoalPos( barrier.attack_origin );
	start = getTime();
	bestDist = distance( self.origin, barrier.attack_origin );
	lastProgress = start;
	while ( isDefined( self ) && isAlive( self ) && distanceSquared( self.origin, barrier.attack_origin ) > 3136 )
	{
		now = getTime();
		curDist = distance( self.origin, barrier.attack_origin );
		if ( curDist < bestDist - 24 )
		{
			bestDist = curDist;
			lastProgress = now;
		}
		if ( now - lastProgress >= 12000 || now - start >= 60000 )
		{
			self.zm_walk_failed = true;
			return false;
		}
		wait( 0.25 );
	}
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return false;
	}
	if ( distanceSquared( self.origin, barrier.attack_origin ) > 3136 )
	{
		self.zm_walk_failed = true;
		return false;
	}
	return true;
}

zombie_tear_barrier( barrier )
{
	while ( barrier.intact > 0 )
	{
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return false;
		}
		if ( distanceSquared( self.origin, barrier.attack_origin ) > 4900 )
		{
			return false;
		}
		self maps\mp\animscripts\zombie_shared::zombie_play_tear_anim( barrier.origin );
		wait( 0.35 );
		if ( !isDefined( self ) || !isAlive( self ) || barrier.intact <= 0 )
		{
			break;
		}
		zm_tear_one( barrier );
		wait( 0.55 );
	}
	return isDefined( self ) && isAlive( self );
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
	reached = false;
	if ( barrier.intact > 0 )
	{
		reached = self zombie_walk_to_barrier( barrier );
		if ( !reached )
		{
			self zombie_handle_enter_abort();
			return;
		}
		if ( !self zombie_tear_barrier( barrier ) )
		{
			self zombie_handle_enter_abort();
			return;
		}
	}
	else
	{
		reached = self zombie_walk_to_barrier( barrier );
		if ( !reached )
		{
			self zombie_handle_enter_abort();
			return;
		}
	}
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return;
	}
	if ( distanceSquared( self.origin, barrier.attack_origin ) <= 3136 )
	{
		dest = zm_safe_ground( barrier.inside_point + ( 0, 0, 16 ) );
		if ( zm_point_clear_for_zombie( self, dest ) )
		{
			self forceTeleport( dest, ( 0, self.angles[ 1 ], 0 ) );
		}
	}
	self release_to_hunt();
}

zombie_handle_enter_abort()
{
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return;
	}
	if ( isDefined( self.zm_walk_failed ) && self.zm_walk_failed )
	{
		self.ignoreall = false;
		self maps\mp\gametypes\_zm_spawner::zm_recycle_zombie();
		return;
	}
	self release_to_hunt();
}
