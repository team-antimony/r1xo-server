#include maps\mp\bots\_bots_util;

// CoDOL 3.19 Demolition objective AI.
// Ground truth: scripts/overlay319/maps/mp/gametypes/dd.gsc
//   game["attackers"] / game["defenders"]  (swap between rounds)
//   level.ddBomb        carry object: .carrier, .curOrigin, .trigger
//   level.bombZones     use objects: .trigger.origin, useTime = level.plantTime
//   level.bombPlanted / level.bombsPlanted / level.ddBombModel[site]
// Attackers plant either site; defenders hold both and defuse what is planted.

dd_has_objectives()
{
	if ( !isDefined( level.bombZones ) )
		return false;
	return level.bombZones.size > 0;
}

dd_zone_origin( zone )
{
	if ( !isDefined( zone ) )
		return undefined;
	if ( isDefined( zone.trigger ) )
		return zone.trigger.origin;
	if ( isDefined( zone.curOrigin ) )
		return zone.curOrigin;
	return zone.origin;
}

dd_nearest_zone()
{
	best = undefined;
	bestDist = undefined;
	if ( !isDefined( level.bombZones ) )
		return undefined;
	for ( i = 0; i < level.bombZones.size; i++ )
	{
		zone = level.bombZones[i];
		origin = dd_zone_origin( zone );
		if ( !isDefined( origin ) )
			continue;
		d = distanceSquared( self.origin, origin );
		if ( !isDefined( bestDist ) || d < bestDist )
		{
			bestDist = d;
			best = zone;
		}
	}
	return best;
}

dd_bomb_origin()
{
	if ( !isDefined( level.ddBomb ) )
		return undefined;
	if ( isDefined( level.ddBomb.carrier ) )
		return level.ddBomb.carrier.origin;
	if ( isDefined( level.ddBomb.curOrigin ) )
		return level.ddBomb.curOrigin;
	if ( isDefined( level.ddBomb.trigger ) )
		return level.ddBomb.trigger.origin;
	return undefined;
}

dd_planted_origin()
{
	best = undefined;
	bestDist = undefined;
	if ( !isDefined( level.ddBombModel ) )
		return undefined;
	for ( i = 0; i < level.ddBombModel.size; i++ )
	{
		model = level.ddBombModel[i];
		if ( !isDefined( model ) )
			continue;
		d = distanceSquared( self.origin, model.origin );
		if ( !isDefined( bestDist ) || d < bestDist )
		{
			bestDist = d;
			best = model.origin;
		}
	}
	return best;
}

dd_i_am_closest( pos )
{
	if ( !isDefined( pos ) )
		return false;
	myDist = distanceSquared( self.origin, pos );
	allies = self bot_get_teammates( true );
	for ( i = 0; i < allies.size; i++ )
	{
		ally = allies[i];
		if ( !isDefined( ally ) || ally == self )
			continue;
		d = distanceSquared( ally.origin, pos );
		if ( d < myDist )
			return false;
		if ( d == myDist && ally getEntityNumber() < self getEntityNumber() )
			return false;
	}
	return true;
}

dd_use_for( seconds )
{
	if ( isDefined( self.botBusyUseUntil ) && getTime() < self.botBusyUseUntil )
		return;
	self pressUseButton( seconds );
	self.botBusyUseUntil = getTime() + int( seconds * 1000.0 );
}

bot_dd_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	if ( !dd_has_objectives() )
	{
		return;
	}

	for ( ;; )
	{
		if ( !self bot_is_remote_or_busy() )
			self dd_update();
		wait ( 1.0 + randomFloat( 0.6 ) );
	}
}

dd_update()
{
	myTeam = self bot_side();
	attackers = game["attackers"];
	defenders = game["defenders"];
	if ( !isDefined( myTeam ) || !isDefined( attackers ) || !isDefined( defenders ) )
		return;

	if ( myTeam == attackers )
	{
		if ( level.bombPlanted )
		{
			origin = self dd_planted_origin();
			if ( isDefined( origin ) )
				self bot_force_goal( origin, 170, "guard", 18 );
			return;
		}

		if ( isDefined( level.ddBomb ) && isDefined( level.ddBomb.carrier ) )
		{
			carrier = level.ddBomb.carrier;
			if ( carrier == self )
			{
				origin = dd_zone_origin( self dd_nearest_zone() );
				if ( isDefined( origin ) )
				{
					self bot_force_goal( origin, 56, "critical", 24 );
					if ( distanceSquared( self.origin, origin ) < 4900 )
						self dd_use_for( level.plantTime + 1.5 );
				}
				return;
			}
			self bot_force_goal( carrier.origin, 96, "objective", 10 );
			return;
		}

		origin = dd_bomb_origin();
		if ( isDefined( origin ) )
		{
			if ( self dd_i_am_closest( origin ) )
				self bot_force_goal( origin, 40, "critical", 22 );
			else
				self bot_force_goal( dd_zone_origin( self dd_nearest_zone() ), 120, "objective", 18 );
		}
		return;
	}

	if ( myTeam == defenders )
	{
		origin = self dd_planted_origin();
		if ( level.bombPlanted && isDefined( origin ) )
		{
			if ( self dd_i_am_closest( origin ) )
			{
				self bot_force_goal( origin, 48, "critical", 40 );
				if ( distanceSquared( self.origin, origin ) < 3600 )
					self dd_use_for( level.defuseTime + 2.0 );
			}
			else
			{
				self bot_force_goal( origin, 260, "guard", 18 );
			}
			return;
		}

		zone = undefined;
		if ( isDefined( level.bombZones ) && level.bombZones.size > 0 )
			zone = level.bombZones[ self getEntityNumber() % level.bombZones.size ];
		self bot_force_goal( dd_zone_origin( zone ), 220, "guard", 18 );
	}
}
