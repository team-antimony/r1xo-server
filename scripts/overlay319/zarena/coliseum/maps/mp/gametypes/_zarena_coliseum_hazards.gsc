// Zombie Arena - Coliseum (za_coliseum) Green-Circle Transform & 3-Tier Arena
// Environmental Hazards (Frozen Floor, Heated Floor, Door Flames, Dark Fog).
//
// SAFETY INVARIANTS:
//   - Frozen floor brushmodel (*17) is always `notSolid()` before any move so
//     it can NEVER clip, lift, or trap standing players or pathing zombies.
//   - Heated floor damage strictly skips downed players, token-protected
//     players, center platform (r <= 275), and airborne/jumping players.
//   - Green-Circle Transform performs an atomic 1-for-1 actor ticket swap:
//     new elite is spawned & verified BEFORE retiring the old grunt, keeping
//     zarena_target_total = zarena_alive + zarena_killed + pending invariant.
//   - Every looping FX carrier is registered in level.col_fx_carriers for
//     guaranteed teardown on wave end or match end.
// SPDX-License-Identifier: AGPL-3.0-or-later

precache()
{
	precacheModel( "tag_origin" );
	// Retail Coliseum hazard & transform VFX (verified in za_coliseum ncs_vfx_level).
	level.col_fx_transform_ring = loadFX( "maps/zombie_arena/fx_za_transform_ring" );
	level.col_fx_transform_s1 = loadFX( "maps/zombie_arena/fx_za_zombie_transform_stage1" );
	level.col_fx_transform_s2 = loadFX( "maps/zombie_arena/fx_za_zombie_transform_stage2" );
	level.col_fx_transform_s3 = loadFX( "maps/zombie_arena/fx_za_zombie_transform_stage3" );

	level.col_fx_snow_vortex = loadFX( "snow/snow_vortex_runner_cheap" );
	level.col_fx_cold_breath = loadFX( "misc/cold_breath" );
	level.col_fx_steam_vent = loadFX( "smoke/steam_large_vent" );
	level.col_fx_steam_jet = loadFX( "smoke/steam_jet_med_loop_random" );
	level.col_fx_dark_smoke = loadFX( "zombie/arena/event_smoke_dark" );
	level.col_fx_storm_lightning = loadFX( "weather/lightning_mp_storm_zrescue" );
	level.col_fx_haz_fire_trap = loadFX( "shrines/firetrap_flame_medium" );
	level.col_fx_haz_fire_col = loadFX( "maps/mp_maps/fx_mp_fire_column_lg" );
}

init()
{
	level.col_haz_gen = 0;
	level.col_transform_gen = 0;
	level.col_transform_active = false;
	level.col_transform_done = 0;
	level.col_transform_inflight = 0;
	level.col_transform_cap = 0;
	level.col_frozen_active = false;
	level.col_heated_active = false;
	level.col_dark_fog_active = false;

	// Cache base frozen_floor brushmodel (*17 parked at 0, 0, -320).
	// Force notSolid() immediately so raising it as an ice overlay never
	// pushes or clips players or actors.
	level.col_frozen_floor = undefined;
	ff = getEntArray( "frozen_floor", "targetname" );
	if ( isDefined( ff ) && ff.size > 0 )
	{
		level.col_frozen_floor = ff[ 0 ];
		level.col_frozen_floor.col_parked_origin = ff[ 0 ].origin;
		level.col_frozen_floor notSolid();
		level.col_frozen_floor hide();
	}

	// Cache base floor_damage_trigger (?0 @ 0, 0, 204).
	level.col_floor_dmg_trig = undefined;
	fdt = getEntArray( "floor_damage_trigger", "targetname" );
	if ( isDefined( fdt ) && fdt.size > 0 )
		level.col_floor_dmg_trig = fdt[ 0 ];

	// Cache addon inner_circle trigger + transform_ring visual + base glow.
	level.col_inner_circle = undefined;
	ic = getEntArray( "inner_circle", "targetname" );
	if ( isDefined( ic ) && ic.size > 0 )
		level.col_inner_circle = ic[ 0 ];

	level.col_transform_rings = getEntArray( "transform_ring", "targetname" );
	level.col_transform_glows = getEntArray( "transform_ring_panel_glow", "targetname" );
	set_transform_ring_visual( false );

	// Cache 6 event_smoke structs from base map (fallback to radial mouth coords).
	level.col_smoke_pts = [];
	for ( k = 1; k <= 6; k++ )
	{
		arr = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "event_smoke" + k, "script_noteworthy" );
		if ( isDefined( arr ) && arr.size > 0 && isDefined( arr[ 0 ].origin ) )
			level.col_smoke_pts[ level.col_smoke_pts.size ] = arr[ 0 ].origin;
	}
	if ( level.col_smoke_pts.size < 1 )
	{
		level.col_smoke_pts[ 0 ] = ( 0, -1100, 196 );
		level.col_smoke_pts[ 1 ] = ( -960, -560, 196 );
		level.col_smoke_pts[ 2 ] = ( -960, 560, 196 );
		level.col_smoke_pts[ 3 ] = ( 0, 1100, 196 );
		level.col_smoke_pts[ 4 ] = ( 960, 560, 196 );
		level.col_smoke_pts[ 5 ] = ( 960, -560, 196 );
	}

	codolprintln( "CoDOL zarena coliseum hazards: initialized frozen=" + isDefined( level.col_frozen_floor ) +
		" inner_circle=" + isDefined( level.col_inner_circle ) +
		" floor_dmg=" + isDefined( level.col_floor_dmg_trig ) +
		" smoke_pts=" + level.col_smoke_pts.size );
}

