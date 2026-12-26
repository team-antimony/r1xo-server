// SPDX-License-Identifier: AGPL-3.0-or-later
// Bind the addon entities only. The MP initializers also own unrelated toys,
// vehicles and shellshock, and barrel_mp is not in the Zhunt weapon set.
init()
{
	foreach ( barrel in getEntArray( "explodable_barrel", "targetname" ) )
	{
		if ( barrel.classname != "script_model" ) continue;
		if ( !isDefined( level.zhunt_barrel_fx ) )
		{
			level.zhunt_barrel_fx = loadFx( "props/barrelexp" );
			precacheModel( "com_barrel_piece" );
		}
		barrel arm( 150, false );
	}

	foreach ( truck in getEntArray( "destructible_vehicle", "targetname" ) )
	{
		if ( truck.classname != "script_model" || truck.model != "vehicle_mack_truck_short_white_destructible" )
			continue;
		if ( !isDefined( level.zhunt_truck_fx ) )
		{
			level.zhunt_truck_fx = loadFx( "explosions/propane_large_exp" );
			precacheModel( "vehicle_mack_truck_short_white_destroy" );
		}
		truck truckClips( false );
		// Chapter Mack trucks use 350 HP. Other modes use a different vehicle pool.
		truck arm( 350, true );
	}
}

truckClips( wreck )
{
	if ( !isDefined( self.target ) ) return;
	foreach ( clip in getEntArray( self.target, "targetname" ) )
	{
		if ( clip.classname != "script_brushmodel" || !isDefined( clip.script_destruct_collision ) ) continue;
		if ( clip.script_destruct_collision == "post" )
		{
			if ( wreck ) clip solid();
			else clip notSolid();
		}
		else if ( wreck && clip.script_destruct_collision == "pre" )
			clip delete();
	}
}

arm( hp, truck )
{
	self.zhunt_truck_prop = truck;
	self.health = hp;
	self setCanDamage( true );
	self codol_setDamageCallback( ::hit );
}

hit( amount, attacker, direction, point, mod, model, tag, part, flags, weapon )
{
	// The native callback observes every hit after G_Damage deducted health.
	if ( !level.zhunt_started || level.gameEnded || level.zhunt_stage_finished || level.zhunt_travelling ||
	     mod == "MOD_MELEE" || mod == "MOD_IMPACT" )
	{
		self.health += amount;
		return;
	}
	if ( self.health > 0 ) return;
	self setCanDamage( false );
	self codol_setDamageCallback( undefined );
	// Finish the native hit before changing the model or igniting neighbours.
	self thread explode( attacker );
}

explode( attacker )
{
	wait( 0.05 );
	if ( level.gameEnded || level.zhunt_stage_finished || level.zhunt_travelling ) return;
	if ( self.zhunt_truck_prop )
	{
		// Mack's tag, wreck, effect and MP blast from _destructible_types.
		origin = self getTagOrigin( "tag_death_fx" );
		self truckClips( true );
		self setModel( "vehicle_mack_truck_short_white_destroy" );
		playFx( level.zhunt_truck_fx, origin );
		self playSound( "mack_truck_explode" );
		self radiusDamage( origin, 512, 400, 100, attacker, "MOD_EXPLOSIVE", "zhunt_detonate_mp" );
		return;
	}

	// The linked brush is centred even on barrels placed on their side.
	origin = self.origin + anglesToUp( self.angles ) * 22;
	if ( isDefined( self.target ) )
	{
		clip = getEnt( self.target, "targetname" );
		if ( isDefined( clip ) && clip.classname == "script_brushmodel" )
		{
			origin = clip.origin;
			clip delete();
		}
	}
	self setModel( "com_barrel_piece" );
	self notSolid();
	playFx( level.zhunt_barrel_fx, origin - ( 0, 0, 12 ) );
	self playSound( "explo_metal_rand" );
	self radiusDamage( origin + ( 0, 0, 7 ), 250, 250, 1, attacker, "MOD_EXPLOSIVE", "zhunt_detonate_mp" );
}
