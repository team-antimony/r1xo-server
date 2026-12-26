// Zombie Arena - Coliseum (za_coliseum) Arena Spectacle:
//   1. 4-Player Underground Elevator Tubes Match Intro (zarena_pillar + trapdoors + camera)
//   2. 8 High-Altitude Info Card Billboards (info_card_*1/2 dropping Z=1242 -> Z=906)
//   3. Top-3 Victory Podium & Fireworks (top_players_loc 0/1/2 + top_players_camera)
//
// ZERO-LOCKOUT SAFETY INVARIANTS:
//   - Camera/control locks are per-player, strictly time-bounded (4.5s intro,
//     4.8s podium), and idempotently released via `release_player_camera_lock()`
//     on completion, timeout, disconnect, death, or `zarena_end_game`.
//   - Late-joiners after `level.col_intro_done` never enter intro and never
//     inherit any camera or freezeControls lock.
// SPDX-License-Identifier: AGPL-3.0-or-later

precache()
{
	precacheModel( "tag_origin" );
	precacheMenu( "intro_splash" );
	level.col_fx_spec_rocket = loadFX( "maps/zombie_arena/fx_za_fireworks_rocket" );
	level.col_fx_spec_sparkler = loadFX( "maps/zombie_arena/fx_za_fireworks_sparkler" );
	level.col_fx_spec_crowd_cam = loadFX( "maps/zombie_arena/fx_za_crowd_camera" );
}

init()
{
	level.col_intro_done = false;
	level.col_intro_running = false;
	level.col_card_gen = 0;

	// Cache 4 player launch pillars (zarena_pillar @ +-160, +-160, Z=240).
	level.col_pillars = [];
	pillars = getEntArray( "zarena_pillar", "targetname" );
	if ( isDefined( pillars ) )
	{
		for ( i = 0; i < pillars.size; i++ )
		{
			p = pillars[ i ];
			p.col_top_origin = p.origin;
			p.col_low_origin = ( p.origin[ 0 ], p.origin[ 1 ], 50 );
			level.col_pillars[ level.col_pillars.size ] = p;
		}
	}

	// Cache 8 trapdoor brushmodels above the 4 pillars (Z=254).
	level.col_trapdoors = [];
	tleft = getEntArray( "trapdoor_left", "targetname" );
	if ( isDefined( tleft ) )
	{
		for ( i = 0; i < tleft.size; i++ )
		{
			td = tleft[ i ];
			td.col_closed_origin = td.origin;
			td.col_open_origin = td.origin + ( -54, 0, 0 );
			td notSolid();
			level.col_trapdoors[ level.col_trapdoors.size ] = td;
		}
	}
	tright = getEntArray( "trapdoor_right", "targetname" );
	if ( isDefined( tright ) )
	{
		for ( i = 0; i < tright.size; i++ )
		{
			td = tright[ i ];
			td.col_closed_origin = td.origin;
			td.col_open_origin = td.origin + ( 54, 0, 0 );
			td notSolid();
			level.col_trapdoors[ level.col_trapdoors.size ] = td;
		}
	}

	// Cache all 8 pairs of high-altitude info_card_* brushmodels and park at Z=1242 hidden.
	level.col_info_cards = [];
	card_names = info_card_names();
	found_cards = 0;
	for ( c = 0; c < card_names.size; c++ )
	{
		nm = card_names[ c ];
		pair = [];
		for ( k = 1; k <= 2; k++ )
		{
			ents = getEntArray( "info_card_" + nm + k, "targetname" );
			if ( isDefined( ents ) )
			{
				for ( j = 0; j < ents.size; j++ )
				{
					e = ents[ j ];
					e.col_parked_origin = ( e.origin[ 0 ], e.origin[ 1 ], 1242 );
					e.col_shown_origin = ( e.origin[ 0 ], e.origin[ 1 ], 906 );
					e notSolid();
					e.origin = e.col_parked_origin;
					e hide();
					pair[ pair.size ] = e;
					found_cards++;
				}
			}
		}
		level.col_info_cards[ nm ] = pair;
	}

	level.col_intro_cam_origin = ( -728, -800, 648 );
	cams = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "zarena_intro_camera", "targetname" );
	if ( isDefined( cams ) && cams.size > 0 && isDefined( cams[ 0 ].origin ) )
		level.col_intro_cam_origin = cams[ 0 ].origin;

	codolprintln( "CoDOL zarena coliseum spectacle: pillars=" + level.col_pillars.size +
		" trapdoors=" + level.col_trapdoors.size + " info_cards=" + found_cards );
}

