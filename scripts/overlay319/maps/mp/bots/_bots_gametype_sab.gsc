#include maps\mp\bots\_bots_util;

// CoDOL 3.19 Sabotage objective AI.
// Ground truth: scripts/overlay319/maps/mp/gametypes/sab.gsc
//   level.bombZones["allies"|"axis"]  site owned by that team (trigger.origin)
//   level.sabBomb                     neutral carry object: .carrier, .visuals[0]
//   level.bombPlanted / level.bombOwner
// A team plants at the site owned by the ENEMY: onUse treats "friendly" as the
// defuse side, so bombZones[bot_other_team( team )] is the attack target. The bomb
// is neutral, so either team may carry it.

sab_has_objectives()
{
	if ( !isDefined( level.bombZones ) )
		return false;
	return isDefined( level.bombZones["allies"] ) && isDefined( level.bombZones["axis"] );
}

sab_zone_origin( zone )
{
	if ( !isDefined( zone ) )
		return undefined;
	if ( isDefined( zone.trigger ) )
		return zone.trigger.origin;
	if ( isDefined( zone.curOrigin ) )
		return zone.curOrigin;
	return zone.origin;
}

sab_bomb_origin()
{
	if ( !isDefined( level.sabBomb ) )
		return undefined;
	if ( isDefined( level.sabBomb.carrier ) )
		return level.sabBomb.carrier.origin;
	if ( isDefined( level.sabBomb.visuals ) && level.sabBomb.visuals.size > 0 )
		return level.sabBomb.visuals[0].origin;
	if ( isDefined( level.sabBomb.trigger ) )
		return level.sabBomb.trigger.origin;
	return undefined;
}

sab_i_am_closest( pos )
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

sab_use_for( seconds )
{
	if ( isDefined( self.botBusyUseUntil ) && getTime() < self.botBusyUseUntil )
		return;
	self pressUseButton( seconds );
	self.botBusyUseUntil = getTime() + int( seconds * 1000.0 );
}

bot_sab_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	if ( !sab_has_objectives() )
	{
		return;
	}

	for ( ;; )
	{
		if ( !self bot_is_remote_or_busy() )
			self sab_update();
		wait ( 1.0 + randomFloat( 0.6 ) );
	}
}

sab_update()
{
	myTeam = self bot_side();
	if ( !isDefined( myTeam ) )
		return;
	otherTeam = bot_other_team( myTeam );

	if ( level.bombPlanted )
	{
		origin = sab_bomb_origin();
		ownerTeam = undefined;
		if ( isDefined( level.bombOwner ) && isDefined( level.bombOwner.pers ) )
			ownerTeam = level.bombOwner.pers["team"];

		if ( ownerTeam == myTeam )
		{
			self bot_force_goal( origin, 170, "guard", 18 );
			return;
		}

		if ( self sab_i_am_closest( origin ) )
		{
			self bot_force_goal( origin, 48, "critical", 40 );
			if ( isDefined( origin ) && distanceSquared( self.origin, origin ) < 3600 )
				self sab_use_for( level.defuseTime + 2.0 );
		}
		else
		{
			self bot_force_goal( origin, 260, "guard", 18 );
		}
		return;
	}

	if ( isDefined( level.sabBomb ) && isDefined( level.sabBomb.carrier ) )
	{
		carrier = level.sabBomb.carrier;
		carrierTeam = undefined;
		if ( isDefined( carrier.pers ) )
			carrierTeam = carrier.pers["team"];

		if ( carrier == self )
		{
			origin = sab_zone_origin( level.bombZones[otherTeam] );
			if ( isDefined( origin ) )
			{
				self bot_force_goal( origin, 56, "critical", 24 );
				if ( distanceSquared( self.origin, origin ) < 4900 )
					self sab_use_for( level.plantTime + 1.5 );
			}
			return;
		}

		if ( carrierTeam == myTeam )
			self bot_force_goal( carrier.origin, 96, "objective", 10 );
		else
			self bot_force_goal( carrier.origin, 120, "tactical", 8 );
		return;
	}

	origin = sab_bomb_origin();
	if ( isDefined( origin ) )
	{
		if ( self sab_i_am_closest( origin ) )
			self bot_force_goal( origin, 40, "critical", 20 );
		else
			self bot_force_goal( sab_zone_origin( level.bombZones[otherTeam] ), 120, "objective", 18 );
	}
}
