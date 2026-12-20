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
	if ( isDefined( goal.angles ) )
	{
		bar.angles = goal.angles;
	}
	else
	{
		bar.angles = ( 0, 0, 0 );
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
	bar.attack_origin = zm_safe_ground( bar.origin + anglesToForward( bar.angles ) * 48 );
	bar.inside_point = zm_safe_ground( bar.origin - anglesToForward( bar.angles ) * 72 );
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

zombie_enter( spawnPoint )
{
	level endon( "game_ended" );
	self endon( "death" );

	self.ignoreall = true;
	desired = spawnPoint.origin;
	if ( isDefined( spawnPoint.target ) && spawnPoint.target != "" )
	{
		ent = getEnt( spawnPoint.target, "targetname" );
		if ( isDefined( ent ) )
		{
			desired = ent.origin;
		}
	}
	barrier = zm_closest_barrier( desired );
	if ( !isDefined( barrier ) )
	{
		self release_to_hunt();
		return;
	}

	self.goalradius = 64;
	self setGoalPos( barrier.attack_origin );
	start = getTime();
	while ( isDefined( self ) && isAlive( self ) && distanceSquared( self.origin, barrier.attack_origin ) > 14400 && getTime() - start < 20000 )
	{
		near = zm_get_closest_player( self.origin );
		if ( isDefined( near ) && distanceSquared( self.origin, near.origin ) <= 10000 )
		{
			self release_to_hunt();
			return;
		}
		wait( 0.25 );
	}
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return;
	}

	while ( barrier.intact > 0 )
	{
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		zm_tear_one( barrier );
		wait( 0.75 );
	}

	if ( isDefined( self ) && isAlive( self ) )
	{
		self forceTeleport( barrier.inside_point, ( 0, self.angles[ 1 ], 0 ) );
		self release_to_hunt();
	}
}
