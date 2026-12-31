// Clean-room Zarena actor spawner, 17-wave spawning, specials, and boss support.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

resolve_melee_weapon()
{
	candidates = [];
	candidates[ 0 ] = "dog_bite";
	candidates[ 1 ] = "zombie_melee";
	for ( i = 0; i < candidates.size; i++ )
	{
		precacheItem( candidates[ i ] );
		if ( getWeaponIndexFromName( candidates[ i ] ) > 0 )
		{
			level.zarena_melee_weapon = candidates[ i ];
			za_log( "zombie melee weapon " + candidates[ i ] );
			return candidates[ i ];
		}
	}
	za_log( "no zombie melee weapon in mounted zones" );
	return undefined;
}

precache_pve_assets()
{
	precacheItem( "m9_mp" );
	precacheItem( "usp_mp" );
	resolve_melee_weapon();

	models = [];
	models[ 0 ] = "za_island_goliath_heavy_tourist";
	models[ 1 ] = "za_island_goliath_cannon_pirate";
	models[ 2 ] = "za_island_powderkeg_pirate_fullbody";
	models[ 3 ] = "za_island_zombieboss_kaiju";
	models[ 4 ] = "za_island_pirateboss";
	models[ 5 ] = "za_island_crab_crawler";
	models[ 6 ] = "zombie_exo_fullbody";
	models[ 7 ] = "c_zom_goliath_melee";
	models[ 8 ] = "c_zom_quad_body";
	models[ 9 ] = "c_zom_sprinter_body";
	models[ 10 ] = "zombie_smoke_hazmat_fullbody";
	models[ 11 ] = "zombie_dog_arena";
	models[ 12 ] = "c_zom_chomper";
	models[ 13 ] = "zombie_dog_dlc";
	for ( i = 0; i < models.size; i++ )
	{
		if ( codol_isModelMounted( models[ i ] ) )
		{
			precacheModel( models[ i ] );
		}
	}
}

init_spawner()
{
	level.zarena_enemies = [];
	level.zarena_alive = 0;
	level.zarena_killed = 0;
	level.zarena_spawned = 0;
	level.zarena_target_total = 0;
	level.zarena_wave_active = false;
	level.zarena_region = "beach";
	level.zarena_spawner_ent = spawnActorSpawner( "actor_enemy_zombie_zm", ( 0, 0, 0 ) );
	if ( isDefined( level.zarena_spawner_ent ) )
	{
		level.zarena_spawner_ent setSpawnerTeam( "axis" );
		za_log( "zombie spawner ready" );
	}
	else
	{
		za_log( "WARNING spawnActorSpawner returned undefined" );
	}
}

coliseum_spawn_points()
{
	points = [];
	points[ points.size ] = ( 504, 0, 220 );
	points[ points.size ] = ( -664, 0, 220 );
	points[ points.size ] = ( 216, 664, 220 );
	points[ points.size ] = ( 216, -680, 220 );
	points[ points.size ] = ( -520, -216, 220 );
	points[ points.size ] = ( 504, 368, 220 );
	points[ points.size ] = ( 368, -528, 220 );
	points[ points.size ] = ( -368, 360, 220 );
	points[ points.size ] = ( 648, 216, 220 );
	points[ points.size ] = ( 104, 512, 220 );
	points[ points.size ] = ( 104, -528, 220 );
	points[ points.size ] = ( -520, 216, 220 );
	return points;
}

publish_region( wave )
{
	region = maps\mp\gametypes\_zarena_waves::region_for_wave( wave );
	if ( isDefined( level.zarena_region ) && level.zarena_region == region )
	{
		return;
	}
	level.zarena_region = region;
	maps\mp\gametypes\_zarena_waves::set_dvar( "ui_zarena_region", region );
	za_log( "region " + region + " at wave " + wave );
}

