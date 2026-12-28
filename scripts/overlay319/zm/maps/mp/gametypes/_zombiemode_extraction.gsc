// Build164 map-authored teleporter_portal entities and shipped portal assets.
// SPDX-License-Identifier: AGPL-3.0-or-later
// Evidence: artifacts/zm-extraction-final-20261020/research/zone-evidence.json.
// Older three-minute/thirty-second voice lines are not timer specifications.
// Local A/B solo-hero videos establish a 45/240/60 observed timeline.
// The trigger geometry, minimum-one team policy and continuous ordinary enemy
// pressure are this project's reconstruction, not recovered server scripts.
// Reference: VIDEOS/僵尸围城前哨战英雄难度.mp4 30:15-30:24.
// Dive -> brief blackout/flash -> original spatial-switching FX -> map camera.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	mapname = getDvar( "mapname" );
	if ( mapname != "zm_asylum_sh" && mapname != "zm_prototype_sh" &&
		mapname != "zm_sumpf_sh" && mapname != "zm_factory_sh" && mapname != "zm_theater_sh" )
		return;
	level.zm_extraction_binding_failed = true;
	portals = getEntArray( "teleporter_portal", "targetname" );
	expected = 2;
	theater = mapname == "zm_theater_sh";
	if ( theater )
		portals = theater_portals();
	if ( mapname == "zm_prototype_sh" || theater )
		expected = 1;
	if ( portals.size != expected )
	{
		codolPrintLn( "CoDOL zm extraction: invalid portal count " + portals.size );
		return;
	}
	for ( i = 0; i < portals.size; i++ )
	{
		if ( !theater && ( !isDefined( portals[ i ].target ) ||
			!isDefined( get_struct( portals[ i ].target, "targetname" ) ) ) )
		{
			codolPrintLn( "CoDOL zm extraction: missing authored portal destination" );
			return;
		}
	}
	precacheModel( "tag_origin" );
	precacheShader( "zombie_portal_icon" );
	precacheShader( "zombie_portal_icon_flash" );
	precacheShader( "white" );
	precacheShader( "black" );
	precacheString( &"ZOMBIE_PORTAL_OPEN" );
	precacheString( &"ZOMBIE_PORTAL_CLOSE" );
	precacheString( &"ZOMBIE_USE_PORTAL" );
	precacheString( &"ZOMBIE_WARNING_JUGGERNAUT_ARRIVED" );
	precacheString( &"ZOMBIE_WARNING_DOG_ARRIVED" );
	level thread presentation_cleanup();
	level.zm_portal_effects = [];
	level.zm_portal_effects[ "charge" ] = loadFx( "misc/fx_zombie_portal_off" );
	level.zm_portal_effects[ "open" ] = loadFx( "misc/fx_zombie_portal" );
	level.zm_portal_effects[ "close" ] = loadFx( "misc/fx_zombie_portal_close" );
	level.zm_portal_effects[ "travel" ] = loadFx( "maps/zombie/fx_zombie_spatial_switching" );
	level.zm_portal_effects[ "flash" ] = loadFx( "maps/zombie/fx_zombie_spatial_switching_flash" );
	// 1.3s dive, 0.1s blackout, 3.5s travel and 4.5s scene hold, plus
	// replicated-mover settling. An accepted last-frame escape must finish.
	// Allow the bounded climb wait plus the full jump fallback and travel.
	level.zm_extraction_animation_grace = 11000;
	// Maps may author multiple candidate locations, but a match opens only
	// one extraction portal. Keep the choice for every later phase and player.
	// Mix wall-clock seconds with the engine draw: private map starts can
	// reuse the same G_InitGame seed and otherwise repeat one candidate.
	chosen = ( randomInt( portals.size ) + getSystemTime() % portals.size ) % portals.size;
	level.zm_portals = [];
	level.zm_portals[ 0 ] = portals[ chosen ];
	codolPrintLn( "CoDOL zm extraction: selected authored portal " + chosen + " of " + portals.size );
	entrance_radius = 184;
	exits = [];
	for ( i = 0; i < level.zm_portals.size; i++ )
	{
		portal = level.zm_portals[ i ];
		// The model pivot is above the approach floor (Sumpf players stand
		// 180-201 units below it). trigger_radius extends UP from its origin;
		// starting at the pivot leaves grounded players outside the exit.
		// Include the grounded approach in front of the visible doorway.
		// Prototype's approach at 128-160 units was outside the old 112 radius;
		// Sumpf's real door lips stop players at 139-141 units as well.
		// Factory's second door lip stops a real player around 128 units.
		// Asylum's first door lip likewise stops players around 130 units.
		// Testing only at 80 units hid that refusal. Keep the vertical bounds.
		portal.zm_exit = spawn( "trigger_radius", portal.origin - ( 0, 0, 224 ), 0, entrance_radius, 384 );
		if ( theater )
			portal.zm_exit.zm_destination = portal.zm_destination;
		else
			portal.zm_exit.zm_destination = get_struct( portal.target, "targetname" );
		portal.zm_exit.zm_portal_origin = portal.origin;
		portal.zm_model = spawn( "script_model", portal.origin );
		// Invisible sound carrier: the vortex is entirely in the original FX.
		// The zombie_portal mesh adds unwanted floating mechanical rings.
		portal.zm_model setModel( "tag_origin" );
		portal.zm_model.angles = portal.angles;
		exits[ i ] = portal.zm_exit;
		codolPrintLn( "CoDOL zm extraction: bound portal " + i + " at " + portal.origin + " radius " + entrance_radius + " bottom -224 top 160" );
	}
	rounds = level.zm_round_limit;
	holdout = 0;
	charge = 180;
	window = 30;
	if ( isDefined( level.zm_rule_profile ) )
	{
		rounds = level.zm_rule_profile.rounds;
		holdout = level.zm_rule_profile.holdout_seconds;
		charge = level.zm_rule_profile.charge_seconds;
		window = level.zm_rule_profile.portal_seconds;
	}
	if ( !maps\mp\gametypes\_zombiemode_endgame::configure( rounds, holdout, charge, window,
		exits, 1, ::spawn_final, ::phase, ::escape ) )
		return;
	level.zm_wait_for_team_extraction = true;
	level.zm_escape_input_func = ::escape_input;
	level.zm_commit_result_func = ::commit_result;
	level.zm_extraction_binding_failed = false;
	codolPrintLn( "CoDOL zm extraction: configured " + mapname + " goal " + level.zm_round_limit +
		" holdout " + holdout + " charge " + charge + " window " + window );
}

