// SPDX-License-Identifier: AGPL-3.0-or-later
// ZHUNT enemies are actors. The guided rocket is a script model with its
// own hitbox, outside the multiplayer missile and player radar systems.
init()
{
	level.zhunt_trophy_fx = loadFX( "code/trophy_flash" );
	foreach ( model in strTok( "mp_trophy_system mp_trophy_system_silver mp_trophy_system_bluing mp_trophydisco_system weapon_jammer", " " ) )
		precacheModel( model );
	level.zhunt_lures = [];
}

deploy( owner, weapon, kind )
{
	self endon( "death" );
	self waittill( "stationary" );
	if ( !isDefined( owner ) || !maps\mp\gametypes\_zhunt_equipment::active() )
	{
		self delete();
		return;
	}
	if ( kind == "lure" )
	{
		// Keep the live projectile so its native explosion ends attraction.
		self.zhunt_lure_until = getTime() + 10000;
		level.zhunt_lures[owner getEntityNumber()] = self;
		if ( weapon == "decoy_mp" )
		{
			wait 10;
			self delete();
		}
		return;
	}
	if ( kind == "trophy" )
	{
		model = "mp_trophy_system";
		if ( weapon == "silver_trophy_mp" ) model = "mp_trophy_system_silver";
		if ( weapon == "trophybluing_mp" ) model = "mp_trophy_system_bluing";
		if ( weapon == "trophydisco_mp" ) model = "mp_trophydisco_system";
	}
	else model = "weapon_jammer";
	device = spawn( "script_model", self.origin );
	device.angles = ( 0, self.angles[1], 0 );
	device setModel( model );
	if ( kind == "trophy" )
	{
		if ( isDefined( owner.zhunt_trophy ) ) owner.zhunt_trophy delete();
		owner.zhunt_trophy = device;
		device.zhunt_charges = 2;
		if ( weapon == "trophydisco_mp" ) device.zhunt_charges = 3;
	}
	else
	{
		// Friendly-only team: never jam the squad's own radar.
		if ( isDefined( owner.zhunt_scrambler ) ) owner.zhunt_scrambler delete();
		owner.zhunt_scrambler = device;
	}
	device thread lifetime( owner, kind );
	self delete();
}

lifetime( owner, kind )
{
	self endon( "death" );
	while ( isDefined( owner ) && maps\mp\gametypes\_zhunt_equipment::active() )
	{
		wait 3;
		if ( kind == "jammer" ) self playSound( "scrambler_beep" );
	}
	self delete();
}

pursueLure()
{
	if ( self.zhunt_parts.size || isDefined( self.zhunt_elite ) ) return false;
	best = undefined;
	dist = 1536 * 1536;
	foreach ( lure in level.zhunt_lures )
	{
		if ( !isDefined( lure ) || getTime() >= lure.zhunt_lure_until ) continue;
		d = distanceSquared( self.origin, lure.origin );
		if ( d >= dist ) continue;
		best = lure;
		dist = d;
	}
	if ( !isDefined( best ) )
	{
		if ( isDefined( self.zhunt_lured ) )
		{
			self.ignoreall = false;
			self.zhunt_lure = undefined;
			self.zhunt_lured = undefined;
		}
		return false;
	}
	if ( !isDefined( self.zhunt_lured ) )
	{
		if ( self.ignoreall ) return false;
		self.ignoreall = true;
		self.favoriteenemy = undefined;
		self.zhunt_lured = true;
	}
	self.zhunt_lure = best;
	self.zhunt_target = undefined;
	self setGoalPos( best.origin );
	return true;
}

intercept( missile, hitbox )
{
	foreach ( player in level.players )
	{
		device = player.zhunt_trophy;
		if ( !isDefined( device ) ) continue;
		point = device.origin + ( 0, 0, 24 );
		if ( distanceSquared( point, missile.origin ) > 200 * 200 ) continue;
		trace = bulletTrace( point, missile.origin, false, device );
		if ( trace["fraction"] < 1 && ( !isDefined( trace["entity"] ) || trace["entity"] != hitbox ) ) continue;
		playFX( level.zhunt_trophy_fx, point );
		device playSound( "trophy_fire" );
		device.zhunt_charges--;
		if ( !device.zhunt_charges ) device delete();
		missile.zhunt_interceptor = player;
		return true;
	}
	return false;
}