fixed_lane_points()
{
	points = [];
	points[ 0 ] = ( -11032, -456, -92 );
	points[ 1 ] = ( -11068, -1264, 16 );
	points[ 2 ] = ( -10465, -1973, 44 );
	points[ 3 ] = ( -9104, -1540, 108 );
	points[ 4 ] = ( -8464, -1740, 108 );
	points[ 5 ] = ( -8544, 976, 108 );
	points[ 6 ] = ( -7848, 1064, 340 );
	points[ 7 ] = ( -6488, 48, 424 );
	points[ 8 ] = ( -6112, -472, 444 );
	points[ 9 ] = ( -6480, 48, 664 );
	points[ 10 ] = ( -6112, -472, 664 );
	points[ 11 ] = ( -6256, 560, 504 );
	points[ 12 ] = ( -5856, -1636, 504 );
	points[ 13 ] = ( -6040, 1180, 504 );
	points[ 14 ] = ( -4420, 1072, 680 );
	points[ 15 ] = ( -3580, 1008, 688 );
	points[ 16 ] = ( -2620, -736, 688 );
	points[ 17 ] = ( -4644, -784, 688 );
	points[ 18 ] = ( -3772, -1868, 580 );
	points[ 19 ] = ( -1596, -852, 620 );
	points[ 20 ] = ( -1556, 196, 716 );
	points[ 21 ] = ( -1000, -556, 716 );
	points[ 22 ] = ( -1000, -1108, 716 );
	points[ 23 ] = ( -1636, -1784, 716 );
	points[ 24 ] = ( -2332, -664, 672 );
	return points;
}

island_lane_allowed( laneNote, laneMask )
{
	if ( !isDefined( laneMask ) || laneMask == "" )
	{
		return true;
	}
	if ( !isDefined( laneNote ) || !isSubStr( laneNote, "lane_" ) )
	{
		return true;
	}
	allowed = strTok( laneMask, "|" );
	for ( i = 0; i < allowed.size; i++ )
	{
		if ( laneNote == ( "lane_" + allowed[ i ] ) )
		{
			return true;
		}
	}
	return false;
}

island_point_in_region( origin, region )
{
	x = origin[ 0 ];
	if ( region == "beach" || region == "final_beach" )
	{
		return x < -7500;
	}
	if ( region == "jungle" )
	{
		return x >= -7500 && x < -4800;
	}
	if ( region == "cavern" )
	{
		return x >= -4800 && x < -2400;
	}
	if ( region == "fortress" )
	{
		return x >= -2400;
	}
	return true;
}

island_retail_lane_points( wave )
{
	region = maps\mp\gametypes\_zarena_waves::region_for_wave( wave );
	diff = 0;
	if ( isDefined( level.zarena_difficulty ) )
	{
		diff = level.zarena_difficulty;
	}
	laneMask = maps\mp\gametypes\_zarena_waves::island_csv_lane_mask( diff, wave );
	points = [];
	vols = getEntArray( "info_volume_zaspawnroom", "classname" );
	if ( isDefined( vols ) )
	{
		for ( i = 0; i < vols.size; i++ )
		{
			v = vols[ i ];
			if ( !isDefined( v.origin ) )
			{
				continue;
			}
			if ( isDefined( v.script_string ) && v.script_string == "norandom" && laneMask == "" )
			{
				continue;
			}
			if ( !island_lane_allowed( v.script_noteworthy, laneMask ) )
			{
				continue;
			}
			if ( island_point_in_region( v.origin, region ) )
			{
				points[ points.size ] = v.origin;
			}
		}
	}
	structs = common_scripts\utility::getstructarray( "zombie_spawn", "targetname" );
	if ( isDefined( structs ) )
	{
		for ( i = 0; i < structs.size; i++ )
		{
			s = structs[ i ];
			if ( !isDefined( s.origin ) )
			{
				continue;
			}
			if ( !island_lane_allowed( s.script_noteworthy, laneMask ) )
			{
				continue;
			}
			if ( island_point_in_region( s.origin, region ) )
			{
				points[ points.size ] = s.origin;
			}
		}
	}
	return points;
}

island_wraith_spawn_points()
{
	points = [];
	structs = common_scripts\utility::getstructarray( "wraith_spawn_points", "script_noteworthy" );
	if ( isDefined( structs ) )
	{
		for ( i = 0; i < structs.size; i++ )
		{
			if ( isDefined( structs[ i ].origin ) )
			{
				points[ points.size ] = structs[ i ].origin;
			}
		}
	}
	return points;
}