info_card_names()
{
	names = [];
	names[ 0 ] = "welcome";
	names[ 1 ] = "herecomes";
	names[ 2 ] = "luckyevent";
	names[ 3 ] = "nextround";
	names[ 4 ] = "rampage";
	names[ 5 ] = "stageattack";
	names[ 6 ] = "wavecomplete";
	names[ 7 ] = "victory";
	return names;
}

// ---------------------------------------------------------------------------
// 1. High-Altitude Info Card Controller (monotonic generation, zero race)
// ---------------------------------------------------------------------------
hide_all_info_cards()
{
	if ( !isDefined( level.col_info_cards ) )
		return;
	names = info_card_names();
	for ( c = 0; c < names.size; c++ )
	{
		pair = level.col_info_cards[ names[ c ] ];
		if ( !isDefined( pair ) )
			continue;
		for ( i = 0; i < pair.size; i++ )
		{
			e = pair[ i ];
			if ( !isDefined( e ) )
				continue;
			e.origin = e.col_parked_origin;
			e hide();
		}
	}
}

show_info_card( name, hold_seconds )
{
	level endon( "zarena_end_game" );
	if ( !isDefined( level.col_info_cards ) || !isDefined( level.col_info_cards[ name ] ) )
		return;
	pair = level.col_info_cards[ name ];
	if ( pair.size < 1 )
		return;

	level.col_card_gen++;
	gen = level.col_card_gen;
	hide_all_info_cards();

	for ( i = 0; i < pair.size; i++ )
	{
		e = pair[ i ];
		e.origin = e.col_parked_origin;
		e show();
		e moveTo( e.col_shown_origin, 0.55, 0.1, 0.1 );
	}
	wait( 0.6 );
	if ( level.gameEnded || level.col_card_gen != gen )
		return;

	if ( !isDefined( hold_seconds ) || hold_seconds < 1.0 )
		hold_seconds = 3.0;
	wait( hold_seconds );
	if ( level.gameEnded || level.col_card_gen != gen )
		return;

	for ( i = 0; i < pair.size; i++ )
		pair[ i ] moveTo( pair[ i ].col_parked_origin, 0.45, 0.1, 0.1 );
	wait( 0.5 );
	if ( level.col_card_gen != gen )
		return;
	for ( i = 0; i < pair.size; i++ )
		pair[ i ] hide();
}

// ---------------------------------------------------------------------------
// 2. Idempotent Camera / Control Lock Cleanup
// ---------------------------------------------------------------------------
release_player_camera_lock( player )
{
	if ( !isDefined( player ) )
		return;
	if ( isDefined( player.col_intro_splash_open ) && player.col_intro_splash_open )
	{
		player.col_intro_splash_open = false;
		player closeMenu( "intro_splash" );
	}
	if ( isDefined( player.col_cam_locked ) && player.col_cam_locked )
	{
		player.col_cam_locked = false;
		player cameraUnlink();
		if ( !level.gameEnded )
			player freezeControls( false );
	}
}

release_all_camera_locks()
{
	players = getPlayers();
	if ( !isDefined( players ) )
		return;
	for ( i = 0; i < players.size; i++ )
		release_player_camera_lock( players[ i ] );
}

