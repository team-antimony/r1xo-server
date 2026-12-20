// Overlay of common_scripts/_destructible.gsc for codoMP_319:
// Plays idle loop animations on caged chickens (toy_chicken*) via 3.19's
// destructibles animtree while keeping the whole-entity damage/explosion model.
// Vehicle wrecks retain their entity and collision; toys/chickens keep
// their existing hide-on-explode behavior.

#include common_scripts\utility;

#using_animtree( "destructibles" );

init()
{
	level.destructible_carfx = LoadFX( "explosions/small_vehicle_explosion" );
	level.destructible_toyfx = LoadFX( "explosions/small_vehicle_explosion" );
	level.destructibleSpawnedEnts = [];

	PrecacheMpAnim( "chicken_cage_loop_01" );
	PrecacheMpAnim( "chicken_cage_loop_02" );
	level._destructible_chicken_anims = [];
	level._destructible_chicken_anims[ 0 ] = %chicken_cage_loop_01;
	level._destructible_chicken_anims[ 1 ] = %chicken_cage_loop_02;

	thread find_destructibles();
}

	find_destructibles()
	{
		// getEntArray() spawns the MapEnts script_model rows as live entities
		vehicles = GetEntArray( "destructible_vehicle", "targetname" );
		foreach ( vehicle in vehicles )
			vehicle setup_destructibles();

		toys = GetEntArray( "destructible_toy", "targetname" );
		foreach ( toy in toys )
			toy setup_destructibles();
	}

is_chicken_destructible()
{
	if ( isDefined( self.destructible_type ) )
	{
		if ( self.destructible_type == "toy_chicken" ||
		     self.destructible_type == "toy_chicken_white" ||
		     self.destructible_type == "toy_chicken_black_white" )
			return true;
	}
	if ( isDefined( self.model ) )
	{
		if ( self.model == "chicken" ||
		     self.model == "chicken_white" ||
		     self.model == "chicken_black_white" )
			return true;
	}
	return false;
}

setup_destructibles( cached )
{
	if ( isDefined( self.destructible_setup_done ) )
		return;
	self.destructible_setup_done = true;

	self.destructible_is_vehicle = ( self.targetname == "destructible_vehicle" );
	if ( self.destructible_is_vehicle )
	{
		self.destructible_wreck_model = wreck_model_for_type( self.destructible_type );
		if ( isDefined( self.destructible_wreck_model ) )
			PrecacheModel( self.destructible_wreck_model );
	}
	self.destructible_is_chicken = self is_chicken_destructible();
	self.maxhealth = health_for( self.destructible_type, self.destructible_is_vehicle, self.destructible_is_chicken );
	self.health = self.maxhealth;
	self.exploded = false;

	if ( self.destructible_is_chicken )
	{
		if ( RandomInt( 2 ) == 0 )
			self ScriptModelPlayAnim( "chicken_cage_loop_01" );
		else
			self ScriptModelPlayAnim( "chicken_cage_loop_02" );
	}

	self SetCanDamage( true );
	self thread destructible_think();
}

health_for( type, isVehicle, isChicken )
{
	if ( isDefined( isChicken ) && isChicken )
		return 25;
	if ( isDefined( isVehicle ) && isVehicle )
		return 350;
	return 120;
}

// Model naming families and exceptions are observed in the mounted
// common_scripts/_destructible_types metadata. Resolve only real 3.19
// assets; do not publish an invented model name to the client.
wreck_model_for_type( type )
{
	if ( !isDefined( type ) )
		return undefined;

	switch ( type )
	{
		case "vehicle_bm21_cover":
			return "vehicle_bm21_mobile_cover_dstry";
		case "vehicle_bm21_mobile_bed":
			return "vehicle_bm21_mobile_bed_dstry";
		case "vehicle_mig29_landed":
			return "vehicle_mig29_v2_dest";
		case "vehicle_moving_truck":
			return "vehicle_moving_truck_dst";
		case "vehicle_policecar":
			return "vehicle_policecar_lapd_destroy";
		case "vehicle_suburban_beige":
			return "vehicle_suburban_destroyed_beige";
		case "vehicle_suburban_dull":
			return "vehicle_suburban_destroyed_dull";
		case "vehicle_suburban_red":
			return "vehicle_suburban_destroyed_red";
		case "vehicle_taxi":
			return "vehicle_taxi_yellow_destroy";
		case "vehicle_uaz_fabric":
			return "vehicle_uaz_fabric_dsr";
		case "vehicle_uaz_hardtop":
			return "vehicle_uaz_hardtop_dsr";
		case "vehicle_uaz_open":
			return "vehicle_uaz_open_dsr";
	}

	model = type + "_destroyed";
	if ( codol_isModelMounted( model ) )
		return model;
	model = type + "_destroy";
	if ( codol_isModelMounted( model ) )
		return model;
	return undefined;
}

