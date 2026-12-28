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
	self.destructible_is_chicken = self is_chicken_destructible();
	self.maxhealth = health_for( self.destructible_type, self.destructible_is_vehicle, self.destructible_is_chicken );
	self.health = self.maxhealth;
	self.destructible_is_explosive = is_explosive_destructible( self.destructible_type, self.destructible_is_vehicle );
	self.destructible_final_model = final_model_for( self.destructible_type, self.destructible_is_vehicle );
	if ( isDefined( self.destructible_final_model ) )
		PrecacheModel( self.destructible_final_model );
	self.exploded = false;

	if ( self.destructible_is_chicken )
	{
		if ( RandomInt( 2 ) == 0 )
			self ScriptModelPlayAnim( "chicken_cage_loop_01" );
		else
			self ScriptModelPlayAnim( "chicken_cage_loop_02" );
	}

	if ( isDefined( self.target ) )
		self thread setup_collision_brushes();

	self SetCanDamage( true );
	self thread destructible_think();
}

setup_collision_brushes()
{
	linked = GetEntArray( self.target, "targetname" );
	for ( i = 0; i < linked.size; i++ )
	{
		brush = linked[ i ];
		if ( !isDefined( brush ) || !isDefined( brush.script_destruct_collision ) )
			continue;

		if ( brush.script_destruct_collision == "pre" )
			self thread watch_pre_collision_brush( brush );
		else if ( brush.script_destruct_collision == "post" )
			self thread watch_post_collision_brush( brush );
	}
}

watch_pre_collision_brush( brush )
{
	self waittill( "exploded" );
	if ( isDefined( brush ) )
		brush Delete();
}

watch_post_collision_brush( brush )
{
	brush NotSolid();
	self waittill( "exploded" );
	waittillframeend;
	if ( isDefined( brush ) )
		brush Solid();
}

health_for( type, isVehicle, isChicken )
{
	if ( isDefined( isChicken ) && isChicken )
		return 25;
	if ( isDefined( isVehicle ) && isVehicle )
		return 1250;
	switch ( type )
	{
		case "toy_wall_fan":
			return 150;
		case "toy_filecabinet":
			return 120;
		case "toy_electricbox4":
			return 150;
		case "toy_airconditioner":
			return 300;
		case "toy_light_ceiling_fluorescent":
			return 150;
		case "toy_tubetv_tv1":
		case "toy_tubetv_tv2":
		case "toy_tv_flatscreen_01":
		case "toy_tv_flatscreen_02":
		case "toy_tv_flatscreen_wallmount_01":
		case "toy_tv_flatscreen_wallmount_02":
		case "toy_tv_flatscreen_wallmount_02_static":
			return 1;
	}
	return 120;
}

is_explosive_destructible( type, isVehicle )
{
	if ( isDefined( isVehicle ) && isVehicle )
		return true;
	switch ( type )
	{
		case "toy_wall_fan":
		case "toy_filecabinet":
			return false;
	}
	return true;
}

final_model_for( type, isVehicle )
{
	if ( isDefined( isVehicle ) && isVehicle )
		return wreck_model_for_type( type );

	model = toy_final_model_for( type );
	if ( !isDefined( model ) )
		model = toy_final_model_extra_for( type );
	if ( isDefined( model ) && codol_isModelMounted( model ) )
		return model;
	return undefined;
}

toy_final_model_for( type )
{
	switch ( type )
	{
		case "toy_wall_fan":
			return "cs_wallfan1_dmg";
		case "toy_filecabinet":
			return "com_filecabinetblackclosed_des";
		case "toy_tubetv_tv1":
			return "com_tv1_d";
		case "toy_tubetv_tv2":
			return "com_tv2_d";
		case "toy_tv_flatscreen_wallmount_01":
			return "ma_flatscreen_tv_wallmount_broken_01";
		case "toy_tv_flatscreen_wallmount_02":
		case "toy_tv_flatscreen_wallmount_02_static":
			return "ma_flatscreen_tv_wallmount_broken_02";
		case "toy_electricbox2":
			return "me_electricbox2_dest";
		case "toy_electricbox4":
			return "me_electricbox4_dest";
		case "toy_airconditioner":
			return "com_ex_airconditioner_dam";
		case "toy_light_ceiling_fluorescent":
			return "me_lightfluohang_double_destroyed";
		case "toy_light_ceiling_fluorescent_single":
			return "me_lightfluohang_single_destroyed";
		case "toy_propane_tank02":
			if ( codol_isModelMounted( "com_propane_tank02_des" ) )
				return "com_propane_tank02_des";
			return "com_propane_tank02_DES";
		case "toy_propane_tank02_small":
			if ( codol_isModelMounted( "com_propane_tank02_small_des" ) )
				return "com_propane_tank02_small_des";
			return "com_propane_tank02_small_DES";
	}
	return undefined;
}

toy_final_model_extra_for( type )
{
	switch ( type )
	{
		case "toy_copier":
			return "prop_photocopier_destroyed";
		case "toy_oxygen_tank_01":
			return "machinery_oxygen_tank01_des";
		case "toy_oxygen_tank_02":
			return "machinery_oxygen_tank02_des";
		case "destructible_electrical_transformer_large":
			return "com_electrical_transformer_large_des";
		case "toy_trashbin_01":
			return "com_trashbin01_dmg";
		case "toy_trashbin_02":
			return "com_trashbin02_dmg";
		case "toy_recyclebin_01":
			return "com_recyclebin01_dmg";
		case "toy_trashcan_metal_closed":
			return "com_trashcan_metal_closed_dmg";
		case "toy_generator":
		case "toy_generator_on":
			return "machinery_generator_des";
		case "toy_firehydrant":
			return "com_firehydrant_dest";
		case "toy_newspaper_stand_red":
			return "ma_newsstand_red_dest";
		case "toy_newspaper_stand_blue":
			return "ma_newsstand_blue_dest";
	}
	return undefined;
}