// Place Theater's extraction portal on center stage in front of the movie screen
// so the backstage teleporter pad remains unobstructed throughout final charge.
theater_portals()
{
	portals = [];
	destination = spawnStruct();
	destination.origin = ( 0, 1240, -16 );
	destination.angles = ( 0, 90, 0 );
	portal = spawnStruct();
	portal.origin = ( 0, 1320, 188 );
	portal.angles = ( 0, 270, 0 );
	portal.zm_destination = destination;
	portals[ 0 ] = portal;
	return portals;
}

phase( state )
{
	clear_arrival_warning();
	if ( state == "closed" )
	{
		close();
		return;
	}
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] setClientDvars( "ui_hud_final_round", "1", "ui_hud_special_round", "0" );
	if ( state == "emp" )
	{
		level thread emp_flash();
		for ( i = 0; i < players.size; i++ )
			players[ i ] playLocalSound( "scn_dcemp_emp_main" );
		return;
	}
	if ( state != "portal_charge" && state != "portal_open" )
		return;
	if ( state == "portal_charge" && isDefined( level.zm_rule_profile ) )
	{
		level.zm_final_charge_started = getTime();
		level.zm_final_heavy_due = level.zm_final_charge_started +
			level.zm_rule_profile.final_heavy_first_seconds * 1000;
	}
	// The ordinary icon's texture is already blue. Its original _flash
	// variant has the same silhouette in neutral white; tint cannot whiten
	// the blue texture. Change both world and compass materials by phase.
	waypoint_shader = "zombie_portal_icon_flash";
	if ( state == "portal_open" )
		waypoint_shader = "zombie_portal_icon";
	for ( i = 0; i < level.zm_portals.size; i++ )
	{
		portal = level.zm_portals[ i ];
		if ( isDefined( portal.zm_fx ) )
			portal.zm_fx delete();
		// Charging stays pale blue; the open portal uses the deep blue vortex.
		// Both original effect graphs place their emitters at local Z -55.
		effect = "charge";
		if ( state == "portal_open" )
			effect = "open";
		portal.zm_fx = spawnFx( level.zm_portal_effects[ effect ], portal.origin + ( 0, 0, 55 ),
			anglesToForward( portal.angles ), anglesToUp( portal.angles ) );
		triggerFx( portal.zm_fx );
		portal.zm_model playLoopSound( "emi_portal_large_lp" );
		if ( !isDefined( portal.zm_icons ) )
			portal.zm_icons = [];
		for ( j = 0; j < players.size; j++ )
		{
			player = players[ j ];
			if ( is_true( player.zm_escaped ) )
				continue;
			slot = player getEntityNumber();
			if ( !isDefined( portal.zm_icons[ slot ] ) )
			{
				icon = newClientHudElem( player );
				icon.x = portal.origin[ 0 ];
				icon.y = portal.origin[ 1 ];
				icon.z = portal.origin[ 2 ] + 96;
				icon.alpha = 1;
				icon.hidewheninmenu = true;
				portal.zm_icons[ slot ] = icon;
			}
			portal.zm_icons[ slot ] setShader( waypoint_shader, 16, 16 );
			// setShader changes the HUD type; restore waypoint behavior too.
			portal.zm_icons[ slot ] setWaypoint( true, true, false );
			portal.zm_icons[ slot ].color = ( 1, 1, 1 );
			if ( j == 0 )
				portal.zm_icon = portal.zm_icons[ slot ];
		}
		if ( state == "portal_charge" )
			objective_add( 28 + i, "active", portal.origin );
		objective_icon( 28 + i, waypoint_shader );
	}
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( is_true( player.zm_escaped ) )
			continue;
		if ( !isDefined( player.zm_extraction_title ) )
		{
			// Keep the compact timer just above the client's final-round label.
			player.zm_extraction_title = player make_hud( 13, -90, 0.9 );
			player.zm_extraction_title.alignY = "bottom";
			player.zm_extraction_timer_background = player make_hud( 13, -89, 1 );
			player.zm_extraction_timer_background.sort = 0;
			player.zm_extraction_timer_background setShader( "white", 40, 15 );
			player.zm_extraction_timer = player make_hud( 37, -82.5, 0.90 );
			player.zm_extraction_timer.alignX = "center";
			player.zm_extraction_timer.alignY = "middle";
			player.zm_extraction_timer.font = "bigfixed"; // g_he_font[1] (Agency FB Regular on 3.19)
			player.zm_extraction_timer.color = ( 0, 0, 0 );
		}
		if ( state == "portal_charge" )
		{
			player.zm_extraction_title.y = -90;
			player.zm_extraction_title setText( &"ZOMBIE_PORTAL_OPEN" );
			player.zm_extraction_timer setTimer( level.zm_charge_seconds );
		}
		else
		{
			// Leave room for both lines of the original close label.
			player.zm_extraction_title.y = -106;
			player.zm_extraction_title setText( &"ZOMBIE_PORTAL_CLOSE" );
			player.zm_extraction_timer setTimer( level.zm_portal_seconds );
		}
		if ( i == 0 )
		{
			level.zm_extraction_title = player.zm_extraction_title;
			level.zm_extraction_timer = player.zm_extraction_timer;
		}
	}
	if ( state == "portal_charge" )
	{
		level thread charge_voice();
		level thread charge_warnings();
	}
	else
	{
		level thread open_voice();
		level thread portal_input_trace();
	}
	codolPrintLn( "CoDOL zm extraction: presentation " + state + " icon " + waypoint_shader );
}