island_monkey_spawn_points()
{
	points = [];
	structs = common_scripts\utility::getstructarray( "monkey_spawns", "script_noteworthy" );
	if ( isDefined( structs ) )
	{
		for ( i = 0; i < structs.size; i++ )
		{
			if ( isDefined( structs[ i ].origin ) )
			{
				points[ points.size ] = structs[ i ].origin;
			}
		}
	}
	return points;
}

pick_wraith_spawn_origin()
{
	points = island_wraith_spawn_points();
	if ( points.size < 1 )
	{
		return undefined;
	}
	for ( attempt = 0; attempt < 8; attempt++ )
	{
		base = points[ randomInt( points.size ) ];
		trace = bulletTrace( base + ( 0, 0, 128 ), base - ( 0, 0, 256 ), false, undefined );
		if ( isDefined( trace ) && trace[ "fraction" ] < 1 && trace[ "normal" ][ 2 ] >= 0.5 )
		{
			return trace[ "position" ] + ( 0, 0, 8 );
		}
	}
	return undefined;
}

wave_spawn_points( wave )
{
	if ( za_is_coliseum() )
	{
		return coliseum_spawn_points();
	}
	retail = island_retail_lane_points( wave );
	if ( retail.size >= 3 )
	{
		return retail;
	}
	lane = fixed_lane_points();
	region = maps\mp\gametypes\_zarena_waves::region_for_wave( wave );
	points = [];
	for ( i = 0; i < lane.size; i++ )
	{
		if ( island_point_in_region( lane[ i ], region ) )
		{
			points[ points.size ] = lane[ i ];
		}
	}
	if ( points.size < 3 )
	{
		return lane;
	}
	return points;
}

pick_region_spawn_origin( wave )
{
	points = wave_spawn_points( wave );
	for ( attempt = 0; attempt < 16; attempt++ )
	{
		base = points[ randomInt( points.size ) ];
		top = base + ( 0, 0, 160 );
		bottom = base - ( 0, 0, 320 );
		trace = bulletTrace( top, bottom, false, undefined );
		if ( !isDefined( trace ) || trace[ "fraction" ] >= 1 || trace[ "normal" ][ 2 ] < 0.5 )
		{
			continue;
		}
		origin = trace[ "position" ] + ( 0, 0, 8 );
		return origin;
	}
	za_log( "no usable floor among " + points.size + " spawn points for wave " + wave );
	return undefined;
}

za_apply_speed( actor, speed )
{
	actor.zombie_move_speed = speed;
	base = 1.0;
	if ( isDefined( actor.animplaybackrate ) )
	{
		base = actor.animplaybackrate;
	}
	scale = 0.845;
	if ( speed == "run" )
	{
		scale = 0.63;
	}
	else if ( speed == "sprint" )
	{
		scale = 0.7;
	}
	actor.moveplaybackrate = base * ( scale / 0.9 ) * 1.5;
	actor.zombie_cached_speed = undefined;
	actor.zombie_cached_clip = undefined;
}

token_to_species( token )
{
	if ( !isDefined( token ) )
	{
		return "zombie";
	}
	species = token_to_species_island( token );
	if ( species != "" )
	{
		return species;
	}
	species = token_to_species_coliseum( token );
	if ( species != "" )
	{
		return species;
	}
	return "zombie";
}

token_to_species_island( token )
{
	if ( isSubStr( token, "Crab" ) )
	{
		return "crab";
	}
	if ( isSubStr( token, "Bugger" ) )
	{
		return "bugger";
	}
	if ( isSubStr( token, "Dog" ) )
	{
		return "dog";
	}
	if ( isSubStr( token, "Heavy" ) )
	{
		return "heavy";
	}
	if ( isSubStr( token, "Keggernaut" ) )
	{
		return "suicide";
	}
	if ( isSubStr( token, "Cannoneer" ) )
	{
		return "cannon";
	}
	if ( isSubStr( token, "PirateWraith" ) )
	{
		return "pirate_wraith";
	}
	if ( isSubStr( token, "StopSign" ) )
	{
		return "stop_sign";
	}
	if ( isSubStr( token, "Teleporter" ) )
	{
		return "teleporter";
	}
	return "";
}

