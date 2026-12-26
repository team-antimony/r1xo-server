// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	if ( codol_isModelMounted( "weapon_jammer_red" ) )
		precacheModel( "weapon_jammer_red" );
	precacheString( &"SURVIVAL_HELI_BUNKER_BUSTER_WARN" );
	level.survival_plus_emp_devices = ::disableElectronics;
}

track()
{
	switch ( self.survival_type )
	{
	case "gs_hacker":
		level thread hacker( self );
		break;
	case "scrambler":
		level thread scrambler( self );
		break;
	}
	if ( isDefined( self.survival_frag_weapon ) )
		self thread grenades();
}

highGround( wave, roster )
{
	tail = wave % 10;
	if ( tail == 6 )
		return roster;

	// Replace slots in the existing player-scaled budget. Dog and heavy
	// transport entries retain their local Unlimited cadence.
	specials = strTok( "scrambler emp chemical gs_assassin gs_hacker", " " );
	next = 0;
	foreach ( i, type in roster )
	{
		if ( i % 7 != 4 || maps\mp\gametypes\_survival::isCanine( type ) ||
			getSubStr( type, 0, 4 ) == "jug_" )
			continue;
		if ( next == 0 && ( tail == 0 || tail == 5 ) )
		{
			roster[i] = "gs_kingpin";
			if ( tail == 5 )
				roster[i] = "gs_hazmat";
		}
		else
			roster[i] = specials[next % specials.size];
		next++;
	}
	return roster;
}

reinforceGround( wave, roster, infantry )
{
	added = max( 1, int( roster.size * 0.10 + 0.5 ) );
	// Keep the signed objective roster and use the additional slots for the
	// Survival rotation, including units originally shipped with other maps.
	rotation = strTok( "armored martyrdom stormtrooper riotshield hazmat wolf_reg demolitionist wolf_splode gs_cowgirl jug_riotshield martyrdom_volatile sniper gs_assassin gs_hacker emp chemical scrambler gs_hazmat gs_kingpin jug_explosive", " " );
	specialist = rotation[( wave - 1 ) % rotation.size];
	if ( infantry == "dog_reg" )
		specialist = "wolf_reg";
	roster[roster.size] = specialist;
	for ( i = 1; i < added; i++ )
		roster[roster.size] = infantry;
	return roster;
}

highAir( wave, roster )
{
	if ( roster.size > 1 && ( wave % 10 == 0 || wave % 10 == 5 ) )
		roster[1] = "bunkerbuster_chopper";
	return roster;
}

bunkerbusterTargets()
{
	foreach ( heli in level.helis )
		if ( isDefined( heli ) && heli.health > 0 && isDefined( heli.survival_type ) &&
			heli.survival_type == "bunkerbuster_chopper" && isDefined( heli.survival_attack_warning ) &&
			isDefined( heli.survival_attack_target ) && heli.survival_attack_target == self )
			return true;
	return false;
}

disabled( actor )
{
	return isDefined( actor.survival_plus_electronics_until ) &&
		getTime() < actor.survival_plus_electronics_until;
}

disableElectronics()
{
	foreach ( actor in level.survival_live )
		if ( isDefined( actor ) && actor.health > 0 &&
			( actor.survival_type == "gs_hacker" || actor.survival_type == "scrambler" ) )
			actor.survival_plus_electronics_until = getTime() + 10000;
}

scrambler( actor )
{
	device = undefined;
	while ( !level.gameEnded && isDefined( actor ) && actor.health > 0 )
	{
		if ( disabled( actor ) && isDefined( device ) )
		{
			device delete();
			device = undefined;
			actor.survival_plus_jammer = undefined;
		}
		else if ( !disabled( actor ) && !isDefined( device ) )
		{
			device = spawn( "script_model", actor.origin );
			if ( codol_isModelMounted( "weapon_jammer_red" ) )
				device setModel( "weapon_jammer_red" );
			device notSolid();
			device linkTo( actor, "tag_origin", ( -9, 0, 36 ), ( 0, 0, 0 ) );
			// The stock client measures distance from the linked jammer entity.
			device makeScrambler( actor );
			actor.survival_plus_jammer = device;
		}
		wait 0.2;
	}
	if ( isDefined( device ) )
		device delete();
	if ( isDefined( actor ) )
		actor.survival_plus_jammer = undefined;
}

hackerTarget( actor )
{
	best = undefined;
	bestDistance = 1000 * 1000;
	foreach ( turret in level.turrets )
	{
		if ( !isDefined( turret ) || isDefined( turret.carriedBy ) || isDefined( turret.survival_plus_hacked ) )
			continue;
		range = distanceSquared( actor.origin, turret.origin );
		if ( range < bestDistance )
		{
			best = turret;
			bestDistance = range;
		}
	}
	foreach ( terminal in level.survival_plus_hack_terminals )
	{
		if ( !isDefined( terminal ) || isDefined( terminal.survival_plus_hacked ) )
			continue;
		range = distanceSquared( actor.origin, terminal.origin );
		if ( range < bestDistance )
		{
			best = terminal;
			bestDistance = range;
		}
	}
	return best;
}