make_hud( x, y, scale )
{
	hud = newClientHudElem( self );
	hud.alignX = "left";
	hud.alignY = "top";
	hud.horzAlign = "left_adjustable";
	hud.vertAlign = "bottom_adjustable";
	hud.x = x;
	hud.y = y;
	hud.fontscale = scale;
	hud.sort = 1;
	hud.alpha = 1;
	hud.foreground = true;
	hud.hidewheninmenu = true;
	hud.archived = true;
	return hud;
}

charge_voice()
{
	level endon( "end_game" );
	level endon( "zm_phase_changed" );
	started = getTime();
	broadcast( "fx_zm_gen_portal_timer_start" );
	// The shipped numeric voice aliases cover three minutes. For the measured
	// four-minute wait, keep those announcements at the actual remaining time.
	for ( minute = 3; minute > 0; minute-- )
	{
		delay = level.zm_charge_seconds - minute * 60;
		// A three-minute charge starts with Foxtrot's opening cue too; do not
		// replace it immediately with the three-minute numeric announcement.
		if ( delay <= 0 )
			continue;
		remaining = started + delay * 1000 - getTime();
		if ( remaining > 0 )
			wait( remaining / 1000.0 );
		broadcast( "fx_zm_gen_portal_timer_" + minute );
	}
}