destructible_think()
{
	while ( 1 )
	{
		self waittill( "damage", amount, attacker, direction_vec, point, type );

		if ( !isDefined( amount ) )
			amount = 100;
		if ( self.exploded )
			continue;

		// G_Damage has already removed `amount` from the native health.
		// Do not subtract it a second time (that made the 350-health
		// vehicles survive a frag and made every bullet deal double).
		// Explosive splash gets the vehicle/toy damage bias that the
		// one-shot-rate destructible tables apply in retail.
		if ( getDamageType( type ) == "splash" )
			self.health = self.health - amount * 3;

		if ( self.health <= 0 )
		{
			self destructible_explode( attacker );
			return;
		}
	}
}

destructible_explode( attacker )
{
	if ( self.exploded )
		return;
	self.exploded = true;

	fxOrigin = self.origin;

	if ( isDefined( self.destructible_is_chicken ) && self.destructible_is_chicken )
	{
		self PlaySound( "animal_chicken_death" );
		self notify( "death" );
		self NotSolid();
	self Hide();
		return;
	}

	if ( self.destructible_is_vehicle )
		fx = level.destructible_carfx;
	else
		fx = level.destructible_toyfx;
	PlayFX( fx, fxOrigin );

	sndAlias = "car_explode";
	if ( isDefined( self.sound_csv_include ) )
		sndAlias = self.sound_csv_include;
	self PlaySound( sndAlias );

	if ( self.destructible_is_vehicle )
		RadiusDamage( fxOrigin, 300, 200, 75, attacker );
	else
		RadiusDamage( fxOrigin, 128, 90, 25, attacker );

	self notify( "death" );

	if ( self.destructible_is_vehicle )
	{
		// Keep the authored entity/transform and a solid wreck, rather
		// than removing the vehicle from both rendering and traces.
		self SetCanDamage( false );
		if ( !isDefined( self.destructible_wreck_model ) )
			self.destructible_wreck_model = wreck_model_for_type( self.destructible_type );
		if ( isDefined( self.destructible_wreck_model ) )
			self SetModel( self.destructible_wreck_model );
		self Show();
		self Solid();
		self notify( "exploded" );
	}
	else
	{
		self NotSolid();
		self Hide();
	}
}

force_explosion()
{
	if ( !isDefined( self.destructible_is_vehicle ) )
		self.destructible_is_vehicle = ( self.targetname == "destructible_vehicle" );
	if ( !isDefined( self.exploded ) )
		self.exploded = false;
	self destructible_explode( undefined );
}

disable_explosion()
{
	self.dontAllowExplode = true;
}

precache_destructibles()
{
}

add_destructible_fx()
{
}

cleanupVars()
{
}

getDamageType( type )
{
	if ( !isdefined( type ) )
		return "unknown";

	type = ToLower( type );
	switch( type )
	{
		case "mod_melee":
		case "mod_crush":
		case "melee":
			return "melee";
		case "mod_pistol_bullet":
		case "mod_rifle_bullet":
		case "bullet":
			return "bullet";
		case "mod_grenade":
		case "mod_grenade_splash":
		case "mod_projectile":
		case "mod_projectile_splash":
		case "mod_explosive":
		case "splash":
			return "splash";
		case "mod_impact":
			return "impact";
		case "unknown":
			return "unknown";
		default:
			return "unknown";
	}
}
