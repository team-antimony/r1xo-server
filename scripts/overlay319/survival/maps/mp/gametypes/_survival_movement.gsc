// Modified for r1xo-server (2026-12): use level.players directly when companion module is absent.
// SPDX-License-Identifier: AGPL-3.0-or-later

think()
{
	self endon( "death" );
	level endon( "game_ended" );
	if ( self.survival_shield || self.survival_type == "gs_coindropper" )
		return;
	// Let native combat take over before the actor runs into the player's hull.
	self.survival_hold_range = 224;
	if ( self.survival_type == "jug_explosive" || self.survival_type == "demolitionist" )
		self.survival_hold_range = 304;
	self setEngagementMaxDist( self.survival_hold_range, 900 );
	if ( isDefined( self.survival_sidearm ) )
		self holdSniperPosition();
	coverAvailable = self.survival_order % 2 == 0;
	nextCover = getTime() + randomIntRange( 900, 2200 );
	nextYield = 0;
	lastRangedTarget = undefined;
	nextMove = 0;
	nextRetreat = 0;
	while ( !level.gameEnded )
	{
		wait( randomFloatRange( 0.17, 0.29 ) );
		if ( isDefined( self.survival_plus_goal ) )
			continue;
		if ( self.ignoreall )
			continue;
		enemy = self.enemy;
		if ( !isDefined( self.survival_sidearm ) )
			self chooseCloseAttack( enemy );
		if ( !self.closeenemylocked )
		{
			turret = self selectTurret();
			if ( isDefined( turret ) )
			{
				self holdToShootTurrets( turret );
				continue;
			}
		}
		if ( !( isDefined( self.survival_close_melee ) && self.survival_close_melee ) &&
			self hasRangedTarget( enemy ) )
		{
			now = getTime();
			if ( !isDefined( lastRangedTarget ) || lastRangedTarget != enemy )
			{
				lastRangedTarget = enemy;
				nextMove = now + randomIntRange( 3500, 6000 );
			}
			dist = distanceSquared( self.origin, enemy.origin );
			retreat = dist < 120 * 120;
			if ( ( retreat && now >= nextRetreat ) ||
				( !retreat && dist <= self.survival_hold_range * self.survival_hold_range && now >= nextMove ) )
			{
				goal = self rangedPosition( enemy, retreat );
				if ( isDefined( goal ) )
				{
					self travel( enemy, goal, "ranged_reposition" );
					self resumePursuit();
				}
				nextMove = getTime() + randomIntRange( 3500, 6000 );
				nextRetreat = getTime() + 650;
			}
			continue;
		}
		lastRangedTarget = undefined;
		if ( !( self canManeuver( enemy ) ) )
			continue;
		// The later of two neighbours yields. The other keeps its own destination.
		near = self olderNeighbour();
		if ( isDefined( near ) && getTime() >= nextYield )
		{
			goal = self stepAway( near );
			if ( isDefined( goal ) )
			{
				self travel( enemy, goal, "separate" );
				self resumePursuit();
				nextYield = getTime() + 1200;
				nextCover = getTime() + randomIntRange( 650, 1400 );
				continue;
			}
		}
		if ( !coverAvailable || getTime() < nextCover ||
			distanceSquared( self.origin, enemy.origin ) > 860 * 860 || !( self canSee( enemy ) ) )
			continue;
		coverAvailable = false;
		slot = self maps\mp\gametypes\_survival_cover::claim( enemy );
		if ( !isDefined( slot ) )
			continue;
		self useCover( enemy, slot );
		self maps\mp\gametypes\_survival_cover::release();
		self resumePursuit();
	}
}

canShootTurret( turret, range )
{
	return isDefined( turret ) && !isDefined( turret.carriedBy ) &&
		isDefined( level.turrets[turret getEntityNumber()] ) &&
		distanceSquared( self.origin, turret.origin ) <= range * range && self canSee( turret );
}

selectTurret()
{
	best = undefined;
	range = self.survival_fire_range;
	bestDist = range * range;
	foreach ( turret in level.turrets )
	{
		if ( !isDefined( turret ) )
			continue;
		dist = distanceSquared( self.origin, turret.origin );
		if ( dist < bestDist && self canShootTurret( turret, range ) )
		{
			best = turret;
			bestDist = dist;
		}
	}
	if ( !isDefined( best ) )
		return undefined;

	// Keep the existing player engagement range and prefer a closer visible player.
	playerPriority = max( bestDist, self.closeengageradius * self.closeengageradius );
	foreach ( player in level.players )
	{
		if ( !isDefined( player ) )
			continue;
		if ( distanceSquared( self.origin, player.origin ) <= playerPriority &&
			player maps\mp\gametypes\_survival::combatStanding() && self canSee( player ) )
			return undefined;
	}
	return best;
}

