// Clean-room ZM window barricade repair & board tracking for r1xo-server 3.19.
// Uses retail exterior_goal structs targeting chunks (script_noteworthy 1..6).
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_barricades()
{
	level.zm_barricades = [];
	goals = common_scripts\utility::getstructarray( "exterior_goal", "targetname" );
	if ( !isDefined( goals ) )
	{
		return;
	}
	for ( i = 0; i < goals.size; i++ )
	{
		g = goals[ i ];
		if ( !isDefined( g.target ) || g.target == "" )
		{
			continue;
		}
		chunks = getEntArray( g.target, "targetname" );
		if ( chunks.size == 0 )
		{
			continue;
		}
		bar = spawnStruct();
		bar.origin = g.origin;
		bar.chunks = chunks;
		bar.intact = chunks.size;
		bar.max_boards = chunks.size;
		level.zm_barricades[ level.zm_barricades.size ] = bar;
		bar thread barricade_repair_think();
	}
	zm_log( "Barricades initialized: " + level.zm_barricades.size );
}

barricade_repair_think()
{
	level endon( "game_ended" );
	cap = int( zm_get_var( "rebuild_barrier_cap_per_round", 6 ) );
	for ( ;; )
	{
		wait 0.4;
		if ( self.intact >= self.max_boards )
		{
			continue;
		}
		players = zm_get_alive_players();
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( !p useButtonPressed() || distanceSquared( p.origin, self.origin ) > 6400 )
			{
				continue;
			}
			idx = self.intact;
			self.intact = idx + 1;
			if ( isDefined( self.chunks[ idx ] ) )
			{
				self.chunks[ idx ] show();
				self.chunks[ idx ] solid();
			}
			if ( !isDefined( p.zm_rebuilt_this_round ) )
			{
				p.zm_rebuilt_this_round = 0;
			}
			if ( p.zm_rebuilt_this_round < cap )
			{
				p.zm_rebuilt_this_round = p.zm_rebuilt_this_round + 1;
				p add_points( 10 );
			}
			p iprintln( "Barrier repaired (" + self.intact + "/" + self.max_boards + ")" );
			wait 0.8;
			break;
		}
	}
}

try_tear_nearby_barricade( actorOrigin )
{
	if ( !isDefined( level.zm_barricades ) || level.zm_barricades.size == 0 )
	{
		return false;
	}
	for ( i = 0; i < level.zm_barricades.size; i++ )
	{
		bar = level.zm_barricades[ i ];
		if ( !isDefined( bar ) || bar.intact <= 0 )
		{
			continue;
		}
		if ( distanceSquared( actorOrigin, bar.origin ) > 10000 )
		{
			continue;
		}
		idx = bar.intact - 1;
		bar.intact = idx;
		if ( isDefined( bar.chunks[ idx ] ) )
		{
			bar.chunks[ idx ] hide();
			bar.chunks[ idx ] notSolid();
		}
		return true;
	}
	return false;
}

reset_round_repair_caps()
{
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ].zm_rebuilt_this_round = 0;
	}
}