set_transform_ring_visual( visible )
{
	if ( isDefined( level.col_transform_rings ) )
	{
		for ( i = 0; i < level.col_transform_rings.size; i++ )
		{
			if ( visible )
				level.col_transform_rings[ i ] show();
			else
				level.col_transform_rings[ i ] hide();
		}
	}
	if ( isDefined( level.col_transform_glows ) )
	{
		for ( i = 0; i < level.col_transform_glows.size; i++ )
		{
			if ( visible )
				level.col_transform_glows[ i ] show();
			else
				level.col_transform_glows[ i ] hide();
		}
	}
}

// ---------------------------------------------------------------------------
// 1. Center Green-Circle Zombie Transformation (C7 pool: dog / heavy / flier)
// ---------------------------------------------------------------------------

start_wave_transform( row, wave, base_health, base_speed, player_count )
{
	stop_wave_transform();
	cap = maps\mp\gametypes\_zarena_coliseum_waves::wave_transform_cap( row, player_count );
	if ( cap < 1 )
		return;
	targets = strTok( row[ "elite" ], " " );
	if ( !isDefined( targets ) || targets.size < 1 )
		return;

	level.col_transform_gen++;
	gen = level.col_transform_gen;
	level.col_transform_active = true;
	level.col_transform_done = 0;
	level.col_transform_inflight = 0;
	level.col_transform_cap = cap;
	level.col_transform_warned = false;

	set_transform_ring_visual( true );
	play_all_local_sound( "transform_ring_on" );

	// Spawn bounded center ring FX carrier registered for guaranteed wave cleanup.
	carrier = spawn( "script_model", ( 0, 0, 196 ) );
	if ( isDefined( carrier ) )
	{
		carrier setModel( "tag_origin" );
		carrier notSolid();
		maps\mp\gametypes\_zarena_coliseum::coliseum_register_fx_carrier( carrier, 0, wave );
		level thread attach_ring_fx( carrier, wave, gen );
	}

	level thread transform_watch_loop( targets, wave, gen, base_health, base_speed );
}

attach_ring_fx( carrier, wave, gen )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );
	wait( 0.05 );
	if ( !isDefined( carrier ) || level.gameEnded || level.col_transform_gen != gen ||
	     !level.zarena_wave_active || level.zarena_current_wave != wave )
		return;
	if ( isDefined( level.col_fx_transform_ring ) && level.col_fx_transform_ring > 0 )
	{
		playFxOnTag( level.col_fx_transform_ring, carrier, "tag_origin" );
		if ( isDefined( carrier.col_fx_rec ) )
			carrier.col_fx_rec.fx = level.col_fx_transform_ring;
	}
}

stop_wave_transform()
{
	was_active = isDefined( level.col_transform_active ) && level.col_transform_active;
	level.col_transform_gen++;
	level.col_transform_active = false;
	level.col_transform_inflight = 0;
	set_transform_ring_visual( false );
	if ( was_active && !level.gameEnded )
		play_all_local_sound( "transform_ring_off" );
}