// Reference video 25:29-25:58: signal at +6s, heavy warning at +8s,
// hound warning at +23s. These are one-time notices, not per-actor chatter.
charge_warnings()
{
	level endon( "end_game" );
	level endon( "zm_phase_changed" );
	wait 6;
	broadcast( "fx_zm_gen_portal_special" );
	wait 2;
	arrival_warning( "heavy" );
	wait 15;
	arrival_warning( "dog" );
}

arrival_warning( kind )
{
	level notify( "zm_arrival_warning_replaced" );
	clear_arrival_warning();
	hud = newHudElem();
	hud.alignX = "center";
	hud.alignY = "middle";
	hud.horzAlign = "center";
	hud.vertAlign = "top";
	hud.x = 0;
	hud.y = 90;
	hud.font = "objective";
	hud.fontScale = 1.5;
	hud.color = ( 1, 1, 1 );
	hud.alpha = 1;
	hud.sort = 10;
	hud.foreground = true;
	hud.hidewheninmenu = true;
	if ( kind == "dog" )
		hud setText( &"ZOMBIE_WARNING_DOG_ARRIVED" );
	else
		hud setText( &"ZOMBIE_WARNING_JUGGERNAUT_ARRIVED" );
	level.zm_arrival_warning = hud;
	level thread expire_arrival_warning();
	codolPrintLn( "CoDOL zm extraction: arrival warning " + kind + " at " + getTime() );
}

expire_arrival_warning()
{
	level endon( "end_game" );
	level endon( "zm_phase_changed" );
	level endon( "zm_arrival_warning_replaced" );
	wait 4;
	level.zm_arrival_warning fadeOverTime( 1 );
	level.zm_arrival_warning.alpha = 0;
	wait 1;
	clear_arrival_warning();
}

clear_arrival_warning()
{
	if ( isDefined( level.zm_arrival_warning ) )
		level.zm_arrival_warning destroy();
	level.zm_arrival_warning = undefined;
}

// The EMP at the start of charging whitens the whole view, then clears.
// Measured from the reference, not recovered original server constants.
emp_flash()
{
	level endon( "end_game" );
	hud = newHudElem();
	level.zm_portal_emp_flash = hud;
	hud.horzAlign = "fullscreen";
	hud.vertAlign = "fullscreen";
	hud.x = 0;
	hud.y = 0;
	hud.color = ( 1, 1, 1 );
	hud.alpha = 0;
	hud.sort = -10;
	hud.foreground = true;
	hud.archived = true;
	hud setShader( "white", 640, 480 );
	hud fadeOverTime( 0.4 );
	hud.alpha = 1;
	wait 1;
	hud fadeOverTime( 2 );
	hud.alpha = 0;
	wait 2;
	clear_emp_flash();
}

clear_emp_flash()
{
	if ( isDefined( level.zm_portal_emp_flash ) )
		level.zm_portal_emp_flash destroy();
	level.zm_portal_emp_flash = undefined;
}

presentation_cleanup()
{
	level waittill( "end_game" );
	clear_emp_flash();
	clear_arrival_warning();
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] clear_portal_use_hint();
}

open_voice()
{
	level endon( "end_game" );
	level endon( "zm_phase_changed" );
	broadcast( "fx_zm_gen_portal_opening_01" );
	// The nag's voice and subtitle say 30 seconds remain until collapse.
	// At or below that window, the opening line already starts the countdown;
	// do not replace it immediately with a stale 30-second announcement.
	if ( level.zm_portal_seconds <= 30 )
		return;
	if ( level.zm_portal_seconds > 30 )
		wait( level.zm_portal_seconds - 30 );
	broadcast( "fx_zm_gen_portal_open_nag" );
}

broadcast( alias )
{
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		if ( !is_true( players[ i ].zm_escaped ) )
			players[ i ] thread maps\mp\gametypes\_zombiemode_audio::priority_line( alias );
	}
}

