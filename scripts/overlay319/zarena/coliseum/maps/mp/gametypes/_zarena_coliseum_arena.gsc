// Zombie Arena - Coliseum (za_coliseum) arena geometry, 6-lane gate state
// machine, crawler wall-drop anchors, and full-tunnel electricity turrets.
// SPDX-License-Identifier: AGPL-3.0-or-later

precache()
{
	precacheModel( "tag_origin" );
	precacheString( &"ZARENA_TRAP_ACTIVATE" );
	precacheString( &"ZARENA_TRAP_COOLDOWN" );

	level.col_fx_gate_forcefield = loadFX( "maps/zombie_arena/fx_za_gate_forcefield" );
	level.col_fx_transform_door = loadFX( "maps/zombie_arena/fx_za_transform_door" );
	level.col_fx_electric_arc = loadFX( "shrines/electrictrap_lightning_large" );
	level.col_fx_tesla_shock = loadFX( "maps/zombie/fx_zombie_tesla_shock" );
	level.col_fx_lightning_charge = loadFX( "maps/zombie_arena/fx_za_lightning_gun_charge" );
	level.col_fx_lightning_tracer = loadFX( "zombie/arena/tesla_bolt" );
	level.col_fx_lightning_ball = loadFX( "maps/zombie_arena/fx_za_lightning_ball" );
	level.col_fx_trap_hit = loadFX( "zombie/arena/trap_hit" );
}

init()
{
	level.col_lane_gen = 0;
	level.col_open_lanes = [];
	level.col_lanes = [];
	level.col_turrets = [];
	level.col_inner_goals = [];

	goals = getEntArray( "innercircle_goal", "targetname" );
	if ( isDefined( goals ) )
	{
		for ( i = 0; i < goals.size; i++ )
			level.col_inner_goals[ level.col_inner_goals.size ] = goals[ i ].origin;
	}

	init_lanes();
	init_turrets();
}