token_to_species_coliseum( token )
{
	if ( isSubStr( token, "ColTank" ) )
	{
		return "col_tank";
	}
	if ( isSubStr( token, "Crawler" ) )
	{
		return "crawler";
	}
	if ( isSubStr( token, "Hazmat" ) )
	{
		return "hazmat";
	}
	if ( isSubStr( token, "FireDog" ) )
	{
		return "fire_dog";
	}
	if ( isSubStr( token, "Flier" ) )
	{
		return "flier";
	}
	if ( isSubStr( token, "Devil" ) )
	{
		return "devil";
	}
	if ( isSubStr( token, "HammerTwin" ) )
	{
		return "hammer_twin";
	}
	return "";
}

species_speed( species )
{
	if ( species == "crab" || species == "dog" || species == "bugger" || species == "suicide" || species == "fire_dog" || species == "devil" || species == "crawler" || species == "flier" )
	{
		return "run";
	}
	if ( species == "pirate_wraith" || species == "teleporter" )
	{
		return "sprint";
	}
	return "walk";
}

species_health_mult( species )
{
	if ( species == "hammer_twin" )
	{
		return 8;
	}
	if ( species == "heavy" || species == "cannon" || species == "col_tank" || species == "stop_sign" )
	{
		return 3;
	}
	if ( species == "crab" || species == "dog" || species == "bugger" || species == "suicide" || species == "fire_dog" || species == "hazmat" || species == "flier" || species == "pirate_wraith" )
	{
		return 2;
	}
	return 1;
}

wave_grunt_token( wave, ordinal )
{
	if ( wave >= 5 && wave <= 16 )
	{
		if ( ordinal % 2 == 0 )
		{
			return "tourist";
		}
		return "pirate";
	}
	return "zombie";
}

wave_grunt_speed( wave, ordinal )
{
	if ( wave >= 14 && wave <= 16 )
	{
		return "sprint";
	}
	if ( wave >= 5 && wave <= 13 )
	{
		if ( ordinal % 4 < 2 )
		{
			return "walk";
		}
		return "run";
	}
	if ( wave >= 10 )
	{
		return "run";
	}
	return "walk";
}

za_special_model( species )
{
	model = "";
	if ( species == "heavy" || species == "cannon" )
	{
		if ( getDvarInt( "zarena_goliath_model", 1 ) != 1 )
		{
			return "";
		}
		if ( species == "cannon" )
		{
			model = "za_island_goliath_cannon_pirate";
		}
		else
		{
			model = "za_island_goliath_heavy_tourist";
		}
	}
	else if ( species == "suicide" )
	{
		model = "za_island_powderkeg_pirate_fullbody";
	}
	else if ( species == "pirate_wraith" )
	{
		model = "za_island_pirateboss";
	}
	if ( model != "" && codol_isModelMounted( model ) )
	{
		return model;
	}
	return "";
}

spawn_enemy( origin, health, species, speed )
{
	if ( !isDefined( level.zarena_spawner_ent ) )
	{
		return undefined;
	}
	if ( isDefined( level.zarena_alive ) && level.zarena_alive >= 20 )
	{
		// Native engine holds 24 AI slots total; reserve 4 for summons/swaps.
		return undefined;
	}
	ai = level.zarena_spawner_ent spawnActor();
	if ( !isDefined( ai ) )
	{
		return undefined;
	}
	ai hide();
	ai forceTeleport( origin, ( 0, randomInt( 360 ), 0 ) );
	configure_zarena_enemy( ai, health, species, speed );
	level.zarena_enemies[ level.zarena_enemies.size ] = ai;
	level.zarena_alive = level.zarena_alive + 1;
	ai thread za_actor_watch( origin );
	maps\mp\gametypes\_zarena_hud::announce_species_once( species );
	return ai;
}

can_spawn_safe( origin )
{
	if ( !isDefined( origin ) )
	{
		return false;
	}
	return canSpawn( origin );
}

attach_head_pair( ai, bodyModel, headModel, tag )
{
	if ( !isDefined( ai ) || !za_safe_model( bodyModel ) )
	{
		return false;
	}
	ai detachAll();
	ai setModel( bodyModel );
	if ( za_safe_model( headModel ) && isDefined( tag ) && tag != "" && za_has_part( ai, tag ) )
	{
		ai attach( headModel, tag, true );
	}
	return true;
}

