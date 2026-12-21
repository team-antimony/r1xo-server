// Clean-room Zarena intro framework: camera carrier, blackout/flash/splash, and elevator primitives.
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
	level.za_active_movers = [];

	collect_trapdoors();
	collect_pillars();
	collect_intro_nodes();
	precacheShellShock( "flashbang_mp" );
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
			ang = ( 0, 0, 0 );
			if ( isDefined( ent.angles ) )
			{
				ang = ent.angles;
			}
			level.za_intro_nodes[ level.za_intro_nodes.size ] = make_intro_node( ent.origin, ang, ent.origin + ( 0, 0, 456 ) );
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
	nodes[ 0 ] = make_intro_node( ( -8831.9, -128, -320 ), ( 0, 0, 0 ), ( -8831.9, -128, 136 ) );
	nodes[ 1 ] = make_intro_node( ( -8704, 29.9, -320 ), ( 0, 270, 0 ), ( -8704, 29.9, 136 ) );
	nodes[ 2 ] = make_intro_node( ( -8580.1, -128.6, -322 ), ( 0, 179, 0 ), ( -8580.1, -128.6, 134 ) );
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
			// Linear motion keeps the moving coliseum pillar locked to the player's climb.
			rec.ent moveTo( rec.up_pos, duration );
		}
	}
	level.za_pillars_lowered = false;
}

shaft_clear( pillarPos )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( is_over_shaft( pillarPos, players[ i ].origin ) )
		{
			return false;
		}
	}
	if ( isDefined( level.zarena_enemies ) )
	{
		for ( j = 0; j < level.zarena_enemies.size; j++ )
		{
			if ( isDefined( level.zarena_enemies[ j ] ) && is_over_shaft( pillarPos, level.zarena_enemies[ j ].origin ) )
			{
				return false;
			}
		}
	}
	return true;
}

is_over_shaft( pillarPos, actorPos )
{
	if ( actorPos[ 2 ] < 180 || actorPos[ 2 ] > 448 )
	{
		return false;
	}
	dx = actorPos[ 0 ] - pillarPos[ 0 ];
	dy = actorPos[ 1 ] - pillarPos[ 1 ];
	return dx * dx + dy * dy < 3136;
}

// Reusable fullscreen blackout overlay helper.
show_blackout( player, holdSec, fadeSec )
{
	player endon( "disconnect" );
	hud = newClientHudElem( player );
	hud.horzAlign = "fullscreen";
	hud.vertAlign = "fullscreen";
	hud.foreground = true;
	hud.hidewheninmenu = true;
	hud.sort = 100;
	hud setShader( "black", 640, 480 );
	hud.alpha = 1;
	player.za_blackout_hud = hud;
	deadline = getTime() + int( holdSec * 1000 );
	while ( getTime() < deadline && !level.game_ended )
	{
		wait( 0.05 );
	}
	if ( isDefined( hud ) )
	{
		hud fadeOverTime( fadeSec );
		hud.alpha = 0;
		wait( fadeSec + 0.05 );
	}
	if ( isDefined( hud ) )
	{
		hud destroy();
	}
	player.za_blackout_hud = undefined;
}

// Reusable fullscreen white arrival flash helper (immediate burst, shellshock fade on landing).
create_arrival_flash_elem( player )
{
	hud = newClientHudElem( player );
	hud.x = 0;
	hud.y = 0;
	hud.horzAlign = "fullscreen";
	hud.vertAlign = "fullscreen";
	hud.foreground = true;
	hud.hidewheninmenu = true;
	hud.sort = 100;
	hud setShader( "white", 640, 480 );
	hud.alpha = 1;
	player.za_arrival_flash = hud;
	return hud;
}

fade_arrival_flash( player, fadeSec, useShellshock )
{
	player endon( "disconnect" );
	hud = player.za_arrival_flash;
	if ( !isDefined( hud ) )
	{
		return;
	}
	if ( isDefined( useShellshock ) && useShellshock )
	{
		player shellshock( "flashbang_mp", fadeSec );
	}
	hud fadeOverTime( fadeSec );
	hud.alpha = 0;
	wait( fadeSec );
	if ( isDefined( useShellshock ) && useShellshock )
	{
		player stopShellShock();
	}
	if ( isDefined( hud ) )
	{
		hud destroy();
	}
	player.za_arrival_flash = undefined;
}