init_lanes()
{
	all_panels = getEntArray( "lane_panel", "targetname" );
	all_tdoor = getEntArray( "transform_door", "targetname" );
	all_flames = getEntArray( "door_flames", "targetname" );
	all_spawns = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "zombie_spawn", "targetname" );

	for ( lane_id = 1; lane_id <= 6; lane_id++ )
	{
		lane = spawnStruct();
		lane.id = lane_id;
		lane.state = "CLOSED";
		lane.doors = getEntArray( "zdoor_animated_" + lane_id, "targetname" );
		lane.ai_clips = getEntArray( "lane_ai_clip_" + lane_id, "targetname" );
		lane.indicators = getEntArray( "indicator_lane_" + lane_id, "targetname" );
		lane.doorframes = getEntArray( "indicator_doorframe_" + lane_id, "targetname" );
		lane.crawler_starts = [];
		lane.panels = [];
		lane.transform_doors = [];
		lane.flame_triggers = [];
		lane.spawns = [];
		lane.anchor = undefined;

		// Cache base-map crawler wall-drop anchors (crawler_start_lane_1..6).
		cstarts = getEntArray( "crawler_start_lane_" + lane_id, "targetname" );
		if ( isDefined( cstarts ) )
		{
			for ( i = 0; i < cstarts.size; i++ )
			{
				if ( isDefined( cstarts[ i ].origin ) )
					lane.crawler_starts[ lane.crawler_starts.size ] = cstarts[ i ].origin;
			}
		}

		if ( isDefined( lane.doors ) && lane.doors.size > 0 )
			lane.anchor = lane.doors[ 0 ].origin;
		else if ( isDefined( lane.ai_clips ) && lane.ai_clips.size > 0 )
			lane.anchor = lane.ai_clips[ 0 ].origin;
		else
			lane.anchor = ( 0, 0, 200 );

		if ( isDefined( lane.doors ) )
		{
			for ( i = 0; i < lane.doors.size; i++ )
				lane.doors[ i ].col_base_origin = lane.doors[ i ].origin;
		}

		if ( isDefined( all_tdoor ) )
		{
			for ( i = 0; i < all_tdoor.size; i++ )
			{
				td = all_tdoor[ i ];
				matched = false;
				if ( isDefined( td.script_index ) && ( "" + td.script_index ) == ( "" + lane_id ) )
					matched = true;
				else if ( !isDefined( td.script_index ) && distanceSquared( td.origin, lane.anchor ) < 250 * 250 )
					matched = true;
				if ( matched )
					lane.transform_doors[ lane.transform_doors.size ] = td;
			}
		}

		if ( isDefined( all_flames ) )
		{
			for ( i = 0; i < all_flames.size; i++ )
			{
				fl = all_flames[ i ];
				if ( isDefined( fl.script_noteworthy ) && ( "" + fl.script_noteworthy ) == ( "" + lane_id ) )
					lane.flame_triggers[ lane.flame_triggers.size ] = fl;
			}
		}

		tag = "lane_" + lane_id;
		if ( isDefined( all_spawns ) )
		{
			for ( i = 0; i < all_spawns.size; i++ )
			{
				sp = all_spawns[ i ];
				if ( isDefined( sp.script_noteworthy ) && sp.script_noteworthy == tag && isDefined( sp.origin ) )
					lane.spawns[ lane.spawns.size ] = sp.origin;
			}
		}

		radial = ( lane.anchor[ 0 ], lane.anchor[ 1 ], 0 );
		rlen = length( radial );
		if ( rlen > 1 )
			lane.mouth_origin = ( radial[ 0 ] * 820 / rlen, radial[ 1 ] * 820 / rlen, 220 );
		else
			lane.mouth_origin = ( 504, 0, 220 );

		level.col_lanes[ lane_id ] = lane;
	}

	if ( isDefined( all_panels ) )
	{
		for ( i = 0; i < all_panels.size; i++ )
		{
			panel = all_panels[ i ];
			panel.col_base_origin = panel.origin;
			best_id = 1;
			best_d = 99999999;
			for ( lane_id = 1; lane_id <= 6; lane_id++ )
			{
				d = distanceSquared( panel.origin, level.col_lanes[ lane_id ].anchor );
				if ( d < best_d )
				{
					best_d = d;
					best_id = lane_id;
				}
			}
			l = level.col_lanes[ best_id ];
			l.panels[ l.panels.size ] = panel;
		}
	}

	total_spawns = 0;
	total_crawlers = 0;
	for ( lane_id = 1; lane_id <= 6; lane_id++ )
	{
		lane = level.col_lanes[ lane_id ];
		total_spawns = total_spawns + lane.spawns.size;
		total_crawlers = total_crawlers + lane.crawler_starts.size;
		apply_lane_closed_immediate( lane );
	}
	codolprintln( "CoDOL zarena coliseum arena: 6 lanes initialized, zombie_spawn=" + total_spawns + " crawler_starts=" + total_crawlers );
}

apply_lane_closed_immediate( lane )
{
	lane.state = "CLOSED";
	if ( isDefined( lane.doors ) )
	{
		for ( i = 0; i < lane.doors.size; i++ )
		{
			lane.doors[ i ].origin = lane.doors[ i ].col_base_origin;
			lane.doors[ i ] show();
		}
	}
	if ( isDefined( lane.panels ) )
	{
		for ( i = 0; i < lane.panels.size; i++ )
		{
			p = lane.panels[ i ];
			p.origin = p.col_base_origin;
			p show();
			if ( isDefined( p.classname ) && p.classname == "script_brushmodel" )
			{
				p solid();
				if ( isDefined( p.script_noteworthy ) && p.script_noteworthy == "disconnect_paths" )
					p disconnectPaths();
			}
		}
	}
	if ( isDefined( lane.ai_clips ) )
	{
		for ( i = 0; i < lane.ai_clips.size; i++ )
			lane.ai_clips[ i ] solid();
	}
	if ( isDefined( lane.transform_doors ) )
	{
		for ( i = 0; i < lane.transform_doors.size; i++ )
			lane.transform_doors[ i ] show();
	}
	if ( isDefined( lane.indicators ) )
	{
		for ( i = 0; i < lane.indicators.size; i++ )
			lane.indicators[ i ] hide();
	}
}