// Two-entity helper for aerial/special actors whose rig cannot animate as a humanoid actor.
spawn_mirrored_visual( actor, modelName, scale )
{
	if ( !isDefined( actor ) || !za_safe_model( modelName ) )
	{
		return undefined;
	}
	prop = spawn( "script_model", actor.origin );
	prop setModel( modelName );
	prop notSolid();
	if ( isDefined( scale ) && scale > 0 )
	{
		prop setModelScale( scale );
	}
	prop.angles = actor.angles;
	prop codol_zarenaVisualOwner( actor );
	actor hide();
	actor.za_visual_prop = prop;
	level thread mirrored_visual_sync( actor, prop );
	return prop;
}

mirrored_visual_sync( actor, prop )
{
	level endon( "zarena_end_game" );
	while ( isDefined( actor ) && isAlive( actor ) && isDefined( prop ) )
	{
		prop moveTo( actor.origin, 0.1 );
		prop.angles = actor.angles;
		wait( 0.1 );
	}
	if ( isDefined( prop ) )
	{
		prop delete();
	}
}

configure_zarena_enemy( ai, health, species, speed )
{
	ai.targetname = "zarena_enemy";
	ai.is_zombie = true;
	ai.maxhealth = health;
	ai.health = health;
	ai.ignoreSuppression = true;
	ai.suppressionThreshold = 1;
	ai.noDodgeMove = true;
	ai.disableArrivals = true;
	ai.disableExits = true;
	ai.grenadeawareness = 0;
	ai.badplaceawareness = 0;
	ai.dropweapon = false;
	ai.allowdeath = true;
	ai.ignoreall = false;
	ai.ignoreme = false;
	ai.meleeattackdist = 58;
	ai.pathEnemyFightDist = 58;
	ai.goalradius = 32;
	ai.goalheight = 128;
	ai.stopanimdistsq = 3600;
	ai.safetochangescript = true;
	ai.zarena_species = species;
	if ( isDefined( level.zarena_melee_weapon ) )
	{
		ai.aiweapon = level.zarena_melee_weapon;
	}
	if ( !isDefined( ai.animname ) )
	{
		ai.animname = "zombie";
	}
	if ( !isDefined( ai.has_legs ) )
	{
		ai.has_legs = true;
	}
	apply_zarena_special_model( ai, species );
	maps\mp\gametypes\_zarena_hooks::hook_configure_enemy( ai, species );
	if ( isDefined( ai.zarena_elite ) && ai.zarena_elite )
	{
		maps\mp\gametypes\_zarena_hud::register_heavy_health_bar( ai, health );
	}
	za_apply_speed( ai, speed );
	ai show();
}

apply_zarena_special_model( ai, species )
{
	model = za_special_model( species );
	if ( model != "" )
	{
		ai detachAll();
		ai setModel( model );
		if ( species == "heavy" || species == "cannon" )
		{
			ai setModelScale( 1.25 );
		}
	}
	if ( species == "suicide" )
	{
		ai.zarena_keggernaut = true;
	}
	if ( species != "zombie" && species != "tourist" && species != "pirate" )
	{
		ai.zarena_elite = true;
	}
}

za_actor_watch( spawnOrigin )
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	lastPos = self.origin;
	lastMove = getTime();
	lastRescue = getTime();
	for ( ;; )
	{
		wait( 1.0 );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		if ( !isDefined( self.enemy ) )
		{
			target = za_get_closest_player( self.origin );
			if ( isDefined( target ) )
			{
				self setGoalPos( target.origin );
			}
		}
		if ( za_actor_out_of_world() )
		{
			self forceTeleport( spawnOrigin, ( 0, randomInt( 360 ), 0 ) );
			lastPos = self.origin;
			lastMove = getTime();
			continue;
		}
		if ( distanceSquared( self.origin, lastPos ) >= 64 )
		{
			lastPos = self.origin;
			lastMove = getTime();
			continue;
		}
		if ( getTime() - lastMove > 10000 && getTime() - lastRescue > 12000 )
		{
			if ( za_actor_try_rescue() )
			{
				lastRescue = getTime();
				lastPos = self.origin;
				lastMove = getTime();
			}
		}
	}
}

