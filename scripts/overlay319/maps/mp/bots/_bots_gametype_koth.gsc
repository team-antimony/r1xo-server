#include maps\mp\bots\_bots_util;

// CoDOL 3.19 Headquarters objective AI.
// Ground truth: scripts/overlay319/maps/mp/gametypes/koth.gsc
//   level.radioObject  the active HQ use object; getOwnerTeam() -> "allies"/"axis"/"neutral"
//   level.radios       every HQ trigger; each trigger.useObj.ownerTeam is its state
// A neutral/enemy HQ is captured by standing on it; an owned HQ is defended
// from its perimeter until it is destroyed.

koth_has_objectives()
{
	if ( !isDefined( level.radios ) )
		return false;
	return level.radios.size > 0;
}

koth_origin( radio )
{
	if ( !isDefined( radio ) )
		return undefined;
	if ( isDefined( radio.curOrigin ) )
		return radio.curOrigin;
	if ( isDefined( radio.trigger ) )
		return radio.trigger.origin;
	return radio.origin;
}

bot_koth_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	if ( !koth_has_objectives() )
	{
		return;
	}

	for ( ;; )
	{
		if ( !self bot_is_remote_or_busy() )
			self koth_update();
		wait ( 1.0 + randomFloat( 0.8 ) );
	}
}

koth_update()
{
	myTeam = self bot_side();
	radio = level.radioObject;
	if ( !isDefined( myTeam ) || !isDefined( radio ) )
		return;

	origin = koth_origin( radio );
	if ( !isDefined( origin ) )
		return;

	owner = radio maps\mp\gametypes\_gameobjects::getOwnerTeam();
	if ( !isDefined( owner ) )
		owner = "neutral";

	if ( owner != myTeam )
	{
		self bot_force_goal( origin, 120, "critical", 16 );
		return;
	}

	spots = self bot_get_waypoints_in_radius( origin, 380, 100, 96 );
	if ( spots.size > 0 )
	{
		spot = self bot_pick_unclaimed_waypoint( spots, 96 );
		if ( isDefined( spot ) )
		{
			self bot_force_goal( spot, 150, "guard", 14 );
			return;
		}
	}

	self bot_force_goal( origin, 200, "guard", 14 );
}