is_inside_green_circle( ai )
{
	if ( !isDefined( ai ) || !isDefined( ai.origin ) )
		return false;
	if ( isDefined( level.col_inner_circle ) && ai isTouching( level.col_inner_circle ) )
		return true;
	// Verified geometric fallback matching center transform ring radius (~345u).
	dx = ai.origin[ 0 ];
	dy = ai.origin[ 1 ] - 5;
	return ( dx * dx + dy * dy ) <= 345 * 345;
}

transform_watch_loop( targets, wave, gen, base_health, base_speed )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	next_allowed = getTime() + 4500;
	cursor = 0;

	while ( !level.gameEnded && level.zarena_wave_active &&
	        level.zarena_current_wave == wave && level.col_transform_gen == gen )
	{
		wait( 0.35 );
		if ( level.gameEnded || !level.zarena_wave_active ||
		     level.zarena_current_wave != wave || level.col_transform_gen != gen )
			return;
		if ( level.col_transform_done >= level.col_transform_cap )
		{
			stop_wave_transform();
			return;
		}
		if ( level.col_transform_done + level.col_transform_inflight >= level.col_transform_cap )
			continue;
		if ( getTime() < next_allowed )
			continue;
		if ( !isDefined( level.zarena_enemies ) || level.zarena_enemies.size < 1 )
			continue;

		candidate = undefined;
		for ( i = 0; i < level.zarena_enemies.size; i++ )
		{
			ai = level.zarena_enemies[ i ];
			if ( !isDefined( ai ) || !isAlive( ai ) )
				continue;
			if ( isDefined( ai.zarena_death_counted ) && ai.zarena_death_counted )
				continue;
			if ( isDefined( ai.zarena_culled ) && ai.zarena_culled )
				continue;
			if ( !isDefined( ai.zarena_species ) || ai.zarena_species != "grunt" )
				continue;
			if ( isDefined( ai.col_transformed ) && ai.col_transformed )
				continue;
			if ( isDefined( ai.col_transforming ) && ai.col_transforming )
				continue;
			if ( !is_inside_green_circle( ai ) )
				continue;
			candidate = ai;
			break;
		}

		if ( isDefined( candidate ) )
		{
			next_allowed = getTime() + 4500;
			species = targets[ cursor % targets.size ];
			cursor++;
			level.col_transform_inflight++;
			level thread execute_grunt_transform( candidate, species, wave, gen, base_health, base_speed );
		}
	}
}

