#include maps\mp\bots\_bots_util;

// CoDOL 3.19 Kill Confirmed objective AI.
// Ground truth: conf.gsc keeps every live tag in level.confActiveTags
// (added by the overlay copy of conf.gsc):
//   tag.confDropTeam     team whose player died (that team denies the tag)
//   tag.confConfirmTeam  the other team (that team confirms the tag)
// Tags expire after level.confTagLifetime seconds; the overlay removes them.

conf_has_tags()
{
	return isDefined( level.confActiveTags );
}

conf_best_tag()
{
	myTeam = self bot_side();
	best = undefined;
	bestDist = undefined;
	if ( !isDefined( myTeam ) || !conf_has_tags() )
		return undefined;

	limit = 2500.0 * 2500.0;
	for ( i = 0; i < level.confActiveTags.size; i++ )
	{
		tag = level.confActiveTags[i];
		if ( !isDefined( tag ) || !isDefined( tag.confConfirmTeam ) )
			continue;
		if ( tag.confConfirmTeam != myTeam && tag.confDropTeam != myTeam )
			continue;

		d = distanceSquared( self.origin, tag.origin );
		if ( d > limit )
			continue;
		if ( !isDefined( bestDist ) || d < bestDist )
		{
			bestDist = d;
			best = tag;
		}
	}
	return best;
}

bot_conf_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	if ( !conf_has_tags() )
	{
		return;
	}

	for ( ;; )
	{
		if ( !self bot_is_remote_or_busy() )
			self conf_update();
		wait ( 1.0 + randomFloat( 0.8 ) );
	}
}

conf_update()
{
	myTeam = self bot_side();
	if ( !isDefined( myTeam ) )
		return;

	tag = self conf_best_tag();
	if ( isDefined( tag ) )
	{
		self bot_force_goal( tag.origin, 40, "critical", 12 );
		return;
	}

	// No tag in reach: push toward the closest enemy so a kill happens near a
	// teammate who can confirm it, rather than idling on a lane.
	enemies = self bot_get_enemies();
	if ( enemies.size == 0 )
		return;

	nearest = undefined;
	nearestDist = undefined;
	for ( i = 0; i < enemies.size; i++ )
	{
		e = enemies[i];
		if ( !isDefined( e ) )
			continue;
		d = distanceSquared( self.origin, e.origin );
		if ( !isDefined( nearestDist ) || d < nearestDist )
		{
			nearestDist = d;
			nearest = e;
		}
	}

	if ( isDefined( nearest ) && !self bot_has_tactical_goal() )
		self bot_force_goal( nearest.origin, 160, "tactical", 8 );
}