open_wave_lanes( lane_count, wave )
{
	if ( !isDefined( level.col_lanes ) || level.col_lanes.size < 6 )
		return;
	if ( lane_count < 1 )
		lane_count = 1;
	if ( lane_count > 6 )
		lane_count = 6;

	level.col_lane_gen++;
	gen = level.col_lane_gen;
	level.col_open_lanes = [];

	chosen = [];
	start_idx = ( wave - 1 ) % 6;
	step = 1;
	if ( lane_count == 2 )
		step = 3;
	else if ( lane_count == 3 )
		step = 2;

	for ( k = 0; k < lane_count; k++ )
	{
		lane_id = ( ( start_idx + k * step ) % 6 ) + 1;
		dup = false;
		for ( j = 0; j < chosen.size; j++ )
		{
			if ( chosen[ j ] == lane_id )
				dup = true;
		}
		if ( dup )
		{
			for ( alt = 1; alt <= 6; alt++ )
			{
				used = false;
				for ( j = 0; j < chosen.size; j++ )
				{
					if ( chosen[ j ] == alt )
						used = true;
				}
				if ( !used )
				{
					lane_id = alt;
					break;
				}
			}
		}
		chosen[ chosen.size ] = lane_id;
	}

	for ( i = 0; i < chosen.size; i++ )
	{
		lane = level.col_lanes[ chosen[ i ] ];
		if ( isDefined( lane ) )
			level thread transition_lane_open( lane, gen );
	}

	wait( 1.35 );
	if ( level.gameEnded || level.col_lane_gen != gen )
		return;

	desc = "";
	for ( i = 0; i < chosen.size; i++ )
	{
		lane = level.col_lanes[ chosen[ i ] ];
		if ( isDefined( lane ) && lane.state == "OPEN" )
		{
			level.col_open_lanes[ level.col_open_lanes.size ] = lane;
			if ( desc != "" )
				desc = desc + ",";
			desc = desc + lane.id;
		}
	}
	codolprintln( "CoDOL zarena coliseum arena: wave " + wave + " opened lanes [" + desc + "]" );
}

transition_lane_open( lane, gen )
{
	if ( level.gameEnded || level.col_lane_gen != gen )
		return;
	if ( lane.state == "OPEN" )
		return;
	lane.state = "OPENING";

	if ( isDefined( lane.indicators ) )
	{
		for ( i = 0; i < lane.indicators.size; i++ )
			lane.indicators[ i ] show();
	}

	if ( isDefined( lane.doors ) && lane.doors.size > 0 )
	{
		if ( soundExists( "zmb_door_open_st" ) )
			lane.doors[ 0 ] playSound( "zmb_door_open_st" );
		for ( i = 0; i < lane.doors.size; i++ )
		{
			d = lane.doors[ i ];
			d moveTo( d.col_base_origin + ( 0, 0, 168 ), 1.1, 0.2, 0.2 );
		}
	}
	if ( isDefined( lane.panels ) )
	{
		if ( lane.panels.size > 0 && soundExists( "zmb_panel_up" ) )
			lane.panels[ 0 ] playSound( "zmb_panel_up" );
		for ( i = 0; i < lane.panels.size; i++ )
		{
			if ( level.gameEnded || level.col_lane_gen != gen )
				return;
			p = lane.panels[ i ];
			if ( isDefined( p.classname ) && p.classname == "script_brushmodel" )
			{
				p notSolid();
				if ( isDefined( p.script_noteworthy ) && p.script_noteworthy == "disconnect_paths" )
					p connectPaths();
			}
			p moveTo( p.col_base_origin + ( 0, 0, 168 ), 1.1, 0.2, 0.2 );
		}
	}
	if ( level.gameEnded || level.col_lane_gen != gen )
		return;
	if ( isDefined( lane.ai_clips ) )
	{
		for ( i = 0; i < lane.ai_clips.size; i++ )
			lane.ai_clips[ i ] notSolid();
	}
	if ( isDefined( lane.transform_doors ) )
	{
		for ( i = 0; i < lane.transform_doors.size; i++ )
			lane.transform_doors[ i ] hide();
	}

	wait( 1.15 );
	if ( level.gameEnded || level.col_lane_gen != gen )
		return;
	if ( isDefined( lane.doors ) && lane.doors.size > 0 && soundExists( "zmb_door_open_end" ) )
		lane.doors[ 0 ] playSound( "zmb_door_open_end" );
	lane.state = "OPEN";
}

close_all_lanes()
{
	if ( !isDefined( level.col_lanes ) || level.col_lanes.size < 6 )
		return;
	level.col_lane_gen++;
	gen = level.col_lane_gen;
	level.col_open_lanes = [];

	any_open = false;
	for ( lane_id = 1; lane_id <= 6; lane_id++ )
	{
		lane = level.col_lanes[ lane_id ];
		if ( !isDefined( lane ) || lane.state == "CLOSED" )
			continue;
		any_open = true;
		level thread transition_lane_close( lane, gen );
	}
	if ( any_open )
		wait( 1.2 );
}