spawn_final( state )
{
	level endon( "end_game" );
	level endon( "zm_phase_changed" );
	if ( state != "portal_charge" && state != "portal_open" &&
		!( state == "final_holdout" && level.zm_holdout_seconds > 0 ) )
		return;
	started_failure = -1;
	for ( ;; )
	{
		if ( get_enemy_count() >= level.zombie_ai_limit )
		{
			wait( 0.2 );
			continue;
		}
		if ( level.enemy_spawns.size > 0 )
		{
			point = level.enemy_spawns[ randomInt( level.enemy_spawns.size ) ];
			// The holdout spawns ordinary enemies. Charge and open share their
			// hound sequence and the heavy clock started at countdown entry.
			kind = "zombie";
			if ( state != "final_holdout" )
			{
				kind = maps\mp\gametypes\_zombiemode_special::final_kind( level.zm_final_special_spawned );
				if ( isDefined( level.zm_final_heavy_due ) )
				{
					if ( getTime() >= level.zm_final_heavy_due )
						kind = "heavy";
					else if ( kind == "heavy" )
						kind = "zombie";
				}
			}
			if ( kind == "zombie" )
				zombie = maps\mp\gametypes\_zombiemode_spawner::spawn_zombie( point );
			else
				zombie = maps\mp\gametypes\_zombiemode_special::spawn_special( kind );
			if ( !isDefined( zombie ) && kind == "quad" )
				zombie = maps\mp\gametypes\_zombiemode_spawner::spawn_zombie( point );
			if ( isDefined( zombie ) )
			{
				if ( state != "final_holdout" )
					level.zm_final_special_spawned++;
				if ( kind == "heavy" && isDefined( level.zm_final_heavy_due ) )
				{
					now = getTime();
					codolprintln( "CoDOL zm extraction: timed heavy at " +
						( now - level.zm_final_charge_started ) + " ms in " + state );
					interval = level.zm_rule_profile.final_heavy_interval_seconds * 1000;
					level.zm_final_heavy_due += interval;
					// A full wave can defer a heavy. Do not burst missed spawns
					// when slots become available again.
					if ( level.zm_final_heavy_due <= now )
						level.zm_final_heavy_due = now + interval;
				}
				zombie thread maps\mp\gametypes\_zombiemode_spawner::round_spawn_failsafe();
				started_failure = -1;
				wait( level.zombie_vars[ "zombie_spawn_delay" ] );
				continue;
			}
		}
		if ( started_failure < 0 )
			started_failure = getTime();
		if ( getTime() - started_failure >= 30000 )
		{
			maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "extraction_spawner_unavailable" );
			return;
		}
		wait( 0.2 );
	}
}

// Bounded diagnostics during the open window: record a nearby approach once
// and jump press edges, including rejected jumps outside the trigger. This
// makes a real-client failure distinguishable from a closed/downed/range case.
portal_input_trace()
{
	level endon( "end_game" );
	level endon( "zm_phase_changed" );
	jump_down = [];
	near_portal = [];
	while ( level.zm_state == "portal_open" )
	{
		players = getPlayers();
		for ( i = 0; i < players.size; i++ )
		{
			player = players[ i ];
			if ( is_true( player.zm_escaped ) )
				continue;
			slot = player getEntityNumber();
			jump = player jumpButtonPressed();
			nearest = 0;
			range = distance2d( player.origin, level.zm_portals[ 0 ].origin );
			for ( j = 1; j < level.zm_portals.size; j++ )
			{
				candidate = distance2d( player.origin, level.zm_portals[ j ].origin );
				if ( candidate < range )
				{
					nearest = j;
					range = candidate;
				}
			}
			portal = level.zm_portals[ nearest ];
			touching = player isTouching( portal.zm_exit );
			if ( touching && is_player_valid( player ) && !is_true( player.zm_extracting ) )
			{
				if ( !is_true( player.zm_portal_hint_active ) )
				{
					player ForceUseHintOn( &"ZOMBIE_USE_PORTAL" );
					player.zm_portal_hint_active = true;
				}
			}
			else
				player clear_portal_use_hint();
			near = range <= 256;
			if ( ( jump && !is_true( jump_down[ slot ] ) ) || ( near && !is_true( near_portal[ slot ] ) ) )
				codolPrintLn( "CoDOL zm portal input: player " + slot + " at " + player.origin +
					" portal " + nearest + " range " + range + " dz " + ( player.origin[ 2 ] - portal.origin[ 2 ] ) +
					" touching " + touching + " jump " + jump + " valid " + is_player_valid( player ) +
					" downed " + is_true( player.laststand ) );
			jump_down[ slot ] = jump;
			near_portal[ slot ] = near;
		}
		wait( 0.05 );
	}
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] clear_portal_use_hint();
}

clear_portal_use_hint()
{
	if ( is_true( self.zm_portal_hint_active ) )
	{
		self ForceUseHintOff();
		self.zm_portal_hint_active = false;
	}
}

