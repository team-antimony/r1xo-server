// Clean-room Zarena match-state machine, intro camera pans, and launch-tube elevator.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_launch_system()
{
	if ( isDefined( level.za_launch_ready ) && level.za_launch_ready )
	{
		return;
	}
	level.za_launch_ready = true;
	level.za_intro_complete = false;
	level.za_intro_running = false;
	level.za_match_state = "init";
	level.za_trapdoors_open = false;
	level.za_pillars_lowered = false;
	level.za_active_cameras = [];

	collect_trapdoors();
	collect_pillars();
	collect_intro_nodes();
	level thread cleanup_intro_on_end();
	za_log( "launch system ready doorsL=" + level.za_doors_left.size + " doorsR=" + level.za_doors_right.size + " pillars=" + level.za_pillars.size + " nodes=" + level.za_intro_nodes.size );
}

set_match_state( state )
{
	if ( !isDefined( state ) || state == "" )
	{
		return;
	}
	if ( isDefined( level.za_match_state ) && level.za_match_state == state )
	{
		return;
	}
	level.za_match_state = state;
	za_log( "match_state -> " + state );
	level notify( "za_match_state", state );
	maps\mp\gametypes\_zarena_scoreboard::on_match_state( state );
}

collect_trapdoors()
{
	level.za_doors_left = [];
	level.za_doors_right = [];
	leftEnts = getEntArray( "trapdoor_left", "targetname" );
	rightEnts = getEntArray( "trapdoor_right", "targetname" );
	for ( i = 0; i < leftEnts.size; i++ )
	{
		level.za_doors_left[ i ] = build_trapdoor_rec( leftEnts[ i ], -54 );
	}
	for ( j = 0; j < rightEnts.size; j++ )
	{
		level.za_doors_right[ j ] = build_trapdoor_rec( rightEnts[ j ], 54 );
	}
}

build_trapdoor_rec( ent, fallbackDx )
{
	rec = spawnStruct();
	rec.ent = ent;
	rec.closed_pos = ent.origin;
	rec.open_pos = ent.origin + ( fallbackDx, 0, 0 );
	if ( isDefined( ent.target ) && ent.target != "" )
	{
		st = common_scripts\utility::getstruct( ent.target, "targetname" );
		if ( isDefined( st ) && isDefined( st.origin ) )
		{
			rec.open_pos = st.origin;
		}
	}
	return rec;
}

collect_pillars()
{
	level.za_pillars = [];
	ents = getEntArray( "zarena_pillar", "targetname" );
	fallbackDrop = -451;
	if ( za_is_coliseum() )
	{
		fallbackDrop = -636;
	}
	for ( i = 0; i < ents.size; i++ )
	{
		rec = spawnStruct();
		rec.ent = ents[ i ];
		rec.up_pos = ents[ i ].origin;
		rec.down_pos = ents[ i ].origin + ( 0, 0, fallbackDrop );
		if ( isDefined( ents[ i ].target ) && ents[ i ].target != "" )
		{
			st = common_scripts\utility::getstruct( ents[ i ].target, "targetname" );
			if ( isDefined( st ) && isDefined( st.origin ) )
			{
				rec.down_pos = st.origin;
			}
		}
		level.za_pillars[ i ] = rec;
	}
}

collect_intro_nodes()
{
	level.za_intro_nodes = [];
	for ( idx = 1; idx <= 4; idx++ )
	{
		ent = getEnt( "intro_node" + idx, "targetname" );
		if ( isDefined( ent ) )
		{
			node = spawnStruct();
			node.origin = ent.origin;
			node.angles = ( 0, 0, 0 );
			if ( isDefined( ent.angles ) )
			{
				node.angles = ent.angles;
			}
			node.exit_origin = ent.origin + ( 0, 0, 456 );
			level.za_intro_nodes[ level.za_intro_nodes.size ] = node;
		}
	}
	if ( level.za_intro_nodes.size < 4 )
	{
		level.za_intro_nodes = fallback_intro_nodes();
	}
}

fallback_intro_nodes()
{
	nodes = [];
	if ( za_is_coliseum() )
	{
		nodes[ 0 ] = make_intro_node( ( 160, 160, -192 ), ( 0, 225, 0 ), ( 112, 112, 264 ) );
		nodes[ 1 ] = make_intro_node( ( -160, 160, -192 ), ( 0, 315, 0 ), ( -112, 112, 264 ) );
		nodes[ 2 ] = make_intro_node( ( -160, -160, -192 ), ( 0, 45, 0 ), ( -112, -112, 264 ) );
		nodes[ 3 ] = make_intro_node( ( 160, -160, -192 ), ( 0, 135, 0 ), ( 112, -112, 264 ) );
		return nodes;
	}
	nodes[ 0 ] = make_intro_node( ( -8580.1, -128.6, -322 ), ( 0, 179, 0 ), ( -8580.1, -128.6, 134 ) );
	nodes[ 1 ] = make_intro_node( ( -8704, 29.9, -320 ), ( 0, 270, 0 ), ( -8704, 29.9, 136 ) );
	nodes[ 2 ] = make_intro_node( ( -8831.9, -128, -320 ), ( 0, 0, 0 ), ( -8831.9, -128, 136 ) );
	nodes[ 3 ] = make_intro_node( ( -8704, -289.9, -320 ), ( 0, 90, 0 ), ( -8704, -289.9, 136 ) );
	return nodes;
}