show_arrival_flash( player, holdSec, fadeSec, useShellshock )
{
	player endon( "disconnect" );
	level endon( "zarena_end_game" );
	create_arrival_flash_elem( player );
	wait( holdSec );
	fade_arrival_flash( player, fadeSec, useShellshock );
}

play_tube_start_audio( player )
{
	if ( !isDefined( player ) )
	{
		return;
	}
	za_safe_sound( player, "zmb_tube_raise_st" );
	za_safe_loop_sound( player, "zmb_intro_tube_crowd" );
}

play_tube_end_audio( player )
{
	if ( !isDefined( player ) )
	{
		return;
	}
	player stopLoopSound();
	za_safe_sound( player, "zmb_tube_raise_end" );
	za_safe_sound( player, "zmb_intro_tube_top_open" );
}

// Two-step seat: spawn() at valid surface origin first, then attach to a tube mover.
// linkTo keeps gravity prediction off (zero bouncing) while allowing free POV look.
seat_player_two_step( player, node )
{
	player unlink();
	destroy_player_tube_mover( player );
	player spawn( node.exit_origin, node.angles );
	player maps\mp\gametypes\_zarena::reapply_loadout_and_perks();
	player freezeControls( false );
	player allowJump( false );
	player disableOffhandWeapons();
	mover = spawn( "script_model", node.origin );
	if ( za_safe_model( "tag_origin" ) )
	{
		mover setModel( "tag_origin" );
	}
	mover notSolid();
	mover.angles = node.angles;
	player.za_tube_mover = mover;
	player.za_in_launch_tube = true;
	player.za_seat_pos = node.origin;
	player.za_seat_hold = true;
	player setOrigin( node.origin );
	player linkTo( mover );
}

destroy_player_tube_mover( player )
{
	if ( isDefined( player ) && isDefined( player.za_tube_mover ) )
	{
		player unlink();
		player.za_tube_mover delete();
		player.za_tube_mover = undefined;
	}
}

climb_player_smooth( player, node, duration, leadFlashSec )
{
	player endon( "disconnect" );
	level endon( "zarena_end_game" );
	player.za_seat_hold = false;
	player.za_climb_done = false;
	player.za_climb_frac = 0.0;
	player freezeControls( false );
	if ( isDefined( player.za_tube_mover ) )
	{
		player.za_tube_mover moveTo( node.exit_origin, duration );
	}
	startMs = getTime();
	durMs = duration * 1000.0;
	flashMs = ( duration - leadFlashSec ) * 1000.0;
	play_tube_start_audio( player );
	for ( ;; )
	{
		if ( !isAlive( player ) )
		{
			player.za_climb_done = true;
			return;
		}
		elapsed = getTime() - startMs;
		if ( elapsed >= flashMs && !isDefined( player.za_arrival_flash ) )
		{
			create_arrival_flash_elem( player );
		}
		frac = elapsed / durMs;
		player.za_climb_frac = frac;
		if ( frac >= 1.0 )
		{
			break;
		}
		wait( 0.05 );
	}
	destroy_player_tube_mover( player );
	player setOrigin( node.exit_origin );
	player.za_climb_frac = 1.0;
	play_tube_end_audio( player );
	if ( !isDefined( player.za_arrival_flash ) )
	{
		create_arrival_flash_elem( player );
	}
	player.za_in_launch_tube = false;
	player.za_climb_done = true;
}

wait_players_climb_done( players, maxSec )
{
	deadline = getTime() + int( maxSec * 1000.0 );
	while ( getTime() < deadline && !level.game_ended )
	{
		stillRiding = false;
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( isDefined( p ) && isAlive( p ) && isDefined( p.za_climb_done ) && !p.za_climb_done )
			{
				stillRiding = true;
			}
		}
		if ( !stillRiding )
		{
			return;
		}
		wait( 0.05 );
	}
}

create_camera_carrier( origin, angles )
{
	cam = spawn( "script_model", origin );
	if ( !isDefined( cam ) )
	{
		return undefined;
	}
	if ( za_safe_model( "tag_origin" ) )
	{
		cam setModel( "tag_origin" );
	}
	cam notSolid();
	cam.angles = angles;
	level.za_active_cameras[ level.za_active_cameras.size ] = cam;
	return cam;
}

