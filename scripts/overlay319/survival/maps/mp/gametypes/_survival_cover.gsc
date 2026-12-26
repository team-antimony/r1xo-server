// Modified for r1xo-server (2026-12): route standing check through _survival::combatStanding.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.survival_cover_nodes = [];
	level.survival_cover_claims = [];
	level.survival_sniper_positions = [];
	level.survival_sniper_cover_positions = [];
	nodes = getAllNodes();
	foreach ( index, node in nodes )
	{
		kind = node.classname;
		cover = kind == "node_cover_left" || kind == "node_cover_right" || kind == "node_cover_stand" ||
			kind == "node_cover_crouch" || kind == "node_cover_crouch_window";
		if ( !cover && kind != "node_pathnode" && kind != "node_guard" )
			continue;
		floor = standable_point( node.origin );
		if ( !isDefined( floor ) )
			continue;
		// Use the map's actual overhead collision to find positions under a roof.
		roof = bulletTrace( floor + ( 0, 0, 72 ), floor + ( 0, 0, 256 ), false, undefined );
		inside = roof["fraction"] < 1 && roof["normal"][2] < -0.5;
		nearCover = sniper_cover_at( floor );
		if ( !cover && !inside && !nearCover )
			continue;
		spot = spawnStruct();
		spot.origin = floor;
		spot.node_index = index;
		spot.low = kind == "node_cover_crouch" || kind == "node_cover_crouch_window";
		spot.side = 1;
		if ( kind == "node_cover_left" )
			spot.side = -1;
		spot.component = codol_navComponent( floor );
		if ( spot.component < 0 )
			continue;
		if ( cover )
			level.survival_cover_nodes[level.survival_cover_nodes.size] = spot;
		if ( inside )
		{
			spot.window = kind == "node_cover_crouch_window";
			level.survival_sniper_positions[level.survival_sniper_positions.size] = spot;
		}
		if ( nearCover )
			level.survival_sniper_cover_positions[level.survival_sniper_cover_positions.size] = spot;
	}
}

standable_point( origin )
{
	floor = bulletTrace( origin + ( 0, 0, 20 ), origin - ( 0, 0, 48 ), false, undefined );
	if ( floor["fraction"] >= 1 || floor["normal"][2] < 0.70 )
		return undefined;
	point = floor["position"] + ( 0, 0, 2 );
	if ( !canSpawn( point ) )
		return undefined;
	return point;
}

// A shared corner is reserved at both ends, even for adjacent authored nodes.
available( point )
{
	foreach ( slot in level.survival_cover_claims )
	{
		if ( isDefined( slot.owner ) && slot.owner.health > 0 &&
			( distanceSquared( point, slot.hide ) < 56 * 56 || distanceSquared( point, slot.peek ) < 56 * 56 ) )
			return false;
	}
	return true;
}

sniper_cover_at( point )
{
	// Check torso height for nearby solid cover, including props beside ordinary path nodes.
	chest = point + ( 0, 0, 38 );
	for ( yaw = 0; yaw < 360; yaw += 45 )
	{
		direction = anglesToForward( ( 0, yaw, 0 ) );
		if ( !bulletTracePassed( chest, chest + direction * 72, false, undefined ) )
			return true;
	}
	return false;
}

claim_sniper_position( indoors, tried )
{
	component = codol_navComponent( self.origin );
	if ( component < 0 )
		return undefined;
	best = undefined;
	bestScore = 999999;
	positions = level.survival_sniper_positions;
	if ( !indoors )
		positions = level.survival_sniper_cover_positions;
	foreach ( spot in positions )
	{
		if ( spot.component != component || isDefined( tried[spot.node_index] ) )
			continue;
		travel = distance( self.origin, spot.origin );
		if ( indoors && travel > 1150 )
			continue;
		score = travel;
		if ( indoors && spot.window )
			score -= 96;
		if ( score >= bestScore || !available( spot.origin ) )
			continue;
		if ( indoors )
		{
			player = maps\mp\gametypes\_survival::nearestPlayer( spot.origin );
			if ( isDefined( player ) && distanceSquared( spot.origin, player.origin ) < 128 * 128 )
				continue;
		}
		if ( !( self sniper_position_has_shot( spot.origin ) ) )
			continue;
		best = spot;
		bestScore = score;
	}
	if ( !isDefined( best ) )
		return undefined;
	slot = spawnStruct();
	slot.owner = self;
	slot.hide = best.origin;
	slot.peek = best.origin;
	slot.node_index = best.node_index;
	slot.near_cover = !indoors;
	self reserve( slot );
	return slot;
}

sniper_position_has_shot( point )
{
	range = self.survival_fire_range;
	foreach ( player in level.players )
	{
		if ( !( player maps\mp\gametypes\_survival::combatStanding() ) ||
			distanceSquared( point, player.origin ) > range * range )
			continue;
		target = player getShootAtPos();
		eye = point + ( 0, 0, 64 );
		line = target - eye;
		side = vectorNormalize( ( line[1], 0 - line[0], 0 ) ) * 12;
		// Leave clearance for the actor's final step and aiming pose at a window.
		if ( bulletTracePassed( eye, target, false, self ) &&
			bulletTracePassed( eye + side, target, false, self ) &&
			bulletTracePassed( eye - side, target, false, self ) )
			return true;
	}
	return false;
}

shielded( ground, height, theirEye )
{
	eye = ground + ( 0, 0, height );
	hit = bulletTrace( eye, theirEye, false, self );
	// A distant building between the teams does not make this corner usable.
	return hit["fraction"] < 1 && distanceSquared( eye, hit["position"] ) <= 112 * 112;
}