make_intro_node( origin, angles, exitOrigin )
{
	n = spawnStruct();
	n.origin = origin;
	n.angles = angles;
	n.exit_origin = exitOrigin;
	return n;
}

open_trapdoors( duration )
{
	if ( !isDefined( duration ) || duration < 0.05 )
	{
		duration = 0.75;
	}
	slide_trapdoor_list( level.za_doors_left, true, duration );
	slide_trapdoor_list( level.za_doors_right, true, duration );
	level.za_trapdoors_open = true;
	za_log( "trapdoors opened (" + ( level.za_doors_left.size + level.za_doors_right.size ) + ")" );
}

close_trapdoors( duration )
{
	if ( !isDefined( duration ) || duration < 0.05 )
	{
		duration = 0.75;
	}
	slide_trapdoor_list( level.za_doors_left, false, duration );
	slide_trapdoor_list( level.za_doors_right, false, duration );
	level.za_trapdoors_open = false;
	za_log( "trapdoors closed (" + ( level.za_doors_left.size + level.za_doors_right.size ) + ")" );
}

slide_trapdoor_list( list, opening, duration )
{
	if ( !isDefined( list ) )
	{
		return;
	}
	for ( i = 0; i < list.size; i++ )
	{
		rec = list[ i ];
		if ( !isDefined( rec ) || !isDefined( rec.ent ) )
		{
			continue;
		}
		dest = rec.closed_pos;
		if ( opening )
		{
			dest = rec.open_pos;
			rec.ent notSolid();
			if ( isDefined( level._effect[ "za_sparks" ] ) )
			{
				playFX( level._effect[ "za_sparks" ], rec.closed_pos + ( 0, 0, 12 ) );
			}
		}
		else
		{
			rec.ent solid();
		}
		rec.ent moveTo( dest, duration, duration * 0.15, duration * 0.15 );
	}
}

lower_pillars( duration )
{
	if ( !isDefined( level.za_pillars ) )
	{
		return;
	}
	for ( i = 0; i < level.za_pillars.size; i++ )
	{
		rec = level.za_pillars[ i ];
		if ( isDefined( rec ) && isDefined( rec.ent ) )
		{
			rec.ent moveTo( rec.down_pos, duration, duration * 0.1, duration * 0.1 );
		}
	}
	level.za_pillars_lowered = true;
}

raise_pillars( duration )
{
	if ( !isDefined( level.za_pillars ) )
	{
		return;
	}
	for ( i = 0; i < level.za_pillars.size; i++ )
	{
		rec = level.za_pillars[ i ];
		if ( isDefined( rec ) && isDefined( rec.ent ) )
		{
			rec.ent moveTo( rec.up_pos, duration, duration * 0.15, duration * 0.2 );
			if ( isDefined( level._effect[ "za_transform" ] ) )
			{
				playFX( level._effect[ "za_transform" ], rec.up_pos + ( 0, 0, 20 ) );
			}
		}
	}
	level.za_pillars_lowered = false;
}

intro_camera_spec( region )
{
	spec = spawnStruct();
	if ( za_is_coliseum() )
	{
		if ( region == "boss" )
		{
			spec.start_pos = ( 0, -680, 360 );
			spec.end_pos = ( 220, -620, 420 );
			spec.focus = ( 0, 0, 460 );
			return spec;
		}
		spec.start_pos = ( -728, -800, 648 );
		spec.end_pos = ( -360, -760, 560 );
		spec.focus = ( 0, 0, 260 );
		return spec;
	}
	return island_camera_spec( region );
}

island_camera_spec( region )
{
	spec = spawnStruct();
	if ( region == "jungle" )
	{
		spec.start_pos = ( -5644, 644, 740 );
		spec.end_pos = ( -6000, 520, 690 );
		spec.focus = ( -6152, 8, 596 );
	}
	else if ( region == "cavern" )
	{
		spec.start_pos = ( -4056, 292, 796 );
		spec.end_pos = ( -3900, 120, 740 );
		spec.focus = ( -3752, -200, 596 );
	}
	else if ( region == "fortress" )
	{
		spec.start_pos = ( 716, 464, 996 );
		spec.end_pos = ( 240, 180, 920 );
		spec.focus = ( -872, -832, 796 );
	}
	else if ( region == "boss" || region == "final_beach" )
	{
		spec.start_pos = ( -9224, -848, 512 );
		spec.end_pos = ( -9120, -520, 460 );
		spec.focus = ( -9820, -112, 120 );
	}
	else
	{
		spec.start_pos = ( -9224, -848, 512 );
		spec.end_pos = ( -9060, -340, 420 );
		spec.focus = ( -8704, -128, 160 );
	}
	return spec;
}