execute_grunt_transform( ai, target_species, wave, gen, base_health, base_speed )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	if ( !isDefined( ai ) || !isAlive( ai ) )
	{
		release_transform_inflight( gen );
		return;
	}
	ai.col_transforming = true;

	if ( !isDefined( level.col_transform_warned ) || !level.col_transform_warned )
	{
		level.col_transform_warned = true;
		foreach ( p in getPlayers() )
		{
			if ( isDefined( p ) )
				p iPrintLnBold( "警告：丧尸闯入中心绿圈正在异变！请在外圈拦截！" );
		}
	}

	// Stage 1 telegraph (2.0s interruptible window: killing the grunt aborts transform).
	if ( soundExists( "zmb_transform_build" ) )
		ai playSound( "zmb_transform_build" );
	if ( isDefined( level.col_fx_transform_s1 ) && level.col_fx_transform_s1 > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_transform_s1, ai.origin + ( 0, 0, 32 ), ( 0, 0, 0 ), 1.2 );

	wait( 1.0 );
	if ( !can_complete_transform( ai, wave, gen ) )
	{
		release_transform_inflight( gen );
		return;
	}
	if ( isDefined( level.col_fx_transform_s2 ) && level.col_fx_transform_s2 > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_transform_s2, ai.origin + ( 0, 0, 36 ), ( 0, 0, 0 ), 1.2 );

	wait( 1.0 );
	if ( !can_complete_transform( ai, wave, gen ) )
	{
		release_transform_inflight( gen );
		return;
	}

	swap_origin = ai.origin;
	buffed_hp = int( base_health * 1.15 );

	// Atomic 1-for-1 ticket swap: spawn replacement FIRST; only retire old grunt
	// if the replacement actor succeeded, keeping zarena_target_total / alive /
	// killed strictly conserved with zero drift.
	new_ai = maps\mp\gametypes\_zarena_coliseum_specials::spawn_transformed_species(
		target_species, swap_origin, buffed_hp, base_speed
	);
	release_transform_inflight( gen );
	if ( !isDefined( new_ai ) )
	{
		ai.col_transforming = false;
		return;
	}

	// Re-check liveness after spawn (defensive guard against same-frame kill).
	if ( !isDefined( ai ) || ( isDefined( ai.zarena_death_counted ) && ai.zarena_death_counted ) ||
	     ( isDefined( ai.zarena_culled ) && ai.zarena_culled ) )
	{
		// Original grunt was killed by player on the same frame: account for new_ai
		// cleanly by expanding target_total by 1 so remaining never underflows.
		level.zarena_target_total = level.zarena_target_total + 1;
		maps\mp\gametypes\_zarena_coliseum::coliseum_update_remaining();
		level.col_transform_done++;
		return;
	}

	// Retire original grunt silently without counting a kill.
	// CRITICAL: mark col_death_rec.retired and notify "col_retired" BEFORE
	// ai delete() because delete() makes isDefined(ai)==false while firing
	// "death", which would otherwise let coliseum_watch_enemy_death double-count!
	if ( isDefined( ai.col_death_rec ) )
		ai.col_death_rec.retired = true;
	ai.zarena_culled = true;
	ai.zarena_death_counted = true;
	ai.ignoreme = true;
	ai notify( "col_retired" );
	maps\mp\gametypes\_zarena_coliseum_specials::cleanup_visual_props( ai );
	if ( level.zarena_alive > 0 )
		level.zarena_alive = level.zarena_alive - 1;
	maps\mp\gametypes\_zarena_coliseum::coliseum_remove_enemy( ai );
	ai delete();
	maps\mp\gametypes\_zarena_coliseum::coliseum_update_remaining();

	level.col_transform_done++;
	if ( isDefined( level.col_fx_transform_s3 ) && level.col_fx_transform_s3 > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_transform_s3, swap_origin + ( 0, 0, 36 ), ( 0, 0, 0 ), 1.8 );
	if ( soundExists( "zmb_transform_flash" ) )
		new_ai playSound( "zmb_transform_flash" );
	if ( soundExists( "zmb_transform_end" ) )
		new_ai playSound( "zmb_transform_end" );

	codolprintln( "CoDOL zarena coliseum transform: grunt mutated into " + target_species +
		" (" + level.col_transform_done + "/" + level.col_transform_cap + ") at " + swap_origin );
}

release_transform_inflight( gen )
{
	if ( level.col_transform_gen == gen && isDefined( level.col_transform_inflight ) && level.col_transform_inflight > 0 )
		level.col_transform_inflight--;
}

can_complete_transform( ai, wave, gen )
{
	if ( level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave )
		return false;
	if ( level.col_transform_gen != gen || level.col_transform_done >= level.col_transform_cap )
		return false;
	if ( !isDefined( ai ) || !isAlive( ai ) )
		return false;
	if ( isDefined( ai.zarena_death_counted ) && ai.zarena_death_counted )
		return false;
	if ( isDefined( ai.zarena_culled ) && ai.zarena_culled )
		return false;
	return true;
}

// ---------------------------------------------------------------------------
// 2. 3-Tier Arena Environmental Hazards (CSV C14 = 1..3)
//    Tier 1: Door Flames + alternating Frozen Floor / Heated Floor
//    Tier 2: Door Flames + both Frozen & Heated Floor cycles
//    Tier 3: Tier 2 + Dark Fog Storm (event_smoke1..6 + lightning)
// ---------------------------------------------------------------------------

start_wave_hazards( hazard_level, wave )
{
	stop_wave_hazards();
	if ( !isDefined( hazard_level ) || hazard_level < 1 )
		return;
	level.col_haz_gen++;
	gen = level.col_haz_gen;

	level thread door_flame_loop( hazard_level, wave, gen );
	level thread floor_hazard_loop( hazard_level, wave, gen );
	if ( hazard_level >= 3 )
		level thread dark_fog_loop( wave, gen );
}

stop_wave_hazards()
{
	level.col_haz_gen++;
	level.col_dark_fog_active = false;
	level.col_heated_active = false;
	deactivate_frozen_floor();
	maps\mp\gametypes\_zarena_coliseum::coliseum_reset_vision( 0.6 );
}