hacker( actor )
{
	wait 1;
	while ( !level.gameEnded && isDefined( actor ) && actor.health > 0 )
	{
		target = undefined;
		if ( !disabled( actor ) )
			target = hackerTarget( actor );
		if ( !isDefined( target ) )
		{
			wait 0.75;
			continue;
		}

		actor.survival_plus_goal = target;
		actor.ignoreall = true;
		reachBy = getTime() + 6500;
		while ( !level.gameEnded && isDefined( actor ) && actor.health > 0 &&
			isDefined( target ) && !disabled( actor ) && getTime() < reachBy )
		{
			// Terminal model origins can sit inside their supporting brush.
			// Aim the reach test at the accessible equipment above the base.
			if ( distanceSquared( actor.origin, target.origin ) <= 110 * 110 &&
				bulletTracePassed( actor getEye(), target.origin + ( 0, 0, 36 ), false, target ) )
				break;
			actor setGoalPos( target.origin );
			wait 0.25;
		}
		if ( !isDefined( actor ) || actor.health <= 0 || level.gameEnded )
			break;
		actor.survival_plus_goal = undefined;
		actor maps\mp\gametypes\_survival_movement::resumePursuit();
		if ( !isDefined( target ) || disabled( actor ) || getTime() >= reachBy ||
			isDefined( target.survival_plus_hacked ) || isDefined( target.carriedBy ) )
		{
			wait 2;
			continue;
		}

		target.survival_plus_hacked = true;
		target setHacked( true );
		restoreAt = getTime() + 8000;
		codolPrintLn( "CoDOL survival Plus: hacker disabled " + target.classname );
		while ( !level.gameEnded && isDefined( actor ) && actor.health > 0 &&
			isDefined( target ) && !disabled( actor ) && getTime() < restoreAt )
			wait 0.2;
		if ( isDefined( target ) )
		{
			target.survival_plus_hacked = undefined;
			target setHacked( false );
			codolPrintLn( "CoDOL survival Plus: hacker target restored" );
		}
		wait 3;
	}
}

setHacked( hacked )
{
	if ( !isDefined( self.sentryType ) )
	{
		self maps\mp\gametypes\_survival_kiosk::setHacked( hacked );
		return;
	}
	if ( hacked )
	{
		self setMode( "sentry_offline" );
		self clearTargetEntity();
	}
	else if ( !isDefined( self.carriedBy ) && self.sentryType != "sam_turret" )
		self setMode( "sentry" );
}

grenades()
{
	self endon( "death" );
	level endon( "survival_over" );
	for ( ;; )
	{
		self waittill( "survival_special_grenade", missile, weapon );
		level thread grenadeImpact( missile, weapon );
	}
}

grenadeImpact( missile, weapon )
{
	level endon( "survival_over" );
	missile waittill( "explode", position );
	if ( !isDefined( position ) || level.gameEnded )
		return;
	if ( weapon == "emp_grenade_mp" )
	{
		foreach ( player in level.players )
			if ( player maps\mp\gametypes\_survival_laststand::standing() &&
				distanceSquared( player.origin, position ) <= 220 * 220 )
				player.survival_plus_emp_until = getTime() + 5500;
		foreach ( turret in level.turrets )
			if ( isDefined( turret ) && !isDefined( turret.carriedBy ) &&
				distanceSquared( turret.origin, position ) <= 220 * 220 &&
				!isDefined( turret.survival_plus_hacked ) )
				turret thread shortDeviceEMP();
		return;
	}
	if ( weapon == "tabun_gas_mp" && isDefined( level.survival_gas_fx ) && !codol_isPointInWater( position ) )
		level thread gasCloud( position, weapon );
}

shortDeviceEMP()
{
	self endon( "death" );
	level endon( "survival_over" );
	self.survival_plus_hacked = true;
	self setHacked( true );
	wait 5.5;
	self.survival_plus_hacked = undefined;
	self setHacked( false );
}

gasCloud( position, weapon )
{
	fx = spawnFX( level.survival_gas_fx, position );
	// The cloud can outlive the attacking soldier and its corpse slot.
	fx.survival_type = "chemical";
	triggerFX( fx );
	radiusSquared = level.survival_gas_radius * level.survival_gas_radius;
	for ( tick = 0; tick < level.survival_gas_duration && !level.gameEnded; tick++ )
	{
		foreach ( player in level.players )
			if ( player maps\mp\gametypes\_survival_laststand::standing() &&
				distanceSquared( player.origin, position ) <= radiusSquared &&
				bulletTracePassed( position + ( 0, 0, 8 ), player.origin + ( 0, 0, 40 ), false, player ) )
				player doDamage( 9, position, fx, fx, 0, "MOD_GAS", 0, weapon );
		wait 1;
	}
	if ( isDefined( fx ) )
		fx delete();
}