transition_lane_close( lane, gen )
{
	if ( level.gameEnded || level.col_lane_gen != gen )
		return;
	lane.state = "CLOSING";
	if ( isDefined( lane.doors ) )
	{
		for ( i = 0; i < lane.doors.size; i++ )
		{
			d = lane.doors[ i ];
			d moveTo( d.col_base_origin, 1.0, 0.15, 0.15 );
		}
	}
	if ( isDefined( lane.panels ) )
	{
		if ( lane.panels.size > 0 && soundExists( "zmb_panel_down" ) )
			lane.panels[ 0 ] playSound( "zmb_panel_down" );
		for ( i = 0; i < lane.panels.size; i++ )
		{
			p = lane.panels[ i ];
			p moveTo( p.col_base_origin, 1.0, 0.15, 0.15 );
		}
	}
	wait( 1.05 );
	if ( level.gameEnded || level.col_lane_gen != gen )
		return;
	apply_lane_closed_immediate( lane );
}

pick_lane_spawn( cursor )
{
	res = spawnStruct();
	res.lane = undefined;

	if ( isDefined( level.col_open_lanes ) && level.col_open_lanes.size > 0 )
	{
		lane = level.col_open_lanes[ cursor % level.col_open_lanes.size ];
		if ( isDefined( lane ) && lane.state == "OPEN" && isDefined( lane.spawns ) && lane.spawns.size > 0 )
		{
			idx = randomInt( lane.spawns.size );
			res.origin = lane.spawns[ idx ];
			res.lane = lane;
			return res;
		}
	}
	fallback = maps\mp\gametypes\_zarena_coliseum::coliseum_zombie_spawns();
	res.origin = fallback[ cursor % fallback.size ];
	return res;
}

// Picks an authored crawler wall-drop origin from an OPEN lane when available.
pick_crawler_wall_origin( lane )
{
	if ( isDefined( lane ) && lane.state == "OPEN" && isDefined( lane.crawler_starts ) && lane.crawler_starts.size > 0 )
		return lane.crawler_starts[ randomInt( lane.crawler_starts.size ) ];
	return undefined;
}

watch_tunnel_progress( ai, lane )
{
	ai endon( "death" );
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	if ( !isDefined( lane ) || !isDefined( lane.mouth_origin ) )
		return;
	anchor = ai.origin;
	stalled = 0;
	elapsed = 0;
	repath_tried = false;

	while ( elapsed < 75 )
	{
		wait( 1.0 );
		if ( !isDefined( ai ) || !isAlive( ai ) || level.gameEnded )
			return;
		r2 = ai.origin[ 0 ] * ai.origin[ 0 ] + ai.origin[ 1 ] * ai.origin[ 1 ];
		// Keep watching until the zombie fully clears the doorway/lane_panel
		// into the open arena floor (R <= 900).
		if ( r2 <= 900 * 900 )
			return;

		target = maps\mp\gametypes\_zarena_coliseum::coliseum_closest_player( ai.origin );
		if ( !isDefined( target ) )
		{
			anchor = ai.origin;
			stalled = 0;
			continue;
		}

		elapsed++;
		moved2 = distanceSquared( ai.origin, anchor );
		if ( moved2 >= 40 * 40 )
		{
			anchor = ai.origin;
			stalled = 0;
			repath_tried = false;
			continue;
		}

		stalled++;
		if ( stalled == 3 && !repath_tried )
		{
			repath_tried = true;
			if ( lane.state == "OPEN" && !level.gameEnded )
				ai setGoalPos( lane.mouth_origin );
		}
		else if ( stalled >= 6 )
		{
			if ( lane.state == "OPEN" && !level.gameEnded )
			{
				ai forceTeleport( lane.mouth_origin, ( 0, randomInt( 360 ), 0 ) );
				codolprintln( "CoDOL zarena coliseum arena: nudged stalled tunnel actor " + ai getEntityNumber() + " to lane " + lane.id + " mouth (stalled=" + stalled + "s)" );
			}
			return;
		}
	}

	if ( isDefined( ai ) && isAlive( ai ) && !level.gameEnded && lane.state == "OPEN" )
	{
		r2 = ai.origin[ 0 ] * ai.origin[ 0 ] + ai.origin[ 1 ] * ai.origin[ 1 ];
		if ( r2 > 900 * 900 )
		{
			ai forceTeleport( lane.mouth_origin, ( 0, randomInt( 360 ), 0 ) );
			codolprintln( "CoDOL zarena coliseum arena: nudged overtime tunnel actor " + ai getEntityNumber() + " to lane " + lane.id + " mouth" );
		}
	}
}

