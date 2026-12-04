#include maps\mp\bots\_bots_util;

// CoDOL 3.19 Hardpoint objective AI.
// Ground truth: scripts/overlay319/maps/mp/gametypes/hp.gsc
//   level.hpZone      the active zone struct: .origin, .trig, and (overlay) .owner/.contested
//   level.hpZones     every zone the map defines
// A zone that is contested or not ours is captured by standing inside it; an
// owned, uncontested zone is held from its perimeter so the team keeps the
// one-point-per-second tick.

hp_has_objectives()
{
	if ( !isDefined( level.hpZones ) )
		return false;
	return level.hpZones.size > 0;
}

bot_hp_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	if ( !hp_has_objectives() )
	{
		return;
	}

	for ( ;; )
	{
		if ( !self bot_is_remote_or_busy() )
			self hp_update();
		wait ( 1.0 + randomFloat( 0.8 ) );
	}
}

hp_update()
{
	myTeam = self bot_side();
	zone = level.hpZone;
	if ( !isDefined( myTeam ) || !isDefined( zone ) )
		return;

	owner = "neutral";
	if ( isDefined( zone.owner ) )
		owner = zone.owner;

	contested = false;
	if ( isDefined( zone.contested ) )
		contested = zone.contested;

	if ( contested || owner != myTeam )
	{
		self bot_force_goal( zone.origin, 110, "critical", 16 );
		return;
	}

	// Owned and uncontested: hold a perimeter waypoint instead of stacking on
	// the zone origin, which leaves the team exposed to one grenade.
	spots = self bot_get_waypoints_in_radius( zone.origin, 420, 110, 96 );
	if ( spots.size > 0 )
	{
		spot = self bot_pick_unclaimed_waypoint( spots, 96 );
		if ( isDefined( spot ) )
		{
			self bot_force_goal( spot, 150, "guard", 14 );
			return;
		}
	}

	self bot_force_goal( zone.origin, 220, "guard", 14 );
}