release_camera_carrier( cam, players )
{
	if ( isDefined( players ) )
	{
		for ( i = 0; i < players.size; i++ )
		{
			if ( isDefined( players[ i ] ) )
			{
				players[ i ] cameraUnlink();
			}
		}
	}
	level.za_active_cameras = za_remove_item( level.za_active_cameras, cam );
	if ( isDefined( cam ) )
	{
		cam delete();
	}
}

wait_splash_received( players, selector, timeoutMs )
{
	deadline = getTime() + timeoutMs;
	while ( getTime() < deadline && !level.game_ended )
	{
		pending = false;
		for ( i = 0; i < players.size; i++ )
		{
			if ( isDefined( players[ i ] ) && !players[ i ] codol_zarenaSplashReceived( selector ) )
			{
				pending = true;
			}
		}
		if ( !pending )
		{
			return true;
		}
		wait( 0.05 );
	}
	return false;
}

intro_camera_spec( region )
{
	spec = spawnStruct();
	spec.hold_static = false;
	spec.tilt_pitch = 0;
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
		spec.end_pos = spec.start_pos;
		spec.angles = ( 0, 48, 0 );
		spec.hold_static = true;
		spec.tilt_pitch = -5;
		spec.focus = ( 0, 0, 260 );
		return spec;
	}
	return island_camera_spec( region );
}

island_camera_spec( region )
{
	spec = spawnStruct();
	spec.hold_static = false;
	spec.tilt_pitch = 0;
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
	else if ( region == "boss" )
	{
		spec.start_pos = ( -9150, -560, 420 );
		spec.end_pos = ( -9220, -260, 380 );
		spec.focus = ( -9820, -112, 160 );
	}
	else if ( region == "final_beach" )
	{
		spec.start_pos = ( -9224, -848, 512 );
		spec.end_pos = ( -9120, -340, 420 );
		spec.focus = ( -9500, -112, 120 );
	}
	else
	{
		// Start slightly higher/wider behind beach_intro_camera and swoop down toward the launch tubes.
		spec.start_pos = ( -9480, -1060, 620 );
		spec.end_pos = ( -8980, -560, 340 );
		spec.focus = ( -8705, -129.15, 135.5 );
		spec.hold_static = false;
	}
	return spec;
}

run_island_intro_tour( duration )
{
	cam = create_camera_carrier( ( -9480, -1060, 620 ), vectortoangles( ( -8705, -129.15, 135.5 ) - ( -9480, -1060, 620 ) ) );
	if ( !isDefined( cam ) )
	{
		return;
	}
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] cameraLinkTo( cam, "tag_origin" );
	}
	pan_camera_beat( cam, "beach", 4.0 );
	if ( !level.game_ended )
	{
		pan_camera_beat( cam, "jungle", 2.0 );
	}
	if ( !level.game_ended )
	{
		pan_camera_beat( cam, "cavern", 2.0 );
	}
	if ( !level.game_ended )
	{
		pan_camera_beat( cam, "fortress", 2.0 );
	}
	release_camera_carrier( cam, players );
}

pan_camera_beat( cam, region, beatSec )
{
	if ( !isDefined( cam ) || level.game_ended )
	{
		return;
	}
	spec = island_camera_spec( region );
	startAng = vectortoangles( spec.focus - spec.start_pos );
	endAng = vectortoangles( spec.focus - spec.end_pos );
	cam.origin = spec.start_pos;
	cam.angles = startAng;
	wait( 0.05 );
	cam moveTo( spec.end_pos, beatSec, beatSec * 0.15, beatSec * 0.15 );
	cam rotateTo( endAng, beatSec, beatSec * 0.15, beatSec * 0.15 );
	wait( beatSec );
}