clear_player_hud()
{
	self clear_portal_use_hint();
	if ( isDefined( self.zm_extraction_title ) )
		self.zm_extraction_title destroy();
	if ( isDefined( self.zm_extraction_timer ) )
		self.zm_extraction_timer destroy();
	if ( isDefined( self.zm_extraction_timer_background ) )
		self.zm_extraction_timer_background destroy();
	self.zm_extraction_title = undefined;
	self.zm_extraction_timer = undefined;
	self.zm_extraction_timer_background = undefined;
	slot = self getEntityNumber();
	for ( i = 0; i < level.zm_portals.size; i++ )
	{
		portal = level.zm_portals[ i ];
		if ( isDefined( portal.zm_icons ) && isDefined( portal.zm_icons[ slot ] ) )
			portal.zm_icons[ slot ] destroy();
	}
}

escape_input( exit )
{
	return self jumpButtonPressed() && isDefined( exit.zm_destination );
}

escape( exit )
{
	codolPrintLn( "CoDOL zm portal input: accepted player " + self getEntityNumber() + " at " + self.origin );
	self.zm_extracting = true;
	self clear_player_hud();
	self closeMenu();
	self closeInGameMenu();
	// Defer freezeControls until after codol_portalClimb finishes: C1_PMF_FROZEN
	// zeroes velocity and suppresses client/server mantle progression.
	self disableWeapons();
	self setCanDamage( false );
	self setVelocity( ( 0, 0, 0 ) );
	view = spawnStruct();
	view.climbing = false;
	self.zm_escape_view = view;
	self thread cleanup_on_disconnect( view );
	self thread jump_into_portal( exit );
}

cleanup_on_disconnect( view )
{
	self endon( "zm_escape_view_cleaned" );
	self waittill( "disconnect" );
	delete_view_entities( view );
}

delete_view_entities( view )
{
	if ( isDefined( view.mover ) )
		view.mover delete();
	if ( isDefined( view.camera ) )
		view.camera delete();
	if ( isDefined( view.travel ) )
		view.travel delete();
	if ( isDefined( view.flash ) )
		view.flash delete();
	if ( isDefined( view.black ) )
		view.black destroy();
}

cleanup_view()
{
	if ( !isDefined( self.zm_escape_view ) )
		return;
	self notify( "zm_escape_view_cleaned" );
	if ( is_true( self.zm_escape_view.vision ) )
		self visionSetNakedForPlayer( "", 0 );
	if ( self.zm_escape_view.climbing )
		self codol_portalClimb( false );
	if ( isDefined( self.zm_escape_view.camera ) )
		self cameraUnlink();
	if ( isDefined( self.zm_escape_view.mover ) )
		self unlink();
	delete_view_entities( self.zm_escape_view );
	self.zm_escape_view = undefined;
	self.zm_jump_mover = undefined;
	self stopLocalSound( "cyborg_telepoter_travel" );
}