// Secondary anti-stuck safety net for any ground zombie wedged near outer
// doorways or pillars (R > 920) after leaving or bypassing a lane tunnel.
watch_arena_unstuck( ai )
{
	ai endon( "death" );
	ai endon( "col_retired" );
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	wait( 8.0 );
	anchor = ai.origin;
	stalled = 0;
	for ( ;; )
	{
		wait( 1.5 );
		if ( !isDefined( ai ) || !isAlive( ai ) || level.gameEnded )
			return;
		if ( isDefined( ai.col_is_aerial ) && ai.col_is_aerial )
			return;
		if ( distanceSquared( ai.origin, anchor ) >= 36 * 36 )
		{
			anchor = ai.origin;
			stalled = 0;
			continue;
		}
		stalled++;
		if ( stalled >= 4 )
		{
			// Only rescue if wedged near outer perimeter/closed door (R > 880).
			r2 = ai.origin[ 0 ] * ai.origin[ 0 ] + ai.origin[ 1 ] * ai.origin[ 1 ];
			if ( r2 > 880 * 880 )
			{
				rlen = length( ( ai.origin[ 0 ], ai.origin[ 1 ], 0 ) );
				if ( rlen > 1 )
					safe = ( ai.origin[ 0 ] * 760 / rlen, ai.origin[ 1 ] * 760 / rlen, 212 );
				else
					safe = ( 0, -520, 212 );
				ai forceTeleport( safe, ( 0, randomInt( 360 ), 0 ) );
				codolprintln( "CoDOL zarena coliseum arena: unstuck perimeter actor " + ai getEntityNumber() + " -> " + safe );
			}
			anchor = ai.origin;
			stalled = 0;
		}
	}
}

// ---------------------------------------------------------------------------
// 6 Electricity Turrets (full retail radial tunnel beam: R=786 -> R=1968, r=128)
// Measured endpoints from zarena_addon_za_coliseum.ff.type42.ents.txt:
//   me2_1: (0,-786,252) -> (0,-1968,252)
//   me2_2: (-679,-391,252) -> (-1710,-977,252)
//   me2_3: (-680,393,250) -> (-1711,991,250)
//   me2_4: (0,783,252) -> (0,1956,252)
//   me2_5: (679,392,252) -> (1713,990,256)
//   me2_6: (686.5,-396.5,252) -> (1703,-982,252)
// ---------------------------------------------------------------------------

turret_beam_endpoints( linkname, fallback_origin )
{
	pair = [];
	if ( linkname == "me2_1" )
	{
		pair[ 0 ] = ( 0, -786, 252 );
		pair[ 1 ] = ( 0, -1968, 252 );
		return pair;
	}
	if ( linkname == "me2_2" )
	{
		pair[ 0 ] = ( -679, -391, 252 );
		pair[ 1 ] = ( -1710, -977, 252 );
		return pair;
	}
	if ( linkname == "me2_3" )
	{
		pair[ 0 ] = ( -680, 393, 250 );
		pair[ 1 ] = ( -1711, 991, 250 );
		return pair;
	}
	if ( linkname == "me2_4" )
	{
		pair[ 0 ] = ( 0, 783, 252 );
		pair[ 1 ] = ( 0, 1956, 252 );
		return pair;
	}
	if ( linkname == "me2_5" )
	{
		pair[ 0 ] = ( 679, 392, 252 );
		pair[ 1 ] = ( 1713, 990, 256 );
		return pair;
	}
	if ( linkname == "me2_6" )
	{
		pair[ 0 ] = ( 686.5, -396.5, 252 );
		pair[ 1 ] = ( 1703, -982, 252 );
		return pair;
	}
	dir = vectorNormalize( ( fallback_origin[ 0 ], fallback_origin[ 1 ], 0 ) );
	pair[ 0 ] = fallback_origin + dir * 90 + ( 0, 0, 60 );
	pair[ 1 ] = fallback_origin + dir * 1250 + ( 0, 0, 60 );
	return pair;
}

