// Clean-room Survival Attack Choppers (chopper / missile_chopper) and air entry routes.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	precacheModel( "vehicle_little_bird_armed" );
	precacheVehicle( "littlebird_mp" );
	level.r1xo_air_crash_fx = loadFX( "explosions/helicopter_explosion_secondary_small" );
	level.r1xo_air_starts = [];
	level.r1xo_air_goals = [];

	if ( isDefined( level.struct ) )
	{
		for ( i = 0; i < level.struct.size; i++ )
		{
			node = level.struct[ i ];
			if ( !isDefined( node ) || !isDefined( node.targetname ) )
				continue;
			if ( node.targetname == "heli_start" || node.targetname == "heli_loop_start" )
				level.r1xo_air_starts[ level.r1xo_air_starts.size ] = node;
			else if ( node.targetname == "heli_dest" || node.targetname == "heli_crash_start" )
				level.r1xo_air_goals[ level.r1xo_air_goals.size ] = node;
		}
	}
}

buildFallbackOrigin( base, yaw, dist, height )
{
	dir = anglesToForward( ( 0, yaw, 0 ) );
	return ( base[ 0 ] + dir[ 0 ] * dist, base[ 1 ] + dir[ 1 ] * dist, base[ 2 ] + height );
}

airEntryRoute( player )
{
	center = ( 0, 0, 0 );
	if ( isDefined( player ) && isDefined( player.origin ) )
		center = player.origin;
	else if ( isDefined( level.mapCenter ) )
		center = level.mapCenter;

	route = spawnStruct();
	if ( level.r1xo_air_starts.size > 0 )
	{
		route.start = level.r1xo_air_starts[ randomInt( level.r1xo_air_starts.size ) ];
	}
	else
	{
		yaw = randomInt( 360 );
		s = spawnStruct();
		s.origin = buildFallbackOrigin( center, yaw, 2200, 950 );
		s.angles = ( 0, ( yaw + 180 ) % 360, 0 );
		route.start = s;
	}

	if ( level.r1xo_air_goals.size > 0 )
	{
		route.goal = level.r1xo_air_goals[ randomInt( level.r1xo_air_goals.size ) ];
	}
	else
	{
		g = spawnStruct();
		g.origin = ( center[ 0 ] + randomFloatRange( -320, 320 ), center[ 1 ] + randomFloatRange( -320, 320 ), center[ 2 ] + 620 );
		g.angles = ( 0, randomInt( 360 ), 0 );
		route.goal = g;
	}
	return route;
}

pickPatrolPoint( heli, anchor )
{
	if ( level.r1xo_air_goals.size > 1 )
	{
		best = level.r1xo_air_goals[ randomInt( level.r1xo_air_goals.size ) ];
		return best.origin;
	}
	yaw = randomInt( 360 );
	rad = randomFloatRange( 280, 620 );
	return buildFallbackOrigin( anchor, yaw, rad, randomFloatRange( 520, 720 ) );
}

chopperFireWeapon( type )
{
	if ( type == "missile_chopper" && codol_isWeaponMounted( "rpg_mp" ) )
		return "rpg_mp";
	if ( codol_isWeaponMounted( "m240_mp" ) )
		return "m240_mp";
	if ( codol_isWeaponMounted( "mp5k_mp" ) )
		return "mp5k_mp";
	return "ak47_mp";
}

spawnChopper( type, wave )
{
	if ( !isDefined( type ) || type == "" )
		type = "chopper";

	player = maps\mp\gametypes\_survival::nearestPlayer( ( 0, 0, 0 ), true );
	route = airEntryRoute( player );
	if ( !isDefined( route ) || !isDefined( route.start ) )
		return undefined;

	heli = spawnVehicle( "vehicle_little_bird_armed", "r1xo_survival_chopper", "littlebird_mp", route.start.origin, route.start.angles );
	if ( !isDefined( heli ) )
		return undefined;

	heli setVehicleTeam( "axis" );
	heli setYawSpeed( 90, 60, 60 );
	heli.survival_type = type;
	heli.survival_is_aircraft = true;
	heli.health = 1200;
	if ( type == "missile_chopper" )
		heli.health = 1800;
	if ( isDefined( level.coop_survival_hero ) && level.coop_survival_hero )
		heli.health = int( heli.health * 1.35 );
	heli.maxhealth = heli.health;
	if ( isDefined( level.coop_survival_endless ) && level.coop_survival_endless && isDefined( level.survival_wave_count ) && wave > level.survival_wave_count )
		heli maps\mp\gametypes\_survival_endless::scaleHealth( wave, type );

	heli maps\mp\killstreaks\_helicopter::addToHeliList();
	heli maps\mp\gametypes\_survival::addRadar( "hud_fofbox_hostile_vehicle", false );

	level.survival_enemies[ level.survival_enemies.size ] = heli;
	level.survival_live[ heli getEntityNumber() ] = heli;
	level.survival_remaining++;

	heli thread watchChopperDeath( type );
	heli thread chopperPatrolAndAttack( type, route.goal.origin );
	codolprintln( "CoDOL survival: spawned attack " + type + " for wave " + wave + " (hp=" + heli.health + ")" );
	return heli;
}