jump_into_portal( exit )
{
	self endon( "disconnect" );
	level endon( "end_game" );
	start = self.origin;
	// The authored jump_target is on the approach side and faces the door;
	// it is not the landing point. Travel through the visible portal plane.
	look = exit.zm_destination.angles;
	if ( distance2d( start, exit.zm_portal_origin ) > 1 )
		look = vectorToAngles( exit.zm_portal_origin - start );
	look = ( 0, look[ 1 ], 0 );
	self setPlayerAngles( look );
	view = self.zm_escape_view;
	climb_msec = self codol_portalClimb( true );
	bank_time = 0.6;
	cross_time = 0.7;
	bank_height = 48;
	climbed = false;
	if ( climb_msec > 0 )
	{
		// Movement advances on user commands, not the level clock. The
		// deadline is only a fallback for a stalled or interrupted climb.
		view.climbing = true;
		self.zm_escape_stage = "climb";
		self.zm_jump_anim_msec = climb_msec;
		deadline = getTime() + climb_msec + 250;
		while ( !( self codol_portalClimbDone() ) && getTime() < deadline )
		{
			wait( 0.05 );
			if ( !isDefined( self.zm_escape_view ) || self.zm_escape_view != view )
				return;
		}
		climbed = self codol_portalClimbDone();
		self codol_portalClimb( false );
		view.climbing = false;
	}
	if ( climbed )
	{
		bank_time = 0.3;
		cross_time = 0.4;
		bank_height = 12;
	}
	else
		self.zm_jump_anim_msec = self codol_playJumpAnimation();

	// Carry the player and camera through the portal plane from the actual
	// end of the climb. The camera banks into the vortex as in the project.
	self freezeControls( true );
	self.zm_escape_stage = "dive";
	self playerHide();
	self disableWeapons();
	self setVelocity( ( 0, 0, 0 ) );
	start = self.origin;
	view.mover = spawn( "script_model", start );
	view.mover setModel( "tag_origin" );
	view.mover.angles = self.angles;
	self.zm_jump_mover = view.mover;
	self playerLinkTo( view.mover );
	view.camera = spawn( "script_model", self getEye() );
	view.camera setModel( "tag_origin" );
	view.camera.angles = self getPlayerAngles();
	self cameraLinkTo( view.camera, "tag_origin" );
	// Keep PM_NORMAL_LINKED while playerLinkTo( view.mover ) is active so Build 1649370
	// snapshot link projection is not rejected; portal_travel() sets intermission after unlink().

	eye_offset = view.camera.origin - start;
	destination = exit.zm_portal_origin + anglesToForward( look ) * 48 - eye_offset;
	apex = start + ( destination - start ) * 0.5 + ( 0, 0, bank_height );
	apex_look = vectorToAngles( exit.zm_portal_origin - ( apex + eye_offset ) );
	view.camera rotateTo( ( apex_look[ 0 ], look[ 1 ], -12 ), bank_time, 0.1, 0 );
	view.camera moveTo( apex + eye_offset, bank_time, 0.1, 0 );
	view.mover moveTo( apex, bank_time, 0.1, 0 );
	view.mover waittill( "movedone" );
	view.camera moveTo( destination + eye_offset, cross_time, 0, 0.1 );
	view.camera rotateTo( ( 8, look[ 1 ], 0 ), cross_time );
	view.mover moveTo( destination, cross_time, 0, 0.1 );
	view.mover waittill( "movedone" );
	// Let linked-player propagation consume the final mover position before
	// unlinking; a timer alone could retire the passenger below the target.
	wait( 0.05 );
	waittillframeend;
	self.zm_jump_landing = self.origin;
	self.zm_jump_camera_landing = view.camera.origin;
	self unlink();
	view.mover delete();
	self.zm_jump_mover = undefined;
	self portal_travel();
	self show_escape_scene();
	view = self.zm_escape_view;
	if ( isDefined( view.black ) )
	{
		view.black fadeOverTime( 0.25 );
		view.black.alpha = 0;
		wait 0.25;
		view.black destroy();
		view.black = undefined;
	}
	wait( 4.5 );
	self finish_escape();
}

portal_travel()
{
	view = self.zm_escape_view;
	theater = getDvar( "mapname" ) == "zm_theater_sh";
	black = newClientHudElem( self );
	black.horzAlign = "fullscreen";
	black.vertAlign = "fullscreen";
	black.foreground = true;
	black.sort = 100;
	black setShader( "black", 640, 480 );
	black.color = ( 0, 0, 0 );
	black.alpha = 1;
	view.black = black;
	self hide();
	// Keep the tunnel outside the play area. Only its owner receives this FX;
	// teammates still fighting at the exit keep their ordinary map view.
	// Use each map's authored black room; Sumpf has none and keeps the
	// verified empty-space fallback. Keep the body away from the camera.
	origin = ( -9567, 3912, 239 );
	look = ( 0, 180, 0 );
	room = getEnt( "teleport_room_0", "targetname" );
	if ( isDefined( room ) )
	{
		origin = room.origin + ( 0, 0, 64 );
		if ( theater )
			look = room.angles;
	}
	forward = anglesToForward( look );
	up = anglesToUp( look );
	self setOrigin( origin - forward * 256 );
	self.sessionstate = "intermission";
	view.camera.origin = origin;
	view.camera.angles = look;
	self setPlayerAngles( look );
	if ( !theater )
	{
		self visionSetNakedForPlayer( "zm_begin", 0 );
		view.vision = true;
	}
	wait( 0.1 );
	// The original graph contains the core, blue cloud, lightning and rays.
	// It faces the viewer; placing the camera at its emitter or facing its
	// back produces scattered stars instead of the reference tunnel.
	view.travel = spawnFx( level.zm_portal_effects[ "travel" ], origin + forward * 48, forward * -1, up );
	view.travel hide();
	view.travel showToPlayer( self );
	triggerFx( view.travel );
	self playLocalSound( "cyborg_telepoter_travel" );
	if ( theater )
		black fadeOverTime( 0.2 );
	black.alpha = 0;
	self.zm_escape_stage = "travel";
	self thread maps\mp\gametypes\_zombiemode_audio::extraction_complete();
	codolPrintLn( "CoDOL zm extraction: player " + self getEntityNumber() + " spatial tunnel 2s" );
	wait( 2 );
	if ( theater )
	{
		black fadeOverTime( 0.2 );
		black.alpha = 1;
		wait 0.2;
	}
	view.travel delete();
	view.travel = undefined;
	if ( theater )
		return;
	view.flash = spawnFx( level.zm_portal_effects[ "flash" ], origin + forward * 48, forward * -1, up );
	view.flash hide();
	view.flash showToPlayer( self );
	triggerFx( view.flash );
	codolPrintLn( "CoDOL zm extraction: player " + self getEntityNumber() + " arrival flash 1.5s" );
	wait( 1.5 );
	view.flash delete();
	view.flash = undefined;
	self visionSetNakedForPlayer( "", 0.5 );
	view.vision = false;
	// The confirmed 5.32s travel sample trails into the fixed scene.
	black destroy();
	view.black = undefined;
}