init_turrets()
{
	models = getEntArray( "electricity_turrets", "targetname" );
	triggers = getEntArray( "trigger_use", "classname" );
	if ( !isDefined( models ) || models.size < 1 || !isDefined( triggers ) || triggers.size < 1 )
		return;

	paired = 0;
	for ( i = 0; i < models.size; i++ )
	{
		mdl = models[ i ];
		if ( !isDefined( mdl.script_linkname ) )
			continue;
		trig = undefined;
		for ( j = 0; j < triggers.size; j++ )
		{
			if ( isDefined( triggers[ j ].script_linkto ) && triggers[ j ].script_linkto == mdl.script_linkname )
			{
				trig = triggers[ j ];
				break;
			}
		}
		if ( !isDefined( trig ) )
			continue;

		turret = spawnStruct();
		turret.id = mdl.script_linkname;
		turret.model = mdl;
		turret.trigger = trig;
		turret.trig_base = trig.origin;
		turret.state = "READY";
		beam = turret_beam_endpoints( turret.id, mdl.origin );
		turret.beam_start = beam[ 0 ];
		turret.beam_end = beam[ 1 ];
		level.col_turrets[ level.col_turrets.size ] = turret;
		paired++;
		level thread turret_think( turret );
	}
	codolprintln( "CoDOL zarena coliseum arena: electricity turrets paired=" + paired );
}

turret_enable_trigger( turret, enabled, hint )
{
	if ( !isDefined( turret.trigger ) )
		return;
	if ( enabled )
	{
		turret.trigger.origin = turret.trig_base;
		if ( isDefined( hint ) )
			turret.trigger setHintString( hint );
	}
	else
	{
		turret.trigger.origin = turret.trig_base - ( 0, 0, 10000 );
	}
}