za_actor_out_of_world()
{
	return self.origin[ 2 ] < -2048 || abs( self.origin[ 0 ] ) > 60000;
}

za_actor_try_rescue()
{
	player = za_get_closest_player( self.origin );
	if ( !isDefined( player ) || distanceSquared( self.origin, player.origin ) <= 62500 )
	{
		return false;
	}
	ang = randomInt( 360 );
	off = ( cos( ang ) * 160, sin( ang ) * 160, 0 );
	dest = za_safe_ground( player.origin + off );
	self forceTeleport( dest, ( 0, randomInt( 360 ), 0 ) );
	return true;
}

run_wave( wave, target_total )
{
	level endon( "zarena_end_game" );
	if ( level.game_ended )
	{
		return;
	}
	publish_region( wave );
	level.zarena_target_total = target_total;
	level.zarena_killed = 0;
	level.zarena_spawned = 0;
	level.zarena_alive = 0;
	level.zarena_enemies = [];
	level.zarena_wave_active = true;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", target_total );
	za_log( "wave " + wave + " begin target " + target_total + " region " + level.zarena_region );
	level.zarena_wave_specials = maps\mp\gametypes\_zarena_waves::wave_specials( wave );
	level.zarena_special_index = 0;
	level.zarena_grunt_index = 0;
	baseHealth = maps\mp\gametypes\_zarena_waves::wave_health_total( level.zarena_difficulty, wave );
	spawnGap = 0.5;
	concurrency = maps\mp\gametypes\_zarena_waves::alive_ai_cap( wave );
	if ( !za_is_coliseum() )
	{
		spawnGap = maps\mp\gametypes\_zarena_waves::island_csv_spawn_rate( level.zarena_difficulty, wave );
	}
	else if ( wave >= 9 && wave <= 13 )
	{
		spawnGap = 0.35;
	}
	else if ( wave >= 14 && wave <= 16 )
	{
		spawnGap = 0.25;
	}
	if ( concurrency > 20 )
	{
		concurrency = 20;
	}
	za_wave_spawn_loop( wave, baseHealth, spawnGap, concurrency );
	za_wave_cap_and_publish( wave );
	za_wave_wait_clear( wave );
	level.zarena_wave_active = false;
	sweep_corpses();
	level.zarena_target_total = 0;
	level.zarena_killed = 0;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
}

za_wave_spawn_loop( wave, baseHealth, spawnGap, concurrency )
{
	specials = level.zarena_wave_specials;
	failSince = -1;
	while ( level.zarena_spawned < level.zarena_target_total && !level.game_ended )
	{
		while ( level.zarena_alive >= concurrency && !level.game_ended && level.zarena_wave_active )
		{
			wait( 0.2 );
		}
		if ( level.game_ended )
		{
			break;
		}
		actor = za_next_wave_actor( wave, baseHealth, specials );
		origin = undefined;
		if ( !za_is_coliseum() && actor[ 0 ] == "pirate_wraith" )
		{
			origin = pick_wraith_spawn_origin();
		}
		if ( !isDefined( origin ) )
		{
			origin = pick_region_spawn_origin( wave );
		}
		if ( !isDefined( origin ) )
		{
			if ( failSince < 0 )
			{
				failSince = getTime();
			}
			if ( getTime() - failSince > 15000 )
			{
				za_log( "wave " + wave + " no valid spawn origin after " + level.zarena_spawned );
				break;
			}
			wait( 0.25 );
			continue;
		}
		ai = spawn_enemy( origin, actor[ 1 ], actor[ 0 ], actor[ 2 ] );
		if ( isDefined( ai ) )
		{
			level.zarena_spawned = level.zarena_spawned + 1;
			failSince = -1;
		}
		else
		{
			if ( failSince < 0 )
			{
				failSince = getTime();
			}
			if ( getTime() - failSince > 15000 )
			{
				break;
			}
		}
		wait( spawnGap * 1.0 );
	}
}