run_players_camera_pan( region, duration )
{
	spec = intro_camera_spec( region );
	startAng = vectortoangles( spec.focus - spec.start_pos );
	if ( isDefined( spec.angles ) )
	{
		startAng = spec.angles;
	}
	cam = create_camera_carrier( spec.start_pos, startAng );
	if ( !isDefined( cam ) )
	{
		return;
	}
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] cameraLinkTo( cam, "tag_origin" );
	}
	if ( isDefined( spec.hold_static ) && spec.hold_static )
	{
		if ( isDefined( spec.tilt_pitch ) && spec.tilt_pitch != 0 )
		{
			cam rotateTo( startAng + ( spec.tilt_pitch, 0, 0 ), duration, 1.0, 1.0 );
		}
	}
	else
	{
		cam moveTo( spec.end_pos, duration, duration * 0.15, duration * 0.15 );
		cam rotateTo( vectortoangles( spec.focus - spec.end_pos ), duration, duration * 0.15, duration * 0.15 );
	}
	wait( duration );
	release_camera_carrier( cam, players );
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
	if ( za_is_coliseum() )
	{
		close_trapdoors( 0.1 );
		lower_pillars( 0.1 );
		wait( 0.15 );
		run_coliseum_intro_flow();
		close_trapdoors( 0.8 );
	}
	else
	{
		run_island_intro_flow();
	}
	release_players_from_tubes();
	setDvar( "codol_zarenaSplash", 0 );
	level.za_intro_running = false;
	level.za_intro_complete = true;
}

run_island_intro_flow()
{
	close_trapdoors( 0.1 );
	level.za_tube_players = [];
	level.za_waiting_in_tubes = true;
	seat_unseated_players_in_tubes( true );
	wait_in_tubes_countdown( 15 );
	level.za_waiting_in_tubes = false;
	if ( level.game_ended )
	{
		return;
	}
	set_match_state( "launch_intermission" );
	players = za_copy_array( level.za_tube_players );
	for ( j = 0; j < players.size; j++ )
	{
		if ( isDefined( players[ j ] ) && isAlive( players[ j ] ) )
		{
			slot = j % level.za_intro_nodes.size;
			level thread climb_player_smooth( players[ j ], level.za_intro_nodes[ slot ], 5.0, 0.85 );
		}
	}
	wait_until_climb_frac( players, 0.78, 4.3 );
	open_trapdoors( 0.75 );
	wait_players_climb_done( players, 3.0 );
	// Unlock movement before the 10s flyover and fade the white bloom directly into intro_splash.
	release_players_for_flyover();
	for ( k = 0; k < players.size; k++ )
	{
		if ( isDefined( players[ k ] ) && isAlive( players[ k ] ) )
		{
			players[ k ] thread fade_arrival_flash( players[ k ], 0.9, true );
		}
	}
	present_splash_and_camera( "beach", 1, 10.0 );
	close_trapdoors( 0.8 );
	play_island_opening_monologue();
}

release_players_for_flyover()
{
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		p.za_seat_hold = false;
		destroy_player_tube_mover( p );
		if ( isDefined( p.za_in_launch_tube ) && p.za_in_launch_tube )
		{
			slot = i % level.za_intro_nodes.size;
			p setOrigin( za_safe_ground( level.za_intro_nodes[ slot ].exit_origin ) );
			p.za_in_launch_tube = false;
		}
		p stopLoopSound();
		p freezeControls( false );
		p enableWeapons();
		p enableOffhandWeapons();
		p allowAds( true );
		p allowJump( true );
	}
}

seat_unseated_players_in_tubes( withBlackout )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isDefined( p.za_in_launch_tube ) && p.za_in_launch_tube )
		{
			continue;
		}
		slot = level.za_tube_players.size % level.za_intro_nodes.size;
		level.za_tube_players[ level.za_tube_players.size ] = p;
		seat_player_two_step( p, level.za_intro_nodes[ slot ] );
		if ( withBlackout )
		{
			p thread show_blackout( p, 2.0, 0.35 );
		}
	}
}

wait_in_tubes_countdown( seconds )
{
	level endon( "zarena_end_game" );
	deadline = getTime() + int( seconds * 1000 );
	lastShown = -1;
	level.za_wait_color_restored = false;
	visionSetNaked( "mpIntro", 0 );
	hud = create_waiting_countdown_hud();
	za_log( "waiting for players in launch tubes: " + seconds + "s" );
	while ( getTime() < deadline && !level.game_ended )
	{
		seat_unseated_players_in_tubes( false );
		left = int( ( deadline - getTime() + 999 ) / 1000 );
		if ( left < 0 )
		{
			left = 0;
		}
		if ( left != lastShown )
		{
			lastShown = left;
			update_wait_countdown_tick( hud, left );
		}
		wait( 0.1 );
	}
	if ( !level.za_wait_color_restored )
	{
		visionSetNaked( getDvar( "mapname" ), 1.0 );
	}
	destroy_waiting_countdown_hud( hud );
}