holdToShootTurrets( turret )
{
	self.ignoreall = true;
	self setGoalPos( self.origin );
	self.survival_move_phase = "turret_fire";
	while ( isDefined( turret ) )
	{
		self.survival_move_target = turret;
		wait( 0.20 );
		turret = self selectTurret();
	}
	self resumePursuit();
}

sniperShouldHold()
{
	return !level.gameEnded && level.survival_remaining > 3;
}

holdSniperPosition()
{
	tried = [];
	while ( sniperShouldHold() )
	{
		slot = undefined;
		for ( attempt = 0; attempt < 2 && sniperShouldHold(); attempt++ )
		{
			slot = self maps\mp\gametypes\_survival_cover::claim_sniper_position( attempt == 0, tried );
			if ( !isDefined( slot ) )
				continue;
			if ( self travel( undefined, slot.hide, "sniper_seek" ) )
				break;
			tried[slot.node_index] = true;
			self maps\mp\gametypes\_survival_cover::release();
			slot = undefined;
		}
		if ( !isDefined( slot ) )
		{
			// Advance along the pursuit route while waiting for a useful firing position.
			if ( self.ignoreall )
				self resumePursuit();
			tried = [];
			if ( sniperShouldHold() )
				wait( randomFloatRange( 2.5, 3.5 ) );
			continue;
		}

		self.survival_move_goal = undefined;
		self.survival_move_phase = "sniper_hold";
		lastSight = getTime();
		while ( sniperShouldHold() )
		{
			// tryFire updates this after confirming a standing target, range and sight.
			if ( isDefined( self.survival_last_sight ) )
				lastSight = max( lastSight, self.survival_last_sight );
			if ( getTime() - lastSight >= 5000 )
				break;
			wait 0.25;
		}
		tried = [];
		tried[slot.node_index] = true;
		self maps\mp\gametypes\_survival_cover::release();
	}
	if ( self.ignoreall )
		self resumePursuit();
}

canManeuver( enemy )
{
	// Native pursuit owns the climb and follows the same player after a close lock.
	if ( !isDefined( enemy ) || !( enemy maps\mp\gametypes\_survival::combatStanding() ) ||
		abs( self.origin[2] - enemy.origin[2] ) > 40 || self.closeenemylocked )
		return false;
	// Explicit paths clear self.enemy. A nearby player still interrupts any of them.
	radius = self.closeengageradius;
	foreach ( player in level.players )
	{
		if ( !isDefined( player ) )
			continue;
		if ( abs( self.origin[2] - player.origin[2] ) <= 40 &&
			distanceSquared( self.origin, player.origin ) <= radius * radius &&
			( player == enemy || ( player maps\mp\gametypes\_survival::combatStanding() && self canSee( player ) ) ) )
			return false;
	}
	return true;
}

closeAttackRadius()
{
	if ( self.survival_type == "jug_explosive" || self.survival_type == "demolitionist" )
		return 192;
	return self.closeengageradius;
}

chooseCloseAttack( enemy )
{
	radius = self closeAttackRadius();
	if ( isDefined( self.survival_close_melee ) )
	{
		target = self.survival_close_target;
		// Explicit movement briefly clears the engine's current enemy.
		reacquiring = !isDefined( enemy ) && isDefined( self.survival_reacquire_until ) &&
			getTime() < self.survival_reacquire_until;
		engaged = isDefined( enemy ) && isDefined( target ) && enemy == target &&
			( self.closeenemylocked || self canSee( target ) );
		if ( isDefined( target ) && ( target maps\mp\gametypes\_survival::combatStanding() ) &&
			distanceSquared( self.origin, target.origin ) <= radius * radius &&
			( engaged || reacquiring ) )
			return;
		self.survival_close_target = undefined;
		if ( self.survival_close_melee )
			self setEngagementMaxDist( self.survival_hold_range, 900 );
		self.survival_close_melee = undefined;
	}

	if ( !self.closeenemylocked || !isDefined( enemy ) ||
		distanceSquared( self.origin, enemy.origin ) > radius * radius ||
		!( enemy maps\mp\gametypes\_survival::combatStanding() ) || !( self canSee( enemy ) ) )
		return;

	self.survival_close_target = enemy;
	self.survival_close_melee = randomInt( 3 ) == 0;
	if ( self.survival_close_melee )
		self setEngagementMaxDist( 60, 900 );
}