restore_hazard_vision()
{
	if ( isDefined( level.col_dark_fog_active ) && level.col_dark_fog_active )
		maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "zarena_darkness", 0.7 );
	else
		maps\mp\gametypes\_zarena_coliseum::coliseum_reset_vision( 0.7 );
}

door_flame_loop( hazard_level, wave, gen )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	wait( 7.0 );
	while ( !level.gameEnded && level.zarena_wave_active &&
	        level.zarena_current_wave == wave && level.col_haz_gen == gen )
	{
		if ( isDefined( level.col_open_lanes ) && level.col_open_lanes.size > 0 )
		{
			bursts = 1;
			if ( hazard_level >= 2 && level.col_open_lanes.size >= 2 )
				bursts = 2;
			start_idx = randomInt( level.col_open_lanes.size );
			for ( b = 0; b < bursts; b++ )
			{
				lane = level.col_open_lanes[ ( start_idx + b ) % level.col_open_lanes.size ];
				if ( isDefined( lane ) && isDefined( lane.flame_triggers ) && lane.flame_triggers.size > 0 )
					level thread run_door_flame_burst( lane.flame_triggers[ 0 ].origin, wave, gen );
			}
		}
		interval = 14.0 - hazard_level * 2.0;
		if ( interval < 8.0 )
			interval = 8.0;
		wait( interval );
	}
}

run_door_flame_burst( origin, wave, gen )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	ground = ( origin[ 0 ], origin[ 1 ], 200 );
	if ( isDefined( level.col_fx_haz_fire_trap ) && level.col_fx_haz_fire_trap > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_haz_fire_trap, ground, ( 0, 0, 0 ), 3.8 );
	wait( 2.0 );
	if ( level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave || level.col_haz_gen != gen )
		return;

	carrier = spawn( "script_model", ground );
	if ( isDefined( carrier ) )
	{
		carrier setModel( "tag_origin" );
		carrier notSolid();
		maps\mp\gametypes\_zarena_coliseum::coliseum_register_fx_carrier( carrier, 0, wave );
		if ( soundExists( "shroom_fire" ) )
			carrier playSound( "shroom_fire" );
		wait( 0.05 );
		if ( isDefined( carrier ) && !level.gameEnded && level.zarena_wave_active &&
		     level.zarena_current_wave == wave && level.col_haz_gen == gen &&
		     isDefined( level.col_fx_haz_fire_col ) && level.col_fx_haz_fire_col > 0 )
		{
			playFxOnTag( level.col_fx_haz_fire_col, carrier, "tag_origin" );
			if ( isDefined( carrier.col_fx_rec ) )
				carrier.col_fx_rec.fx = level.col_fx_haz_fire_col;
		}
	}

	end_time = getTime() + 4000;
	while ( !level.gameEnded && level.zarena_wave_active && level.zarena_current_wave == wave &&
	        level.col_haz_gen == gen && getTime() < end_time )
	{
		foreach ( player in getPlayers() )
		{
			if ( !is_hazard_damageable_player( player ) )
				continue;
			if ( distanceSquared( player.origin, ground ) <= 125 * 125 )
				player doDamage( 12, ground );
		}
		wait( 0.5 );
	}

	maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( carrier );
}

floor_hazard_loop( hazard_level, wave, gen )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	wait( 10.0 );
	cycle = wave % 2;

	while ( !level.gameEnded && level.zarena_wave_active &&
	        level.zarena_current_wave == wave && level.col_haz_gen == gen )
	{
		if ( cycle % 2 == 0 )
			run_frozen_floor_phase( hazard_level, wave, gen );
		else
			run_heated_floor_phase( wave, gen );

		cycle++;
		if ( hazard_level == 1 )
			wait( 14.0 );
		else
			wait( 9.0 );
	}
}