turret_think( turret )
{
	level endon( "zarena_end_game" );

	turret.trigger setCursorHint( "HINT_NOICON" );
	turret_enable_trigger( turret, true, &"ZARENA_TRAP_ACTIVATE" );

	for ( ;; )
	{
		turret.trigger waittill( "trigger", player );
		if ( level.gameEnded )
			return;
		if ( !isDefined( player ) || !isPlayer( player ) || !isAlive( player ) ||
		     maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
			continue;
		if ( !isDefined( level.zarena_wave_active ) || !level.zarena_wave_active )
		{
			player iPrintLn( "波次开始后方可激活电网炮塔" );
			continue;
		}
		if ( turret.state != "READY" )
			continue;

		turret.state = "ACTIVE";
		turret_enable_trigger( turret, false, undefined );
		turret_run_active( turret, player );
		if ( level.gameEnded )
			return;

		turret.state = "COOLDOWN";
		if ( soundExists( "ltn_trap_alarm_dorm" ) )
			turret.model playSound( "ltn_trap_alarm_dorm" );
		wait( 32 );
		if ( level.gameEnded )
			return;
		turret.state = "READY";
		if ( soundExists( "ltn_trap_alarm_rdy" ) )
			turret.model playSound( "ltn_trap_alarm_rdy" );
		turret_enable_trigger( turret, true, &"ZARENA_TRAP_ACTIVATE" );
	}
}

point_to_segment_dist_sq( pt, a, b )
{
	ab = b - a;
	ab_len2 = vectorDot( ab, ab );
	if ( ab_len2 <= 1.0 )
		return distanceSquared( pt, a );
	ap = pt - a;
	t = vectorDot( ap, ab ) / ab_len2;
	if ( t < 0.0 )
		t = 0.0;
	if ( t > 1.0 )
		t = 1.0;
	closest = a + ab * t;
	return distanceSquared( pt, closest );
}

turret_run_active( turret, activator )
{
	wave = level.zarena_current_wave;
	muzzle = turret.beam_start;
	mid_pt = ( turret.beam_start + turret.beam_end ) * 0.5;
	far_pt = turret.beam_start + ( turret.beam_end - turret.beam_start ) * 0.78;

	if ( soundExists( "ltn_trap_raise_st" ) )
		turret.model playSound( "ltn_trap_raise_st" );
	if ( isDefined( level.col_fx_lightning_charge ) && level.col_fx_lightning_charge > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_lightning_charge, muzzle, ( 0, 0, 0 ), 0.9 );
	wait( 0.55 );
	if ( level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave )
		return;

	if ( soundExists( "ltn_trap_raise_end" ) )
		turret.model playSound( "ltn_trap_raise_end" );
	if ( soundExists( "trap_fire" ) )
		turret.model playSound( "trap_fire" );
	if ( soundExists( "zmb_elec_start" ) )
		turret.model playSound( "zmb_elec_start" );

	// Spawn 2 bounded beam FX carriers (muzzle + mid-tunnel) so the entire lane
	// crackles visibly with high-voltage arcs.
	carriers = [];
	pts = [];
	pts[ 0 ] = muzzle;
	pts[ 1 ] = mid_pt;
	for ( k = 0; k < pts.size; k++ )
	{
		c = spawn( "script_model", pts[ k ] );
		if ( !isDefined( c ) )
			continue;
		c setModel( "tag_origin" );
		c notSolid();
		maps\mp\gametypes\_zarena_coliseum::coliseum_register_fx_carrier( c, 0, wave );
		carriers[ carriers.size ] = c;
	}
	wait( 0.05 );
	if ( !level.gameEnded && level.zarena_wave_active && level.zarena_current_wave == wave )
	{
		for ( k = 0; k < carriers.size; k++ )
		{
			if ( isDefined( carriers[ k ] ) && isDefined( level.col_fx_electric_arc ) && level.col_fx_electric_arc > 0 )
			{
				playFxOnTag( level.col_fx_electric_arc, carriers[ k ], "tag_origin" );
				if ( isDefined( carriers[ k ].col_fx_rec ) )
					carriers[ k ].col_fx_rec.fx = level.col_fx_electric_arc;
			}
		}
	}

	end_time = getTime() + 12000;
	pulse = 0;
	while ( !level.gameEnded && isDefined( level.zarena_wave_active ) && level.zarena_wave_active &&
	        level.zarena_current_wave == wave && getTime() < end_time )
	{
		if ( pulse % 2 == 0 )
		{
			if ( isDefined( level.col_fx_lightning_tracer ) && level.col_fx_lightning_tracer > 0 )
				level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_lightning_tracer, muzzle, ( 0, 0, 0 ), 0.9 );
			if ( isDefined( level.col_fx_lightning_ball ) && level.col_fx_lightning_ball > 0 )
				level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_lightning_ball, far_pt, ( 0, 0, 0 ), 0.9 );
		}
		pulse++;

		if ( isDefined( level.zarena_enemies ) )
		{
			zapped = 0;
			for ( i = 0; i < level.zarena_enemies.size; i++ )
			{
				ai = level.zarena_enemies[ i ];
				if ( !isDefined( ai ) || !isAlive( ai ) )
					continue;
				// Check both turret close zone (260u) and full tunnel beam capsule (r=160u).
				in_close = distanceSquared( ai.origin, turret.model.origin ) <= 260 * 260;
				in_beam = point_to_segment_dist_sq( ai.origin + ( 0, 0, 40 ), turret.beam_start, turret.beam_end ) <= 165 * 165;
				if ( !in_close && !in_beam )
					continue;

				dmg = 75;
				if ( isDefined( ai.zarena_is_boss ) && ai.zarena_is_boss )
					dmg = 45;
				else if ( isDefined( ai.zarena_is_miniboss ) && ai.zarena_is_miniboss )
					dmg = 55;
				if ( isDefined( activator ) && isPlayer( activator ) )
					ai doDamage( dmg, muzzle, activator, turret.model, 0, "MOD_UNKNOWN", 0, "none" );
				else
					ai doDamage( dmg, muzzle );

				if ( zapped < 3 )
				{
					if ( isDefined( level.col_fx_tesla_shock ) && level.col_fx_tesla_shock > 0 )
						level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_tesla_shock, ai.origin + ( 0, 0, 40 ), ( 0, 0, 0 ), 0.9 );
					if ( isDefined( level.col_fx_trap_hit ) && level.col_fx_trap_hit > 0 )
						level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_trap_hit, ai.origin + ( 0, 0, 32 ), ( 0, 0, 0 ), 0.8 );
				}
				zapped++;
			}
			if ( zapped > 0 )
			{
				if ( soundExists( "trap_hit" ) )
					turret.model playSound( "trap_hit" );
				else if ( soundExists( "zmb_tesla_zap" ) )
					turret.model playSound( "zmb_tesla_zap" );
			}
		}
		wait( 0.45 );
	}

	for ( k = 0; k < carriers.size; k++ )
		maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( carriers[ k ] );
}