run_match_intro_and_launch()
{
	level endon( "zarena_end_game" );
	if ( getDvarInt( "zarena_skip_intro", 0 ) == 1 )
	{
		level.za_intro_complete = true;
		set_match_state( "wave_countdown" );
		return;
	}
	if ( isDefined( level.za_intro_complete ) && level.za_intro_complete )
	{
		return;
	}
	level.za_intro_running = true;
	set_match_state( "prematch_intro" );
	setDvar( "codol_zarenaSplash", 1 );
	if ( za_is_coliseum() )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_welcome_coliseum" );
	}
	else
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_match_start" + ( 1 + randomInt( 5 ) ) );
	}
	close_trapdoors( 0.1 );
	lower_pillars( 0.1 );
	place_players_in_tubes();
	run_players_camera_pan( "beach", 3.5 );

	set_match_state( "launch_intermission" );
	open_trapdoors( 0.8 );
	wait( 0.45 );
	raise_pillars( 2.0 );
	wait( 2.15 );
	release_players_from_tubes();
	wait( 0.6 );
	close_trapdoors( 0.8 );
	setDvar( "codol_zarenaSplash", 0 );
	level.za_intro_running = false;
	level.za_intro_complete = true;
}

place_players_in_tubes()
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		slot = i % level.za_intro_nodes.size;
		node = level.za_intro_nodes[ slot ];
		p unlink();
		p setOrigin( node.origin );
		p setPlayerAngles( node.angles );
		p freezeControls( true );
		p disableWeapons();
		p.za_in_launch_tube = true;
		if ( i < level.za_pillars.size && isDefined( level.za_pillars[ i ].ent ) )
		{
			p playerLinkTo( level.za_pillars[ i ].ent );
		}
	}
}

release_players_from_tubes()
{
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		p cameraUnlink();
		p unlink();
		if ( isDefined( p.za_in_launch_tube ) && p.za_in_launch_tube )
		{
			slot = i % level.za_intro_nodes.size;
			dest = za_safe_ground( level.za_intro_nodes[ slot ].exit_origin );
			p setOrigin( dest );
			p.za_in_launch_tube = false;
		}
		p freezeControls( false );
		p enableWeapons();
		p allowAds( true );
		p allowJump( true );
	}
}

run_players_camera_pan( region, duration )
{
	spec = intro_camera_spec( region );
	cam = spawn( "script_model", spec.start_pos );
	if ( codol_isModelMounted( "tag_origin" ) )
	{
		cam setModel( "tag_origin" );
	}
	cam.angles = vectortoangles( spec.focus - spec.start_pos );
	level.za_active_cameras[ level.za_active_cameras.size ] = cam;
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] cameraLinkTo( cam, "tag_origin" );
	}
	cam moveTo( spec.end_pos, duration, duration * 0.15, duration * 0.15 );
	cam rotateTo( vectortoangles( spec.focus - spec.end_pos ), duration, duration * 0.15, duration * 0.15 );
	wait( duration );
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) )
		{
			players[ i ] cameraUnlink();
		}
	}
	level.za_active_cameras = za_remove_item( level.za_active_cameras, cam );
	if ( isDefined( cam ) )
	{
		cam delete();
	}
}

run_region_warp_intro( wave, region )
{
	level endon( "zarena_end_game" );
	set_match_state( "region_transition" );
	if ( wave == 5 )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_pirate_intro" + ( 1 + randomInt( 3 ) ) );
	}
	else if ( region == "cavern" )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_area_transition_cavern" );
	}
	else if ( region == "fortress" )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_area_transition_fort" );
	}
	run_players_camera_pan( region, 2.4 );
}

run_boss_camera_intro( kind )
{
	level endon( "zarena_end_game" );
	set_match_state( "boss_intro" );
	if ( za_is_coliseum() )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_boss_intro" + ( 1 + randomInt( 3 ) ) );
	}
	else
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_kraken_intro" + ( 1 + randomInt( 3 ) ) );
	}
	run_players_camera_pan( "boss", 2.5 );
	set_match_state( "boss_active" );
}

cleanup_intro_on_end()
{
	level waittill( "zarena_end_game" );
	release_players_from_tubes();
	if ( isDefined( level.za_active_cameras ) )
	{
		for ( i = 0; i < level.za_active_cameras.size; i++ )
		{
			if ( isDefined( level.za_active_cameras[ i ] ) )
			{
				level.za_active_cameras[ i ] delete();
			}
		}
		level.za_active_cameras = [];
	}
	close_trapdoors( 0.5 );
}