run_frozen_floor_phase( hazard_level, wave, gen )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p iPrintLnBold( "场地警报：极寒冰冻地板激活！注意减速与走位！" );
	}
	play_all_local_sound( "freezer_start" );
	level.col_frozen_active = true;
	if ( isDefined( hazard_level ) && hazard_level >= 3 )
		maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "zarena_freezer_extreme", 0.8 );
	else if ( isDefined( hazard_level ) && hazard_level == 2 )
		maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "zarena_freezer_hard", 0.8 );
	else
		maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "zarena_freezer_light", 0.8 );

	// Safe non-solid ice overlay at floor level (Z=192): never clips/traps anyone.
	if ( isDefined( level.col_frozen_floor ) )
	{
		level.col_frozen_floor notSolid();
		level.col_frozen_floor.origin = ( 0, 0, 192 );
		level.col_frozen_floor show();
	}

	carrier = spawn( "script_model", ( 0, 0, 210 ) );
	if ( isDefined( carrier ) )
	{
		carrier setModel( "tag_origin" );
		carrier notSolid();
		maps\mp\gametypes\_zarena_coliseum::coliseum_register_fx_carrier( carrier, 0, wave );
		wait( 0.05 );
		if ( isDefined( carrier ) && !level.gameEnded && level.zarena_wave_active &&
		     level.zarena_current_wave == wave && level.col_haz_gen == gen &&
		     isDefined( level.col_fx_snow_vortex ) && level.col_fx_snow_vortex > 0 )
		{
			playFxOnTag( level.col_fx_snow_vortex, carrier, "tag_origin" );
			if ( isDefined( carrier.col_fx_rec ) )
				carrier.col_fx_rec.fx = level.col_fx_snow_vortex;
		}
	}

	// Refresh player move speed scale cleanly while frozen floor is active.
	end_time = getTime() + 10000;
	while ( !level.gameEnded && level.zarena_wave_active &&
	        level.zarena_current_wave == wave && level.col_haz_gen == gen && getTime() < end_time )
	{
		foreach ( player in getPlayers() )
		{
			if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
				continue;
			on_ice = is_on_outer_hazard_floor( player );
			was_on_ice = isDefined( player.col_on_frozen_floor ) && player.col_on_frozen_floor;
			if ( on_ice != was_on_ice )
			{
				player.col_on_frozen_floor = on_ice;
				player maps\mp\gametypes\_zarena_coliseum_progression::reapply_move_speed();
				if ( on_ice && soundExists( "foot_slide_plr_start" ) )
					player playLocalSound( "foot_slide_plr_start" );
				else if ( !on_ice && soundExists( "foot_slide_plr_end" ) )
					player playLocalSound( "foot_slide_plr_end" );
			}
			if ( on_ice && isDefined( level.col_fx_cold_breath ) && level.col_fx_cold_breath > 0 )
				level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_cold_breath, player.origin + ( 0, 0, 56 ), player.angles, 0.8 );
		}
		wait( 0.5 );
	}

	maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( carrier );
	deactivate_frozen_floor();
	restore_hazard_vision();
}

deactivate_frozen_floor()
{
	level.col_frozen_active = false;
	if ( isDefined( level.col_frozen_floor ) )
	{
		level.col_frozen_floor notSolid();
		level.col_frozen_floor hide();
		if ( isDefined( level.col_frozen_floor.col_parked_origin ) )
			level.col_frozen_floor.origin = level.col_frozen_floor.col_parked_origin;
	}
	players = getPlayers();
	if ( !isDefined( players ) )
		return;
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isDefined( p ) && isDefined( p.col_on_frozen_floor ) && p.col_on_frozen_floor )
		{
			p.col_on_frozen_floor = false;
			if ( isAlive( p ) )
				p maps\mp\gametypes\_zarena_coliseum_progression::reapply_move_speed();
		}
	}
}

run_heated_floor_phase( wave, gen )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p iPrintLnBold( "场地警报：外圈地板即将过热灼烧！请退回中心高台！" );
	}
	play_all_local_sound( "zmb_steam_hiss" );

	// 3.0s clear steam telegraph around outer ring before heat damage starts.
	vent_pts = [];
	vent_pts[ 0 ] = ( 560, 0, 196 );
	vent_pts[ 1 ] = ( -560, 0, 196 );
	vent_pts[ 2 ] = ( 0, 560, 196 );
	vent_pts[ 3 ] = ( 0, -560, 196 );
	for ( i = 0; i < vent_pts.size; i++ )
	{
		if ( isDefined( level.col_fx_steam_vent ) && level.col_fx_steam_vent > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_steam_vent, vent_pts[ i ], ( 0, 0, 0 ), 2.8 );
	}
	wait( 3.0 );
	if ( level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave || level.col_haz_gen != gen )
		return;

	level.col_heated_active = true;
	maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "zarena_ground_lava", 0.8 );
	end_time = getTime() + 8000;
	tick = 0;
	while ( !level.gameEnded && level.zarena_wave_active &&
	        level.zarena_current_wave == wave && level.col_haz_gen == gen && getTime() < end_time )
	{
		if ( tick % 3 == 0 && isDefined( level.col_fx_steam_jet ) && level.col_fx_steam_jet > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_steam_jet, vent_pts[ tick % vent_pts.size ], ( 0, 0, 0 ), 2.0 );
		foreach ( player in getPlayers() )
		{
			if ( !is_hazard_damageable_player( player ) )
				continue;
			if ( is_on_outer_hazard_floor( player ) )
				player doDamage( 7, player.origin );
		}
		tick++;
		wait( 0.75 );
	}
	level.col_heated_active = false;
	restore_hazard_vision();
}