clear_step( from, to )
{
	// Use the engine's full standing hull and the normal step height across
	// this corner. The midpoint floor also rules out stepping over a gap.
	if ( abs( from[2] - to[2] ) > 18 )
		return false;
	middle = standable_point( ( from + to ) * 0.5 );
	if ( !isDefined( middle ) || abs( middle[2] - from[2] ) > 18 || abs( middle[2] - to[2] ) > 18 )
		return false;
	raised = ( 0, 0, 16 );
	end = to + raised;
	return distanceSquared( playerPhysicsTrace( from + raised, end ), end ) < 1;
}

peek_from( spot, enemy, target )
{
	line = enemy.origin - spot.origin;
	side = vectorNormalize( ( line[1], 0 - line[0], 0 ) ) * spot.side;
	for ( sign = 1; sign >= -1; sign -= 2 )
	{
		for ( offset = 40; offset <= 104; offset += 32 )
		{
			peek = standable_point( spot.origin + side * ( sign * offset ) );
			if ( !isDefined( peek ) || !( self can_fire_from( peek, enemy ) ) || !available( peek ) )
				continue;
			// Actors decelerate before the precise goal and the eye moves with
			// the animation. Require a clear shot on the approach to the peek.
			inside = peek - side * ( sign * 22 );
			if ( !bulletTracePassed( inside + ( 0, 0, 50 ), target, false, self ) ||
				!bulletTracePassed( peek + ( 0, 0, 60 ), target, false, self ) ||
				!clear_step( spot.origin, peek ) || codol_navComponent( peek ) != spot.component )
				continue;
			return peek;
		}
	}
	return undefined;
}

in_range( point, enemy )
{
	range = distanceSquared( enemy.origin, point );
	return range >= 128 * 128 && range <= 1050 * 1050;
}

can_fire_from( peek, enemy )
{
	// Allow for stopping short. The actual position is checked again on arrival.
	range = self.survival_fire_range - 12;
	return distanceSquared( enemy.origin, peek ) <= range * range;
}

claim( enemy )
{
	if ( self valid( enemy ) )
		return self.survival_cover_slot;
	self release();
	if ( !isDefined( enemy ) || !isDefined( level.survival_cover_nodes ) )
		return undefined;
	component = codol_navComponent( self.origin );
	if ( component < 0 )
		return undefined;
	theirEye = enemy.origin + ( 0, 0, enemy getPlayerViewHeight() );
	target = enemy.origin + ( enemy getShootAtPos() - enemy.origin ) * 0.68;
	best = undefined;
	bestTravel = 440 * 440;
	foreach ( spot in level.survival_cover_nodes )
	{
		travel = distanceSquared( self.origin, spot.origin );
		if ( travel >= bestTravel || spot.component != component || abs( self.origin[2] - spot.origin[2] ) > 96 )
			continue;
		if ( !in_range( spot.origin, enemy ) || !available( spot.origin ) )
			continue;
		crouch = spot.low || !self shielded( spot.origin, 64, theirEye );
		if ( crouch && !self shielded( spot.origin, 38, theirEye ) )
			continue;
		peek = self peek_from( spot, enemy, target );
		if ( !isDefined( peek ) )
			continue;
		best = spawnStruct();
		best.owner = self;
		best.enemy = enemy;
		best.hide = spot.origin;
		best.peek = peek;
		best.crouch = crouch;
		bestTravel = travel;
	}
	if ( isDefined( best ) )
		self reserve( best );
	return best;
}

reserve( slot )
{
	entNum = self getEntityNumber();
	slot.entity_num = entNum;
	slot.released = false;
	level.survival_cover_claims[entNum] = slot;
	self.survival_cover_slot = slot;
	self thread release_on_death( slot, entNum );
}

valid( enemy )
{
	slot = self.survival_cover_slot;
	if ( !isDefined( slot ) || ( isDefined( slot.released ) && slot.released ) || !isDefined( enemy ) || slot.enemy != enemy ||
		!in_range( slot.hide, enemy ) || !( self can_fire_from( slot.peek, enemy ) ) )
		return false;
	height = 64;
	if ( slot.crouch )
		height = 38;
	theirEye = enemy.origin + ( 0, 0, enemy getPlayerViewHeight() );
	target = enemy.origin + ( enemy getShootAtPos() - enemy.origin ) * 0.68;
	return self shielded( slot.hide, height, theirEye ) &&
		bulletTracePassed( slot.peek + ( 0, 0, 60 ), target, false, self );
}

release()
{
	slot = self.survival_cover_slot;
	if ( !isDefined( slot ) )
		return;
	slot.released = true;
	slot.owner = undefined;
	if ( isDefined( slot.entity_num ) )
		level.survival_cover_claims[slot.entity_num] = undefined;
	else
		level.survival_cover_claims[self getEntityNumber()] = undefined;
	self.survival_cover_slot = undefined;
	self notify( "survival_cover_released" );
}

release_on_death( slot, entNum )
{
	self endon( "survival_cover_released" );
	self waittill( "death" );
	if ( !isDefined( slot ) || ( isDefined( slot.released ) && slot.released ) )
		return;
	slot.released = true;
	slot.owner = undefined;
	if ( isDefined( level.survival_cover_claims[entNum] ) && level.survival_cover_claims[entNum] == slot )
		level.survival_cover_claims[entNum] = undefined;
}