show_escape_scene()
{
	points = getEntArray( "mp_global_intermission", "classname" );
	if ( points.size > 0 )
	{
		point = points[ 0 ];
		self.zm_escape_view.camera.origin = point.origin;
		self.zm_escape_view.camera.angles = point.angles;
		self setPlayerAngles( point.angles );
	}
	self.zm_escape_stage = "scene";
	codolPrintLn( "CoDOL zm extraction: player " + self getEntityNumber() + " authored scene 4.5s" );
}

finish_escape()
{
	self cleanup_view();
	self.zm_extracting = false;
	self.sessionstate = "intermission";
	self hide();
	// Stay on the authored view while teammates complete their escape window.
	points = getEntArray( "mp_global_intermission", "classname" );
	if ( points.size > 0 )
	{
		self setOrigin( points[ 0 ].origin );
		self setPlayerAngles( points[ 0 ].angles );
	}
	codolPrintLn( "CoDOL zm extraction: player " + self getEntityNumber() + " escaped" );
}

commit_result( result )
{
	allies = 0;
	axis = 0;
	if ( result == "success" )
	{
		allies = 1;
		setWinningTeam( "allies" );
		if ( level.zm_difficulty == 0 )
		{
			// Build1649370 mp/unlockflags.csv maps uf_fc_completed_easy to
			// secure unlockFlagsNew[110] (short). The ordinary K profile push
			// and final leave flush deliver this before the lobby saves task 6.
			players = getPlayers();
			for ( i = 0; i < players.size; i++ )
			{
				if ( players[ i ].isbot && !getDvarInt( "scr_zm_challenges_testclients" ) )
					continue;
				if ( players[ i ] getPlayerData( "unlockFlagsNew", 110 ) == 0 )
					players[ i ] setPlayerData( "unlockFlagsNew", 110, 1 );
			}
		}
	}
	else if ( result == "failed" )
	{
		axis = 1;
		setWinningTeam( "axis" );
	}
	// The native AAR/report consumes these actual team scores.
	setTeamScore( "allies", allies );
	setTeamScore( "axis", axis );
	codolPrintLn( "CoDOL zm extraction: committed " + result + " teams " + allies + ":" + axis );
}

close()
{
	clear_emp_flash();
	clear_arrival_warning();
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		if ( is_true( players[ i ].zm_extracting ) )
			players[ i ] finish_escape();
		players[ i ] clear_player_hud();
	}
	for ( i = 0; i < level.zm_portals.size; i++ )
	{
		portal = level.zm_portals[ i ];
		if ( isDefined( portal.zm_icon ) )
			portal.zm_icon destroy();
		portal.zm_icon = undefined;
		if ( isDefined( portal.zm_fx ) )
			portal.zm_fx delete();
		if ( isDefined( portal.zm_model ) )
		{
			portal.zm_model stopLoopSound();
			if ( level.zm_state == "success" || level.zm_state == "failed" )
				playFx( level.zm_portal_effects[ "close" ], portal.origin + ( 0, 0, 55 ) );
			portal.zm_model delete();
		}
		if ( isDefined( portal.zm_exit ) )
			portal.zm_exit delete();
		objective_delete( 28 + i );
	}
	if ( isDefined( level.zm_extraction_title ) )
	{
		level.zm_extraction_title destroy_hud();
		level.zm_extraction_title = undefined;
		level.zm_extraction_timer destroy_hud();
		level.zm_extraction_timer = undefined;
	}
	codolPrintLn( "CoDOL zm extraction: closed" );
}