hasRangedTarget( enemy )
{
	radius = self.closeengageradius;
	return isDefined( enemy ) && ( enemy maps\mp\gametypes\_survival::combatStanding() ) &&
		abs( self.origin[2] - enemy.origin[2] ) <= 40 &&
		distanceSquared( self.origin, enemy.origin ) <= radius * radius && self canSee( enemy );
}

rangedPosition( enemy, retreat )
{
	delta = self.origin - enemy.origin;
	flat = ( delta[0], delta[1], 0 );
	dist = length( flat );
	if ( dist < 1 )
		flat = anglesToForward( ( 0, self.angles[1], 0 ) ) * -1;
	away = vectorNormalize( flat );
	side = anglesToRight( vectorToAngles( away ) ) * self.survival_side;
	offsets = [];
	if ( retreat )
	{
		back = away * ( 168 - dist );
		offsets[0] = back;
		offsets[1] = back + side * 48;
		offsets[2] = back - side * 48;
	}
	else
	{
		radial = 12;
		if ( dist > self.survival_hold_range - 32 )
			radial = -28;
		offsets[0] = away * radial + side * 84;
		offsets[1] = away * radial - side * 84;
	}

	target = enemy.origin + ( enemy getShootAtPos() - enemy.origin ) * 0.68;
	foreach ( offset in offsets )
	{
		point = self freeStep( offset );
		if ( !isDefined( point ) )
			continue;
		d = distanceSquared( point, enemy.origin );
		nearest = maps\mp\gametypes\_survival::nearestPlayer( point, true );
		if ( isDefined( nearest ) && distanceSquared( point, nearest.origin ) < 120 * 120 )
			continue;
		if ( d >= 120 * 120 && d <= self.survival_hold_range * self.survival_hold_range &&
			bulletTracePassed( point + ( 0, 0, 56 ), target, false, self ) )
		{
			self.survival_side = 0 - self.survival_side;
			return point;
		}
	}
	return undefined;
}

inMeleeReach( enemy )
{
	return abs( self.origin[2] - enemy.origin[2] ) <= 28 &&
		distanceSquared( self.origin, enemy.origin ) <= 60 * 60;
}

olderNeighbour()
{
	if ( !isDefined( level.survival_live ) )
		return undefined;
	nearest = undefined;
	best = 66 * 66;
	foreach ( other in level.survival_live )
	{
		if ( !isDefined( other ) || !isDefined( other.survival_order ) ||
			other.survival_order >= self.survival_order || other.health <= 0 ||
			abs( self.origin[2] - other.origin[2] ) > 40 )
			continue;
		d = distanceSquared( self.origin, other.origin );
		up = ( 0, 0, 34 );
		if ( d < best && bulletTracePassed( self.origin + up, other.origin + up, false, self ) )
		{
			best = d;
			nearest = other;
		}
	}
	return nearest;
}

stepAway( other )
{
	delta = self.origin - other.origin;
	delta = ( delta[0], delta[1], 0 );
	if ( lengthSquared( delta ) < 1 )
		delta = anglesToRight( self.angles ) * self.survival_side;
	away = vectorNormalize( delta );
	across = anglesToRight( vectorToAngles( away ) ) * self.survival_side;
	offsets = [];
	offsets[0] = away * 84;
	offsets[1] = away * 48 + across * 74;
	offsets[2] = away * 48 - across * 74;
	foreach ( offset in offsets )
	{
		goal = self freeStep( offset );
		if ( isDefined( goal ) )
			return goal;
	}
	return undefined;
}

freeStep( offset )
{
	up = ( 0, 0, 18 );
	end = self.origin + offset + up;
	if ( distanceSquared( playerPhysicsTrace( self.origin + up, end, false, self ), end ) > 4 )
		return undefined;
	floor = bulletTrace( end, end - ( 0, 0, 56 ), false, self );
	if ( floor["fraction"] >= 1 || floor["normal"][2] < 0.65 )
		return undefined;
	point = floor["position"];
	middle = self.origin + offset * 0.5;
	support = bulletTrace( middle + up, middle - up, false, self );
	if ( abs( point[2] - self.origin[2] ) > 18 || support["fraction"] >= 1 ||
		support["normal"][2] < 0.65 )
		return undefined;
	foreach ( other in level.survival_live )
	{
		if ( !isDefined( other ) || other == self || other.health <= 0 || !isDefined( other.survival_order ) )
			continue;
		if ( distanceSquared( point, other.origin ) < 62 * 62 ||
			( isDefined( other.survival_move_goal ) && distanceSquared( point, other.survival_move_goal ) < 62 * 62 ) )
			return undefined;
	}
	return point;
}