blast_radius_for( type, isVehicle )
{
	if ( isDefined( isVehicle ) && isVehicle )
		return 250;
	switch ( type )
	{
		case "toy_wall_fan":
		case "toy_filecabinet":
			return 0;
		case "toy_tubetv_tv1":
		case "toy_tubetv_tv2":
			return 9;
		case "toy_tv_flatscreen_01":
		case "toy_tv_flatscreen_02":
		case "toy_tv_flatscreen_wallmount_01":
		case "toy_tv_flatscreen_wallmount_02":
		case "toy_tv_flatscreen_wallmount_02_static":
			return 10;
		case "toy_electricbox4":
		case "toy_airconditioner":
			return 32;
		case "toy_light_ceiling_fluorescent":
			return 64;
		case "toy_propane_tank02":
			return 600;
		case "toy_propane_tank02_small":
			return 400;
	}
	return 128;
}

blast_max_for( type, isVehicle )
{
	if ( isDefined( isVehicle ) && isVehicle )
		return 300;
	switch ( type )
	{
		case "toy_tubetv_tv1":
		case "toy_tubetv_tv2":
		case "toy_tv_flatscreen_01":
		case "toy_tv_flatscreen_02":
		case "toy_tv_flatscreen_wallmount_01":
		case "toy_tv_flatscreen_wallmount_02":
		case "toy_tv_flatscreen_wallmount_02_static":
			return 3;
		case "toy_electricbox4":
		case "toy_airconditioner":
			return 48;
		case "toy_light_ceiling_fluorescent":
			return 80;
		case "toy_propane_tank02":
			return 300;
		case "toy_propane_tank02_small":
			return 100;
	}
	return 90;
}

blast_min_for( type, isVehicle )
{
	if ( isDefined( isVehicle ) && isVehicle )
		return 50;
	switch ( type )
	{
		case "toy_tubetv_tv1":
		case "toy_tubetv_tv2":
		case "toy_tv_flatscreen_01":
		case "toy_tv_flatscreen_02":
		case "toy_tv_flatscreen_wallmount_01":
		case "toy_tv_flatscreen_wallmount_02":
		case "toy_tv_flatscreen_wallmount_02_static":
			return 3;
		case "toy_electricbox4":
		case "toy_airconditioner":
			return 32;
		case "toy_light_ceiling_fluorescent":
			return 40;
		case "toy_propane_tank02":
			return 32;
		case "toy_propane_tank02_small":
			return 32;
	}
	return 25;
}

splash_bias_for( type, isVehicle )
{
	if ( isDefined( isVehicle ) && isVehicle )
		return 13;
	switch ( type )
	{
		case "toy_wall_fan":
			return 0;
		case "toy_filecabinet":
			return 1;
		case "toy_tubetv_tv1":
		case "toy_tubetv_tv2":
		case "toy_tv_flatscreen_01":
		case "toy_tv_flatscreen_02":
		case "toy_tv_flatscreen_wallmount_01":
		case "toy_tv_flatscreen_wallmount_02":
		case "toy_tv_flatscreen_wallmount_02_static":
			return 1;
		case "toy_electricbox4":
		case "toy_light_ceiling_fluorescent":
			return 15;
		case "toy_propane_tank02":
			return 5;
		case "toy_propane_tank02_small":
			return 10;
	}
	return 13;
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
		// Do not subtract it a second time. Apply the MW2 splash bias on
		// top of the native subtraction.
		damageClass = getDamageType( type );
		if ( self.destructible_type == "toy_wall_fan" && damageClass != "bullet" )
		{
			// Wall fans are shootable breakables, not blast targets.
			self.health = self.health + amount;
			continue;
		}
		if ( damageClass == "splash" )
		{
			bias = splash_bias_for( self.destructible_type, self.destructible_is_vehicle );
			if ( bias > 1 )
				self.health = self.health - amount * ( bias - 1 );
		}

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

	if ( !self.destructible_is_explosive )
	{
		self destructible_break();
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

	radius = blast_radius_for( self.destructible_type, self.destructible_is_vehicle );
	if ( radius > 0 )
		RadiusDamage( fxOrigin, radius, blast_max_for( self.destructible_type, self.destructible_is_vehicle ), blast_min_for( self.destructible_type, self.destructible_is_vehicle ), attacker );

	self notify( "death" );
	self SetCanDamage( false );

	if ( isDefined( self.destructible_final_model ) )
	{
		// Keep the authored entity/transform and a solid wreck, rather
		// than removing it from both rendering and traces.
		self SetModel( self.destructible_final_model );
		self Show();
		self Solid();
	}
	else
	{
		self NotSolid();
		self Hide();
	}
	self notify( "exploded" );
}

destructible_break()
{
	if ( self.destructible_type == "toy_wall_fan" )
		self PlaySound( "wall_fan_break" );
	else if ( self.destructible_type == "toy_filecabinet" )
		self PlaySound( "exp_filecabinet" );
	self notify( "death" );
	self SetCanDamage( false );
	if ( isDefined( self.destructible_final_model ) )
		self SetModel( self.destructible_final_model );
	self Show();
	self Solid();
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
