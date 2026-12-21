// Clean-room Zarena per-map hook contract separating shared core from island/coliseum logic.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

/*
 * Per-map hook contract for follow-up za_island and za_coliseum polish goals:
 *   - map_init()                        : register map mechanics, triggers, and bite caps
 *   - map_wave_specials( wave )         : return array of species tokens for wave
 *   - map_spawn_points( wave )          : return array of spawn origins (optional override)
 *   - map_configure_enemy( ai, species ): attach models/FX/behaviors for species
 *   - map_on_enemy_damage( ai, dmg, mod, attacker ) : return adjusted dmg (or -1 to cancel)
 *   - map_on_enemy_killed( ai, attacker )           : map-specific death handling
 *   - map_run_intro()                   : execute map-specific intro / launch sequence
 *   - map_run_boss_wave( wave, kind )   : execute boss wave encounter
 *   - map_on_region_warp( wave, region ): execute post-teleport map transition logic
 *   - map_on_match_end( win, reason )   : execute podium / outro presentation
 *   - map_scoreboard_config()           : return digits_enabled, ring_period, billboard_z
 *   - map_gambler_config()              : return origin, radius, z_half, max_wave, ui_mode, free_per_wave
 *   - map_pickup_config()               : return enabled, scavenger_enabled, cooldown, ttl, max_active
 */

hook_map_init()
{
	if ( za_is_coliseum() )
	{
		maps\mp\gametypes\_zarena_coliseum::init_coliseum_mechanics();
		return;
	}
	maps\mp\gametypes\_zarena_island::init_island_mechanics();
}

hook_wave_specials( wave )
{
	if ( za_is_coliseum() )
	{
		return maps\mp\gametypes\_zarena_coliseum::coliseum_wave_specials( wave );
	}
	return maps\mp\gametypes\_zarena_waves::island_wave_specials( wave );
}

hook_configure_enemy( ai, species )
{
	if ( za_is_coliseum() )
	{
		maps\mp\gametypes\_zarena_coliseum::configure_coliseum_species( ai, species );
		return;
	}
	maps\mp\gametypes\_zarena_island::configure_island_species( ai, species );
}

hook_on_enemy_damage( ai, dmg, mod, attacker )
{
	if ( za_is_coliseum() )
	{
		if ( maps\mp\gametypes\_zarena_coliseum::hammer_twin_intercept_lethal( ai, dmg ) )
		{
			return -1;
		}
		return dmg;
	}
	return maps\mp\gametypes\_zarena_island::crab_adjust_damage( ai, dmg, mod );
}

hook_on_enemy_killed( ai, attacker )
{
	if ( za_is_coliseum() )
	{
		maps\mp\gametypes\_zarena_coliseum::on_coliseum_actor_killed( ai );
	}
}

hook_run_intro()
{
	maps\mp\gametypes\_zarena_intro::run_match_intro_and_launch();
}

hook_run_boss_wave( wave, kind )
{
	if ( za_is_coliseum() )
	{
		maps\mp\gametypes\_zarena_coliseum::run_coliseum_boss_wave( wave );
		return;
	}
	maps\mp\gametypes\_zarena_island::run_island_boss_wave( wave );
}

hook_on_region_warp( wave, region )
{
	if ( za_is_coliseum() )
	{
		return;
	}
	maps\mp\gametypes\_zarena_island::on_island_region_warp( wave, region );
}

hook_on_match_end( win, reason )
{
	if ( win )
	{
		maps\mp\gametypes\_zarena_intro::set_match_state( "victory" );
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_victory_hero1" );
	}
	else
	{
		maps\mp\gametypes\_zarena_intro::set_match_state( "defeat" );
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_defeat1" );
	}
}

hook_scoreboard_config()
{
	cfg = spawnStruct();
	cfg.probe_digits = true;
	cfg.billboard_z = 651;
	if ( za_is_coliseum() )
	{
		cfg.digits_enabled = true;
		cfg.ring_period = 240.0;
		cfg.max_digits = 3;
		cfg.model_name = "zcol_score_board_numbers";
		return cfg;
	}
	cfg.digits_enabled = true;
	cfg.ring_period = 240.0;
	cfg.max_digits = 4;
	cfg.model_name = "za_island_score_board_number_plane";
	return cfg;
}

hook_gambler_config()
{
	cfg = spawnStruct();
	cfg.max_wave = 2;
	if ( za_is_coliseum() )
	{
		cfg.origin = ( 0, 1, 304 );
		cfg.radius = 51;
		cfg.z_half = 48;
		cfg.ui_mode = "native_dvar";
		cfg.free_per_wave = true;
		return cfg;
	}
	cfg.origin = ( -9395, -111, 90 );
	cfg.radius = 110;
	cfg.z_half = 150;
	cfg.ui_mode = "text_cycle";
	cfg.free_per_wave = false;
	return cfg;
}

hook_pickup_config()
{
	cfg = spawnStruct();
	cfg.cooldown = 16.0;
	cfg.ttl = 20.0;
	cfg.max_active = 2;
	if ( za_is_coliseum() )
	{
		cfg.enabled = getDvarInt( "zarena_ground_pickups", 0 ) == 1;
		cfg.scavenger_enabled = false;
		return cfg;
	}
	cfg.enabled = getDvarInt( "zarena_ground_pickups", 1 ) == 1;
	cfg.scavenger_enabled = true;
	return cfg;
}

hook_skill_waves()
{
	waves = [];
	waves[ 0 ] = 2;
	waves[ 1 ] = 4;
	waves[ 2 ] = 6;
	waves[ 3 ] = 8;
	waves[ 4 ] = 10;
	waves[ 5 ] = 12;
	waves[ 6 ] = 13;
	return waves;
}

hook_bite_caps()
{
	caps = spawnStruct();
	caps.zombie = getDvarInt( "zarena_zombie_bite_damage", 25 );
	caps.dog = getDvarInt( "zarena_dog_bite_damage", 25 );
	caps.crab = getDvarInt( "zarena_crab_bite_damage", 40 );
	caps.heavy = getDvarInt( "zarena_heavy_bite_damage", 50 );
	caps.boss = getDvarInt( "zarena_boss_bite_damage", 55 );
	caps.global_cd_ms = 120;
	caps.attacker_cd_ms = 350;
	return caps;
}
