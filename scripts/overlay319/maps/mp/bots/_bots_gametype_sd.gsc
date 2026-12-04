#include maps\mp\bots\_bots_util;

// CoDOL 3.19 Search & Destroy objective AI.
// Ground truth: scripts/overlay319/maps/mp/gametypes/sd.gsc
//   game["attackers"] / game["defenders"]
//   level.sdBomb        carry object: .carrier, .curOrigin, .trigger
//   level.bombZones     use objects: .trigger.origin, useTime = level.plantTime
//   level.bombPlanted / level.bombOwner / level.sdBombModel (planted visual)
//   level.plantTime / level.defuseTime
// Attackers carry and plant; defenders hold the sites and defuse.

sd_has_objectives()
{
	if ( !isDefined( level.bombZones ) )
		return false;
	return level.bombZones.size > 0;
}

sd_zone_origin( zone )
{
	if ( !isDefined( zone ) )
		return undefined;
	if ( isDefined( zone.trigger ) )
		return zone.trigger.origin;
	if ( isDefined( zone.curOrigin ) )
		return zone.curOrigin;
	return zone.origin;
}

sd_nearest_zone()
{
	best = undefined;
	bestDist = undefined;
	if ( !isDefined( level.bombZones ) )
		return undefined;
	for ( i = 0; i < level.bombZones.size; i++ )
	{
		zone = level.bombZones[i];
		origin = sd_zone_origin( zone );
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

sd_bomb_origin()
{
	if ( !isDefined( level.sdBomb ) )
		return undefined;
	if ( isDefined( level.sdBomb.carrier ) )
		return level.sdBomb.carrier.origin;
	if ( isDefined( level.sdBomb.curOrigin ) )
		return level.sdBomb.curOrigin;
	if ( isDefined( level.sdBomb.trigger ) )
		return level.sdBomb.trigger.origin;
	return undefined;
}

// One bot per job: the closest teammate to a pickup/defuse point takes it, with
// the entity number breaking distance ties so two bots never both stop to use.
sd_i_am_closest( pos )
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

sd_use_for( seconds )
{
	if ( isDefined( self.botBusyUseUntil ) && getTime() < self.botBusyUseUntil )
		return;
	self pressUseButton( seconds );
	self.botBusyUseUntil = getTime() + int( seconds * 1000.0 );
}

bot_sd_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	if ( !sd_has_objectives() )
	{
		return;
	}

	for ( ;; )
	{
		if ( !self bot_is_remote_or_busy() )
			self sd_update();
		wait ( 1.0 + randomFloat( 0.6 ) );
	}
}

sd_update()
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
			if ( isDefined( level.sdBombModel ) )
				self bot_force_goal( level.sdBombModel.origin, 170, "guard", 18 );
			return;
		}

		if ( isDefined( level.sdBomb ) && isDefined( level.sdBomb.carrier ) )
		{
			carrier = level.sdBomb.carrier;
			if ( carrier == self )
			{
				origin = sd_zone_origin( self sd_nearest_zone() );
				if ( isDefined( origin ) )
				{
					self bot_force_goal( origin, 56, "critical", 24 );
					if ( distanceSquared( self.origin, origin ) < 4900 )
						self sd_use_for( level.plantTime + 1.5 );
				}
				return;
			}
			self bot_force_goal( carrier.origin, 96, "objective", 10 );
			return;
		}

		origin = sd_bomb_origin();
		if ( isDefined( origin ) )
		{
			if ( self sd_i_am_closest( origin ) )
				self bot_force_goal( origin, 40, "critical", 22 );
			else
				self bot_force_goal( sd_zone_origin( self sd_nearest_zone() ), 120, "objective", 18 );
		}
		return;
	}

	if ( myTeam == defenders )
	{
		if ( level.bombPlanted && isDefined( level.sdBombModel ) )
		{
			origin = level.sdBombModel.origin;
			if ( self sd_i_am_closest( origin ) )
			{
				self bot_force_goal( origin, 48, "critical", 40 );
				if ( distanceSquared( self.origin, origin ) < 3600 )
					self sd_use_for( level.defuseTime + 2.0 );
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
		self bot_force_goal( sd_zone_origin( zone ), 220, "guard", 18 );
	}
}