// ---------------------------------------------------------------------------
// 3. 4-Player Underground Elevator Tubes Match Intro (hard 4.5s cap)
// ---------------------------------------------------------------------------
run_match_intro()
{
	if ( level.gameEnded || level.col_intro_done || level.col_intro_running )
		return;
	level.col_intro_running = true;

	cam_origin = ( -728, -800, 648 );
	if ( isDefined( level.col_intro_cam_origin ) )
		cam_origin = level.col_intro_cam_origin;
	cam_focus = ( 0, 0, 250 );
	cam_angles = vectorToAngles( cam_focus - cam_origin );

	cam = spawn( "script_model", cam_origin );
	participants = [];
	if ( isDefined( cam ) )
	{
		cam setModel( "tag_origin" );
		cam notSolid();
		cam.angles = cam_angles;
		wait( 0.05 );

		players = getPlayers();
		if ( isDefined( players ) )
		{
			for ( i = 0; i < players.size; i++ )
			{
				p = players[ i ];
				if ( !isDefined( p ) || !isAlive( p ) || p.sessionstate != "playing" )
					continue;
				p.col_cam_locked = true;
				p freezeControls( true );
				p cameraLinkTo( cam, "tag_origin" );
				if ( p openMenuNoMouse( "intro_splash" ) == 1 )
					p.col_intro_splash_open = true;
				participants[ participants.size ] = p;
			}
		}
	}

	level thread show_info_card( "welcome", 4.0 );

	// Lower pillars cleanly to underground position, slide trapdoors open, raise pillars!
	for ( i = 0; i < level.col_pillars.size; i++ )
		level.col_pillars[ i ].origin = level.col_pillars[ i ].col_low_origin;
	for ( i = 0; i < level.col_trapdoors.size; i++ )
		level.col_trapdoors[ i ] moveTo( level.col_trapdoors[ i ].col_open_origin, 0.5, 0.1, 0.1 );

	play_spectacle_sound( "zmb_intro_tube_top_open" );
	play_spectacle_sound( "zmb_intro_tube_crowd" );

	// Bounded wait slices so zarena_end_game or player disconnect never leaves locks hanging.
	if ( !wait_intro_slice( 0.6 ) )
	{
		cleanup_intro( cam, participants );
		return;
	}

	play_spectacle_sound( "zmb_tube_raise_st" );
	for ( i = 0; i < level.col_pillars.size; i++ )
		level.col_pillars[ i ] moveTo( level.col_pillars[ i ].col_top_origin, 2.0, 0.25, 0.25 );

	if ( isDefined( cam ) )
		cam moveTo( ( -560, -610, 480 ), 2.2, 0.3, 0.3 );

	if ( !wait_intro_slice( 2.1 ) )
	{
		cleanup_intro( cam, participants );
		return;
	}

	play_spectacle_sound( "zmb_tube_raise_end" );
	play_spectacle_sound( "title_slam" );

	for ( i = 0; i < level.col_trapdoors.size; i++ )
		level.col_trapdoors[ i ] moveTo( level.col_trapdoors[ i ].col_closed_origin, 0.5, 0.1, 0.1 );

	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p iPrintLnBold( "欢迎来到丧尸竞技场！守住中心绿圈外围，阻挡丧尸异变！" );
	}

	wait_intro_slice( 1.2 );
	cleanup_intro( cam, participants );
}

wait_intro_slice( seconds )
{
	deadline = getTime() + int( seconds * 1000 );
	while ( !level.gameEnded && getTime() < deadline )
		wait( 0.05 );
	return !level.gameEnded;
}

cleanup_intro( cam, participants )
{
	for ( i = 0; i < level.col_pillars.size; i++ )
		level.col_pillars[ i ].origin = level.col_pillars[ i ].col_top_origin;
	for ( i = 0; i < level.col_trapdoors.size; i++ )
		level.col_trapdoors[ i ].origin = level.col_trapdoors[ i ].col_closed_origin;

	if ( isDefined( participants ) )
	{
		for ( i = 0; i < participants.size; i++ )
			release_player_camera_lock( participants[ i ] );
	}
	release_all_camera_locks();
	if ( isDefined( cam ) )
		cam delete();

	level.col_intro_running = false;
	level.col_intro_done = true;
}