useCover( enemy, slot )
{
	if ( !( self travel( enemy, slot.hide, "seek_cover" ) ) ||
		!( self maps\mp\gametypes\_survival_cover::valid( enemy ) ) )
		return;
	self.survival_move_phase = "hidden";
	self.survival_cover_crouch = slot.crouch;
	self.survival_acquired = undefined;
	deadline = getTime() + randomIntRange( 800, 1801 );
	while ( getTime() < deadline && self canManeuver( enemy ) )
		wait( 0.10 );
	if ( !( self canManeuver( enemy ) ) || !( self maps\mp\gametypes\_survival_cover::valid( enemy ) ) )
		return;
	if ( !( self travel( enemy, slot.peek, "leave_cover" ) ) )
		return;
	self.survival_peek_fired = false;
	self.survival_move_phase = "peek";
	deadline = getTime() + randomIntRange( 1800, 3000 );
	while ( !self.survival_peek_fired && getTime() < deadline && self canManeuver( enemy ) && self canSee( enemy ) )
		wait( 0.15 );
}

travel( enemy, goal, phase )
{
	// The native chase replaces its goal with the enemy position every frame.
	// Keep the script's target while the nav graph owns the explicit path.
	self.survival_move_target = enemy;
	self.survival_move_phase = phase;
	self.survival_move_goal = goal;
	self.ignoreall = true;
	self setGoalPos( goal );
	dist = distance( self.origin, goal );
	deadline = getTime() + int( min( 6500, 1400 + dist * 22 ) );
	stallTime = 900;
	sniper = phase == "sniper_seek";
	reposition = phase == "ranged_reposition";
	if ( sniper )
	{
		deadline = getTime() + int( min( 16000, 3000 + dist * 22 ) );
		stallTime = 1800;
	}
	progressOrigin = self.origin;
	progressDeadline = getTime() + stallTime;
	while ( getTime() < deadline &&
		( ( sniper && sniperShouldHold() ) || ( reposition && self hasRangedTarget( enemy ) ) ||
			( !sniper && !reposition && self canManeuver( enemy ) ) ) )
	{
		if ( self reachedGoal( goal, phase, enemy ) )
		{
			self setGoalPos( self.origin );
			return true;
		}
		if ( distanceSquared( self.origin, progressOrigin ) >= 12 * 12 )
		{
			progressOrigin = self.origin;
			progressDeadline = getTime() + stallTime;
		}
		else if ( getTime() >= progressDeadline )
			return false;
		wait( 0.08 );
	}
	return false;
}

reachedGoal( goal, phase, enemy )
{
	d = distanceSquared( self.origin, goal );
	if ( phase == "sniper_seek" && self.survival_cover_slot.near_cover )
		return d <= 22 * 22 && maps\mp\gametypes\_survival_cover::sniper_cover_at( self.origin );
	if ( phase != "seek_cover" && phase != "leave_cover" )
		return d <= 12 * 12;
	// The route can end a standing hull's width short of the node at a corner.
	// Only accept that position if the actor really is hidden or really can peek.
	if ( d > 22 * 22 ) return false;
	if ( phase == "seek_cover" )
	{
		height = 64;
		if ( self.survival_cover_slot.crouch ) height = 38;
		return self maps\mp\gametypes\_survival_cover::shielded( self.origin, height,
			enemy.origin + ( 0, 0, enemy getPlayerViewHeight() ) );
	}
	target = enemy.origin + ( enemy getShootAtPos() - enemy.origin ) * 0.68;
	return distanceSquared( self.origin, enemy.origin ) <= self.survival_fire_range * self.survival_fire_range &&
		bulletTracePassed( self getEye(), target, false, self );
}

resumePursuit()
{
	self setGoalPos( self.origin );
	self.survival_move_goal = undefined;
	self.survival_move_phase = undefined;
	self.survival_move_target = undefined;
	self.survival_reacquire_until = getTime() + 1000;
	self.ignoreall = false;
}
