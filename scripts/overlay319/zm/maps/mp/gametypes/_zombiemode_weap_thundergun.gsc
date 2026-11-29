// Ray Gun is ZOMBIE_RAY_GUN; the reported shockwave cannon is THUNDERGUN.
// Build164's four map zones author both thunderguns with zero direct/splash
// damage. The missing weapon_fired consumer, rather than WeaponDef damage,
// must apply their forward cylinder. Evidence: artifacts/zm-thundergun-20261026.
//
// Reference: stock BO1 maps/_zombiemode_weap_thundergun.gsc in
// https://github.com/SyndiShanX/COD-GSC-Source/tree/main/BO1-GSC/maps
// Keep its 180 radius, 480 lethal range and 1200 outer range. Stock's 75
// "gib_damage" variable is unused: knockdown actually calls 15 damage twice.
// Damage keeps the normal actor callbacks and kill attribution. The requested
// no-launch behavior uses NO_KNOCKBACK for every hit, including far-hit kills;
// neither T5 fling/knockdown hooks nor native explosive corpse impulse apply.

init()
{
	if ( !codol_isWeaponMounted( "thundergun_zm" ) )
		return;
	level thread on_player_connect();
}

is_thundergun( weapon )
{
	if ( !isDefined( weapon ) )
		return false;
	base = codol_getWeaponBaseName( weapon );
	return base == "thundergun_zm" || base == "thundergun_upgraded_zm";
}

on_player_connect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread watch_fire();
	}
}

watch_fire()
{
	self endon( "disconnect" );
	// Keep one watcher through deaths/revives. The native notify supplies the
	// committed shot's name; a subsequent switch cannot change its identity.
	for ( ;; )
	{
		self waittill( "weapon_fired", weapon );
		if ( isAlive( self ) && is_thundergun( weapon ) )
			self fired( weapon );
	}
}

// Squared radial distance to the forward segment, plus spherical outer range,
// is stock's PointOnSegmentNearestToPoint test without a missing builtin.
in_cylinder( view, forward, position )
{
	delta = position - view;
	distance_sq = vectorDot( delta, delta );
	along = vectorDot( delta, forward );
	return along >= 0 && distance_sq <= 1200 * 1200 &&
		distance_sq - along * along <= 180 * 180;
}

fired( weapon )
{
	if ( !is_thundergun( weapon ) || !isAlive( self ) )
		return;
	// Build164 has no GetWeaponMuzzlePoint/GetWeaponForwardDir. getEye is a
	// retained fixed origin+40 query; use the actual stance height instead.
	view = self view_origin();
	forward = anglesToForward( self getPlayerAngles() );
	targets = [];
	for ( i = 0; i < level.zombies.size; i++ )
	{
		zombie = level.zombies[ i ];
		if ( !isDefined( zombie ) || !isAlive( zombie ) )
			continue;
		// Same safe centroid convention as the existing Tesla/Eel modules.
		position = zombie.origin + ( 0, 0, 40 );
		if ( !in_cylinder( view, forward, position ) ||
			!zombie damageConeTrace( view, self ) )
			continue;
		targets[ targets.size ] = zombie;
	}
	// Select first: death callbacks may remove entries from level.zombies.
	// These arrays belong to this shot, so simultaneous players cannot share
	// or overwrite one another's victims or kill attribution.
	for ( i = 0; i < targets.size; i++ )
	{
		zombie = targets[ i ];
		if ( !isDefined( zombie ) || !isAlive( zombie ) )
			continue;
		lethal = distanceSquared( view, zombie.origin + ( 0, 0, 40 ) ) < 480 * 480;
		zombie apply_damage( self, weapon, lethal );
	}
}

apply_damage( player, weapon, lethal )
{
	if ( lethal )
	{
		self doDamage( self.health + 666, player.origin, player, player,
			0, "MOD_PROJECTILE", level.iDFLAGS_NO_KNOCKBACK, weapon );
		return;
	}
	self doDamage( 15, player.origin, player, player,
		0, "MOD_PROJECTILE", level.iDFLAGS_NO_KNOCKBACK, weapon );
	if ( isDefined( self ) && isAlive( self ) )
		self doDamage( 15, player.origin, player, player,
			0, "MOD_PROJECTILE", level.iDFLAGS_NO_KNOCKBACK, weapon );
}

view_origin()
{
	return self.origin + ( 0, 0, self getPlayerViewHeight() );
}
