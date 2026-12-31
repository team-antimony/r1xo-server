#include maps\mp\bots\_bots_util;

// CoDOL 3.19 Mugger / Collect objective AI.
// Ground truth: scripts/overlay319/maps/mp/gametypes/_r1xo_mugger319.gsc
//   level.muggerPiles   live dropped tag piles (added by the overlay copy)
//   pile.muggerCount    tags in the pile
//   level.muggerBankLimit / self.muggerTags / self mugger_bank()
// Bots collect dropped piles while under the bank limit and hunt otherwise.

mugger_has_piles()
{
	return isDefined( level.muggerPiles );
}

mugger_best_pile()
{
	best = undefined;
	bestDist = undefined;
	if ( !mugger_has_piles() )
		return undefined;

	limit = 2200.0 * 2200.0;
	for ( i = 0; i < level.muggerPiles.size; i++ )
	{
		pile = level.muggerPiles[i];
		if ( !isDefined( pile ) || !isDefined( pile.muggerCount ) )
			continue;
		d = distanceSquared( self.origin, pile.origin );
		if ( d > limit )
			continue;
		if ( !isDefined( bestDist ) || d < bestDist )
		{
			bestDist = d;
			best = pile;
		}
	}
	return best;
}

bot_mugger_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	if ( !mugger_has_piles() )
	{
		return;
	}

	for ( ;; )
	{
		if ( !self bot_is_remote_or_busy() )
			self mugger_update();
		wait ( 0.9 + randomFloat( 0.6 ) );
	}
}

mugger_update()
{
	myTeam = self bot_side();
	bankLimit = 10;
	if ( isDefined( level.muggerBankLimit ) )
		bankLimit = level.muggerBankLimit;

	tags = 0;
	if ( isDefined( self.muggerTags ) )
		tags = self.muggerTags;

	if ( tags < bankLimit )
	{
		pile = self mugger_best_pile();
		if ( isDefined( pile ) )
		{
			self bot_force_goal( pile.origin, 40, "critical", 14 );
			return;
		}
	}

	// Nothing to collect (or the bank is full): push the closest enemy.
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

	if ( isDefined( best ) && !self bot_has_tactical_goal() )
		self bot_force_goal( best.origin, 160, "tactical", 8 );
}
