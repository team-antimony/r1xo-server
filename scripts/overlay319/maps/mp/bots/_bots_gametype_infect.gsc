#include maps\mp\bots\_bots_util;

// CoDOL 3.19 Infection / Borg objective AI.
// Ground truth: scripts/overlay319/maps/mp/gametypes/_r1xo_infect319.gsc
//   axis = infected, allies = survivors; level.inf_players tracks converted guids
//   level.inf_chosen, level.inGracePeriod, level.aliveCount
// Infected push the nearest survivor; survivors hold a perimeter around the
// group instead of scattering into a hunt they cannot win alone.

infect_has_objectives()
{
	return isDefined( level.inf_players );
}

infect_nearest_enemy()
{
	enemies = self bot_get_enemies();
	best = undefined;
	bestDist = undefined;
	for ( i = 0; i < enemies.size; i++ )
	{
		e = enemies[i];
		if ( !isDefined( e ) )
			continue;
		d = distanceSquared( self.origin, e.origin );
		if ( !isDefined( bestDist ) || d < bestDist )
		{
			bestDist = d;
			best = e;
		}
	}
	return best;
}

bot_infect_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	if ( !infect_has_objectives() )
	{
		return;
	}

	for ( ;; )
	{
		if ( !self bot_is_remote_or_busy() )
			self infect_update();
		wait ( 1.0 + randomFloat( 0.7 ) );
	}
}

infect_update()
{
	myTeam = self bot_side();
	if ( !isDefined( myTeam ) )
		return;

	if ( isDefined( level.inGracePeriod ) && level.inGracePeriod )
		return;

	target = self infect_nearest_enemy();
	if ( !isDefined( target ) )
		return;

	if ( myTeam == "axis" )
	{
		self bot_force_goal( target.origin, 56, "critical", 8 );
		return;
	}

	// Survivor: stay with the group. Native C owns the gunfight; the goal only
	// keeps the bot from wandering off and being converted alone.
	allies = self bot_get_teammates( true );
	center = (0, 0, 0);
	n = 0;
	for ( i = 0; i < allies.size; i++ )
	{
		ally = allies[i];
		if ( !isDefined( ally ) )
			continue;
		center = center + ally.origin;
		n++;
	}
	if ( n > 0 )
		center = center * ( 1.0 / n );

	if ( distanceSquared( self.origin, target.origin ) < 160000.0 )
	{
		// An infected is inside 400 units: hold the group, do not chase.
		self bot_force_goal( center, 180, "guard", 6 );
		return;
	}

	spots = self bot_get_waypoints_in_radius( center, 600, 80, 128 );
	if ( spots.size > 0 )
	{
		spot = self bot_pick_unclaimed_waypoint( spots, 96 );
		if ( isDefined( spot ) )
		{
			self bot_force_goal( spot, 160, "guard", 12 );
			return;
		}
	}

	self bot_force_goal( center, 200, "guard", 10 );
}