// ---------------------------------------------------------------------------
// 4. Top-3 Victory Podium & Fireworks (exact retail top_players_loc 0/1/2)
// ---------------------------------------------------------------------------
podium_slots()
{
	slots = [];
	slots[ 0 ] = ( -247, -2, 256 );
	slots[ 1 ] = ( -247, 62, 256 );
	slots[ 2 ] = ( -247, -66, 256 );
	return slots;
}

sort_players_by_score( players )
{
	list = [];
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) )
			list[ list.size ] = players[ i ];
	}
	// Simple deterministic insertion sort by score descending.
	for ( i = 1; i < list.size; i++ )
	{
		key = list[ i ];
		kscore = 0;
		if ( isDefined( key.score ) )
			kscore = key.score;
		j = i - 1;
		while ( j >= 0 )
		{
			jscore = 0;
			if ( isDefined( list[ j ].score ) )
				jscore = list[ j ].score;
			if ( jscore >= kscore )
				break;
			list[ j + 1 ] = list[ j ];
			j--;
		}
		list[ j + 1 ] = key;
	}
	return list;
}

run_victory_podium()
{
	if ( level.gameEnded )
		return;

	level thread show_info_card( "victory", 5.0 );
	play_spectacle_sound( "zmb_victory_stinger" );
	play_spectacle_sound( "top3_fight" );
	play_spectacle_sound( "top3_fire_start" );
	play_spectacle_sound( "crowd_cheer" );
	play_spectacle_sound( "firework_winner" );

	cam_origin = ( -503, -2, 320 );
	cam_focus = ( -247, -2, 294 );
	cam = spawn( "script_model", cam_origin );
	if ( isDefined( cam ) )
	{
		cam setModel( "tag_origin" );
		cam notSolid();
		cam.angles = vectorToAngles( cam_focus - cam_origin );
		wait( 0.05 );
	}

	slots = podium_slots();
	ranked = sort_players_by_score( getPlayers() );
	for ( i = 0; i < ranked.size; i++ )
	{
		p = ranked[ i ];
		if ( !isDefined( p ) )
			continue;
		p.col_cam_locked = true;
		p freezeControls( true );
		if ( i < slots.size && isAlive( p ) && p.sessionstate == "playing" )
		{
			p setOrigin( slots[ i ] );
			p setPlayerAngles( ( 0, 180, 0 ) );
		}
		if ( isDefined( cam ) )
			p cameraLinkTo( cam, "tag_origin" );
		p iPrintLnBold( "战役胜利！角斗场英雄领奖时刻！" );
	}

	// Launch 4 salvos of retail victory fireworks & sparklers around podium.
	fw_pts = [];
	fw_pts[ 0 ] = ( -120, 180, 320 );
	fw_pts[ 1 ] = ( -120, -180, 320 );
	fw_pts[ 2 ] = ( 80, 240, 360 );
	fw_pts[ 3 ] = ( 80, -240, 360 );
	for ( salvo = 0; salvo < 4; salvo++ )
	{
		if ( level.gameEnded )
			break;
		pt = fw_pts[ salvo % fw_pts.size ];
		if ( isDefined( level.col_fx_spec_rocket ) && level.col_fx_spec_rocket > 0 )
			playFx( level.col_fx_spec_rocket, pt );
		if ( isDefined( level.col_fx_spec_sparkler ) && level.col_fx_spec_sparkler > 0 )
		{
			sy = 110;
			if ( salvo % 2 != 0 )
				sy = -110;
			playFx( level.col_fx_spec_sparkler, ( -220, sy, 260 ) );
		}
		if ( soundExists( "fireworks_launch" ) )
			playSoundAtPosition( "fireworks_launch", pt );
		wait( 0.9 );
	}

	release_all_camera_locks();
	if ( isDefined( cam ) )
		cam delete();
}

play_spectacle_sound( alias )
{
	if ( !soundExists( alias ) )
		return;
	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p playLocalSound( alias );
	}
}