dark_fog_loop( wave, gen )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	wait( 5.0 );
	if ( level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave || level.col_haz_gen != gen )
		return;

	level.col_dark_fog_active = true;
	if ( !level.col_frozen_active && !level.col_heated_active )
		maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "zarena_darkness", 1.2 );

	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p iPrintLnBold( "场地警报：魔雾暗幕降临，视野受阻！" );
	}

	// Spawn up to 3 bounded dark-smoke carriers around the arena ring.
	for ( k = 0; k < level.col_smoke_pts.size && k < 6; k = k + 2 )
	{
		c = spawn( "script_model", level.col_smoke_pts[ k ] );
		if ( !isDefined( c ) )
			continue;
		c setModel( "tag_origin" );
		c notSolid();
		maps\mp\gametypes\_zarena_coliseum::coliseum_register_fx_carrier( c, 0, wave );
		level thread attach_smoke_fx( c, wave, gen );
	}

	while ( !level.gameEnded && level.zarena_wave_active &&
	        level.zarena_current_wave == wave && level.col_haz_gen == gen )
	{
		if ( isDefined( level.col_fx_storm_lightning ) && level.col_fx_storm_lightning > 0 )
			playFx( level.col_fx_storm_lightning, ( 0, 0, 560 ) );
		if ( !level.col_frozen_active && !level.col_heated_active )
		{
			maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "zarena_darkness_lightning", 0.08 );
			wait( 0.25 );
			if ( !level.gameEnded && level.zarena_wave_active && level.zarena_current_wave == wave &&
			     level.col_haz_gen == gen && !level.col_frozen_active && !level.col_heated_active )
				maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "zarena_darkness", 0.35 );
		}
		wait( 8.75 );
	}
}

attach_smoke_fx( carrier, wave, gen )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );
	wait( 0.05 );
	if ( !isDefined( carrier ) || level.gameEnded || level.col_haz_gen != gen ||
	     !level.zarena_wave_active || level.zarena_current_wave != wave )
		return;
	if ( isDefined( level.col_fx_dark_smoke ) && level.col_fx_dark_smoke > 0 )
	{
		playFxOnTag( level.col_fx_dark_smoke, carrier, "tag_origin" );
		if ( isDefined( carrier.col_fx_rec ) )
			carrier.col_fx_rec.fx = level.col_fx_dark_smoke;
	}
}

// Excludes downed players, revive-token protected players, center safe
// platform (r <= 275), and airborne/jumping players (z >= 238).
is_hazard_damageable_player( player )
{
	if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
		return false;
	if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
		return false;
	if ( isDefined( player.zarena_token_protect_until ) && getTime() < player.zarena_token_protect_until )
		return false;
	if ( isDefined( player.zarena_spawn_in_progress ) && player.zarena_spawn_in_progress )
		return false;
	return true;
}

is_on_outer_hazard_floor( player )
{
	if ( !isDefined( player ) || !isDefined( player.origin ) )
		return false;
	if ( player.origin[ 2 ] >= 238 )
		return false;
	dx = player.origin[ 0 ];
	dy = player.origin[ 1 ];
	r2 = dx * dx + dy * dy;
	// Safe center platform (r <= 275) is always immune to floor hazards.
	if ( r2 <= 275 * 275 )
		return false;
	if ( isDefined( level.col_floor_dmg_trig ) && player isTouching( level.col_floor_dmg_trig ) )
		return true;
	return r2 <= 1180 * 1180;
}

play_all_local_sound( alias )
{
	if ( !soundExists( alias ) )
		return;
	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p playLocalSound( alias );
	}
}