za_next_wave_actor( wave, baseHealth, specials )
{
	species = "zombie";
	actorHealth = baseHealth;
	speed = "walk";
	if ( level.zarena_special_index < specials.size )
	{
		species = token_to_species( specials[ level.zarena_special_index ] );
		level.zarena_special_index = level.zarena_special_index + 1;
		actorHealth = baseHealth * species_health_mult( species );
		speed = species_speed( species );
	}
	else
	{
		species = wave_grunt_token( wave, level.zarena_grunt_index );
		level.zarena_grunt_index = level.zarena_grunt_index + 1;
		speed = wave_grunt_speed( wave, level.zarena_grunt_index );
	}
	actor = [];
	actor[ 0 ] = species;
	actor[ 1 ] = actorHealth;
	actor[ 2 ] = speed;
	return actor;
}

za_wave_cap_and_publish( wave )
{
	if ( level.zarena_spawned < level.zarena_target_total )
	{
		za_log( "wave " + wave + " spawn capped at " + level.zarena_spawned + " of " + level.zarena_target_total );
		level.zarena_target_total = level.zarena_spawned;
	}
	remaining = level.zarena_target_total - level.zarena_killed;
	if ( remaining < 0 )
	{
		remaining = 0;
	}
	level.zarena_wave_remaining = remaining;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", remaining );
}

za_wave_wait_clear( wave )
{
	deadline = getTime() + 180000;
	while ( level.zarena_alive > 0 && getTime() < deadline && !level.game_ended )
	{
		wait( 0.25 );
	}
	if ( level.zarena_alive > 0 )
	{
		za_log( "wave " + wave + " failsafe culling " + level.zarena_alive );
		cull_enemies();
	}
}

cull_enemies()
{
	snap = za_copy_array( level.zarena_enemies );
	for ( i = 0; i < snap.size; i++ )
	{
		ai = snap[ i ];
		if ( isDefined( ai ) && isAlive( ai ) )
		{
			ai.za_bookkeeping_death = true;
			ai doDamage( ai.health + 1000, ai.origin );
		}
	}
	level.zarena_alive = 0;
	level.zarena_enemies = [];
}

sweep_corpses()
{
	codol_clearActorCorpses();
}

boss_hud_watch( boss, maxhp )
{
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		if ( !isDefined( boss ) || !isAlive( boss ) )
		{
			maps\mp\gametypes\_zarena_hud::update_boss_hud( 0, maxhp );
			return;
		}
		maps\mp\gametypes\_zarena_hud::update_boss_hud( boss.health, maxhp );
		wait( 0.25 );
	}
}

run_boss_wave( wave, kind )
{
	maps\mp\gametypes\_zarena_hooks::hook_run_boss_wave( wave, kind );
}

actor_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( !isDefined( self ) || !isAlive( self ) || iDamage <= 0 )
	{
		return;
	}
	attacker = eAttacker;
	if ( isDefined( attacker ) && !isPlayer( attacker ) && isDefined( attacker.owner ) && isPlayer( attacker.owner ) )
	{
		attacker = attacker.owner;
	}
	dmg = iDamage;
	mod = sMeansOfDeath;
	headshot = mod == "MOD_HEAD_SHOT" || sHitLoc == "head" || sHitLoc == "helmet";
	if ( ( mod == "MOD_RIFLE_BULLET" || mod == "MOD_PISTOL_BULLET" || mod == "MOD_HEAD_SHOT" ) && ( sHitLoc == "head" || sHitLoc == "helmet" ) )
	{
		dmg = int( dmg * 1.2 );
		mod = "MOD_HEAD_SHOT";
	}
	dmg = maps\mp\gametypes\_zarena_skill_procs::on_enemy_hit_procs( attacker, self, dmg, mod, sWeapon );
	boss = isDefined( level.zarena_boss_actor ) && self == level.zarena_boss_actor;
	if ( !boss && maps\mp\gametypes\_zarena_events::is_instakill_active() && mod != "MOD_UNKNOWN" )
	{
		dmg = self.health + 1000;
	}
	hookDmg = maps\mp\gametypes\_zarena_hooks::hook_on_enemy_damage( self, dmg, mod, attacker );
	if ( hookDmg < 0 )
	{
		return;
	}
	dmg = hookDmg;
	if ( isPlayer( attacker ) && !( isDefined( self.za_bookkeeping_death ) && self.za_bookkeeping_death ) )
	{
		attacker show_hitmarker( false, headshot );
		attacker za_damage_number( dmg, headshot );
	}
	self finishActorDamage( eInflictor, eAttacker, dmg, iDFlags, mod, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
	if ( boss || isDefined( self.zarena_boss_kind ) )
	{
		maps\mp\gametypes\_zarena_hud::update_boss_hud( self.health, level.zarena_boss_maxhp );
	}
}