update_wait_countdown_tick( hud, left )
{
	if ( left <= 5 && !level.za_wait_color_restored )
	{
		level.za_wait_color_restored = true;
		visionSetNaked( getDvar( "mapname" ), 2.0 );
		if ( isDefined( level.za_wait_label_hud ) )
		{
			level.za_wait_label_hud setText( &"MP_MATCH_STARTING_IN" );
		}
		maps\mp\gametypes\_zarena_hud::announce_countdown( 5 );
	}
	if ( isDefined( hud ) )
	{
		hud setValue( left );
		level thread pulse_wait_timer_hud( hud );
	}
}

pulse_wait_timer_hud( hud )
{
	level notify( "za_wait_timer_pulse" );
	level endon( "za_wait_timer_pulse" );
	level endon( "zarena_end_game" );
	if ( !isDefined( hud ) ) return;
	hud changeFontScaleOverTime( 0.1 );
	hud.fontScale = 2.3;
	wait( 0.1 );
	if ( !isDefined( hud ) ) return;
	hud changeFontScaleOverTime( 0.2 );
	hud.fontScale = 1.15;
}

create_waiting_countdown_hud()
{
	txt = newHudElem();
	txt.alignX = "center";
	txt.alignY = "middle";
	txt.horzAlign = "center";
	txt.vertAlign = "middle";
	txt.x = 0;
	txt.y = -8;
	txt.sort = 1001;
	txt.font = "objective";
	txt.fontScale = 1.4;
	txt.color = ( 1.0, 1.0, 1.0 );
	txt.alpha = 1;
	txt.foreground = false;
	txt.hidewheninmenu = true;
	txt setText( &"MP_WAITING_FOR_MORE_PLAYERS" );
	level.za_wait_label_hud = txt;

	num = newHudElem();
	num.alignX = "center";
	num.alignY = "middle";
	num.horzAlign = "center";
	num.vertAlign = "middle";
	num.x = 0;
	num.y = 26;
	num.sort = 1001;
	num.font = "hudbig";
	num.fontScale = 1.15;
	num.color = ( 0.28, 0.65, 1.0 );
	num.alpha = 1;
	num.foreground = false;
	num.hidewheninmenu = true;
	return num;
}

destroy_waiting_countdown_hud( num )
{
	if ( isDefined( level.za_wait_label_hud ) )
	{
		level.za_wait_label_hud destroy();
		level.za_wait_label_hud = undefined;
	}
	if ( isDefined( num ) )
	{
		num destroy();
	}
}

wait_until_climb_frac( players, targetFrac, maxSec )
{
	deadline = getTime() + int( maxSec * 1000.0 );
	while ( getTime() < deadline && !level.game_ended )
	{
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( isDefined( p ) && isAlive( p ) && isDefined( p.za_climb_frac ) && p.za_climb_frac >= targetFrac )
			{
				return;
			}
		}
		wait( 0.05 );
	}
}

play_island_opening_monologue()
{
	level endon( "zarena_end_game" );
	monoStart = getTime();
	wait( 1.0 );
	maps\mp\gametypes\_zarena_hud::announce_wait_min( "za_m1_match_start1", 5000 );
	if ( level.game_ended ) return;
	maps\mp\gametypes\_zarena_hud::announce_wait_min( "za_m1_the_island1", 8500 );
	if ( level.game_ended ) return;
	prepAlias = "za_m1_prepare_players_recruit1";
	if ( level.zarena_difficulty == 2 ) prepAlias = "za_m1_prepare_players_hero2";
	else if ( level.zarena_difficulty == 1 ) prepAlias = "za_m1_prepare_players_veteran1";
	maps\mp\gametypes\_zarena_hud::announce_wait_min( prepAlias, 9500 );
	if ( level.game_ended ) return;
	maps\mp\gametypes\_zarena_hud::announce_wait_min( "za_m1_gambler_skill", 4500 );
	if ( level.game_ended ) return;
	maps\mp\gametypes\_zarena_hud::announce_wait_min( "za_m1_prepare_the_horde", 8200 );
	while ( getTime() - monoStart < 25000 && !level.game_ended )
	{
		wait( 0.1 );
	}
	wait( 1.5 );
}