chopperFireSalvo( target, weapon, isMissile )
{
	muzzle = self.origin - ( 0, 0, 48 );
	aim = target getShootAtPos();
	if ( !bulletTracePassed( muzzle, aim, false, self ) )
		return;

	rounds = 4;
	delay = 0.14;
	spread = 42;
	if ( isMissile )
	{
		rounds = 2;
		delay = 0.65;
		spread = 56;
	}
	for ( s = 0; s < rounds; s++ )
	{
		if ( !isDefined( self ) || self.health <= 0 || !target maps\mp\gametypes\_survival::combatStanding() )
			return;
		jitter = ( randomFloatRange( 0 - spread, spread ), randomFloatRange( 0 - spread, spread ), randomFloatRange( -24, 24 ) );
		magicBullet( weapon, self.origin - ( 0, 0, 48 ), target getShootAtPos() + jitter, self );
		if ( s + 1 < rounds )
			wait( delay );
	}
}

chopperPatrolAndAttack( type, firstGoal )
{
	self endon( "death" );
	level endon( "game_ended" );
	level endon( "survival_over" );

	isMissile = ( type == "missile_chopper" );
	weapon = chopperFireWeapon( type );
	self vehicle_setSpeed( 85, 45 );
	self setVehGoalPos( firstGoal, 1 );
	wait( 3.0 );

	for ( ;; )
	{
		target = maps\mp\gametypes\_survival::nearestPlayer( self.origin, true );
		anchor = firstGoal;
		if ( isDefined( target ) )
			anchor = target.origin;

		goal = pickPatrolPoint( self, anchor );
		self vehicle_setSpeed( 55, 35 );
		self setVehGoalPos( goal, 1 );

		if ( isDefined( target ) && target maps\mp\gametypes\_survival::combatStanding() )
		{
			dir = vectorToAngles( target.origin - self.origin );
			self setGoalYaw( dir[ 1 ] );
		}

		wait( 2.2 );
		if ( !isDefined( self ) || self.health <= 0 )
			return;

		target = maps\mp\gametypes\_survival::nearestPlayer( self.origin, true );
		if ( isDefined( target ) && target maps\mp\gametypes\_survival::combatStanding() )
			self chopperFireSalvo( target, weapon, isMissile );
		wait( 2.0 );
	}
}

watchChopperDeath( type )
{
	entNum = self getEntityNumber();
	self waittill( "death", attacker, damage, sMeansOfDeath, sWeapon );

	if ( isDefined( level.survival_live ) )
		level.survival_live[ entNum ] = undefined;
	if ( level.survival_remaining > 0 )
		level.survival_remaining--;

	self maps\mp\gametypes\_survival::removeRadar();
	maps\mp\killstreaks\_helicopter::removeFromHeliList( entNum );

	if ( isDefined( level.r1xo_air_crash_fx ) && isDefined( self.origin ) )
		playFX( level.r1xo_air_crash_fx, self.origin );

	if ( isDefined( attacker ) && isPlayer( attacker ) && isDefined( attacker.survival_cash ) )
	{
		bounty = 500;
		if ( type == "missile_chopper" )
			bounty = 750;
		cashEarned = attacker maps\mp\gametypes\_survival_economy::creditKill( bounty, "none", sWeapon, sMeansOfDeath );
		attacker codol_publishSurvivalWallet( attacker.survival_cash, -1 );
		attacker thread maps\mp\gametypes\_survival_economy::showKillReward( cashEarned, bounty );
		attacker.kills++;
		attacker.score += bounty;
		maps\mp\gametypes\_survival_medals::aircraftDestroyed( attacker );
	}

	if ( isDefined( self ) )
		self delete();
}