actor_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
	bookkeeping = isDefined( self.za_bookkeeping_death ) && self.za_bookkeeping_death;
	level.zarena_enemies = za_remove_item( level.zarena_enemies, self );
	level.zarena_killed = level.zarena_killed + 1;
	if ( level.zarena_alive > 0 )
	{
		level.zarena_alive = level.zarena_alive - 1;
	}
	if ( isDefined( self.za_visual_prop ) )
	{
		self.za_visual_prop delete();
		self.za_visual_prop = undefined;
	}
	attacker = eAttacker;
	if ( isDefined( attacker ) && !isPlayer( attacker ) && isDefined( attacker.owner ) && isPlayer( attacker.owner ) )
	{
		attacker = attacker.owner;
	}
	if ( isPlayer( attacker ) && !bookkeeping )
	{
		za_award_kill( attacker, sMeansOfDeath, sHitLoc );
		maps\mp\gametypes\_zarena_skill_procs::on_enemy_kill_procs( attacker, self );
		maps\mp\gametypes\_zarena_events::maybe_drop_scavenger( attacker, self.origin );
		maps\mp\gametypes\_zarena_events::maybe_drop_pickup( self.origin, self.zarena_elite );
		maps\mp\gametypes\_zarena_scoreboard::add_scoreboard_kill();
	}
	self.ignoreme = true;
	if ( isDefined( self.zarena_keggernaut ) && self.zarena_keggernaut )
	{
		za_keggernaut_explode( self );
	}
	maps\mp\gametypes\_zarena_hooks::hook_on_enemy_killed( self, attacker );
	if ( isDefined( level.zarena_boss_actor ) && level.zarena_boss_actor == self )
	{
		level.zarena_boss_alive = false;
		level.zarena_boss = undefined;
		level.zarena_boss_actor = undefined;
		maps\mp\gametypes\_zarena_hud::update_boss_hud( 0, level.zarena_boss_maxhp );
		maps\mp\gametypes\_zarena_hud::play_boss_death_fx( self.origin );
		return;
	}
	if ( !bookkeeping && level.zarena_target_total > 0 )
	{
		remaining = level.zarena_target_total - level.zarena_killed;
		if ( remaining < 0 )
		{
			remaining = 0;
		}
		level.zarena_wave_remaining = remaining;
		if ( !( isDefined( level.za_hide_remaining ) && level.za_hide_remaining ) )
		{
			maps\mp\gametypes\_zarena_waves::set_dvar( "3444", remaining );
		}
	}
}

za_award_kill( attacker, sMeansOfDeath, sHitLoc )
{
	fallback = 25;
	maps\mp\gametypes\_zarena_events::award_event_score( attacker, "kill_zombie", fallback );
	headshot = sHitLoc == "head" || sHitLoc == "helmet" || sMeansOfDeath == "MOD_HEAD_SHOT";
	attacker show_hitmarker( true, headshot );
	if ( !isDefined( attacker.kills ) )
	{
		attacker.kills = 0;
	}
	attacker.kills = attacker.kills + 1;
	if ( isDefined( attacker.pers ) )
	{
		attacker.pers[ "kills" ] = attacker.kills;
		attacker.pers[ "score" ] = attacker.score;
	}
}

za_keggernaut_explode( actor )
{
	origin = actor.origin + ( 0, 0, 32 );
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( distanceSquared( players[ i ].origin, origin ) < 22500 )
		{
			players[ i ] doDamage( 60, origin, actor, actor, 0, "MOD_GRENADE_SPLASH" );
		}
	}
}