run_coliseum_intro_flow()
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		slot = i % level.za_intro_nodes.size;
		seat_player_two_step( players[ i ], level.za_intro_nodes[ slot ] );
	}
	set_match_state( "launch_intermission" );
	raise_pillars( 5.5 );
	for ( j = 0; j < players.size; j++ )
	{
		if ( isDefined( players[ j ] ) )
		{
			slot = j % level.za_intro_nodes.size;
			level thread climb_player_smooth( players[ j ], level.za_intro_nodes[ slot ], 5.5, 1.0 );
		}
	}
	wait( 3.85 );
	open_trapdoors( 0.5 );
	wait_players_climb_done( players, 4.0 );
	release_players_for_flyover();
	for ( k = 0; k < players.size; k++ )
	{
		if ( isDefined( players[ k ] ) && isAlive( players[ k ] ) )
		{
			players[ k ] thread fade_arrival_flash( players[ k ], 0.9, true );
		}
	}
	present_splash_and_camera( "coliseum", 1, 6.8 );
	close_trapdoors( 0.8 );
	wait( 1.5 );
	maps\mp\gametypes\_zarena_hud::announce_wait_min( "za_m1_welcome_coliseum", 3500 );
	if ( !level.game_ended )
	{
		maps\mp\gametypes\_zarena_hud::announce_wait_min( "za_m1_prepare_the_horde", 8200 );
		wait( 2.0 );
	}
}

present_splash_and_camera( region, selector, duration )
{
	players = za_get_alive_players();
	wait_splash_received( players, selector, 1000 );
	for ( i = 0; i < players.size; i++ )
	{
		maps\mp\gametypes\_zarena_hud::open_intro_splash( players[ i ], selector );
	}
	if ( !za_is_coliseum() && region == "beach" && duration >= 8.0 )
	{
		run_island_intro_tour( duration );
	}
	else
	{
		run_players_camera_pan( region, duration );
	}
	for ( j = 0; j < players.size; j++ )
	{
		maps\mp\gametypes\_zarena_hud::close_intro_splash( players[ j ] );
	}
}

release_players_from_tubes()
{
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		p.za_seat_hold = false;
		p cameraUnlink();
		destroy_player_tube_mover( p );
		if ( isDefined( p.za_in_launch_tube ) && p.za_in_launch_tube )
		{
			slot = i % level.za_intro_nodes.size;
			p setOrigin( za_safe_ground( level.za_intro_nodes[ slot ].exit_origin ) );
			p.za_in_launch_tube = false;
		}
		if ( isDefined( p.za_blackout_hud ) )
		{
			p.za_blackout_hud destroy();
			p.za_blackout_hud = undefined;
		}
		if ( isDefined( p.za_arrival_flash ) )
		{
			p.za_arrival_flash destroy();
			p.za_arrival_flash = undefined;
		}
		p stopShellShock();
		p stopLoopSound();
		maps\mp\gametypes\_zarena_hud::close_intro_splash( p );
		p freezeControls( false );
		p enableWeapons();
		p enableOffhandWeapons();
		p allowAds( true );
		p allowJump( true );
	}
}

run_region_warp_intro( wave, region )
{
	level endon( "zarena_end_game" );
	set_match_state( "region_transition" );
	selector = 1;
	if ( region == "jungle" )
	{
		selector = 2;
	}
	else if ( region == "cavern" )
	{
		selector = 3;
	}
	else if ( region == "fortress" )
	{
		selector = 4;
	}
	if ( wave == 5 )
	{
		maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_pirate_intro1", true, 2000 );
	}
	else if ( region == "cavern" )
	{
		maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_area_transition_cavern", true, 2000 );
	}
	else if ( region == "fortress" )
	{
		maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_area_transition_fort", true, 2000 );
	}
	present_splash_and_camera( region, selector, 3.0 );
}

run_boss_camera_intro( kind )
{
	level endon( "zarena_end_game" );
	set_match_state( "boss_intro" );
	if ( za_is_coliseum() )
	{
		maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_boss_intro1", true, 2500 );
	}
	else
	{
		maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_kraken_intro1", true, 2500 );
	}
	run_players_camera_pan( "boss", 2.5 );
	set_match_state( "boss_active" );
}

cleanup_intro_on_end()
{
	level waittill( "zarena_end_game" );
	visionSetNaked( getDvar( "mapname" ), 0.5 );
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
	if ( za_is_coliseum() )
	{
		close_trapdoors( 0.5 );
	}
}
