// Finite survival -> holdout -> EMP -> portal charge -> extraction -> terminal.
// SPDX-License-Identifier: AGPL-3.0-or-later
// A map must bind its REAL exits and special-enemy/portal handlers. Historical
// web descriptions do not establish coordinates, timers, enemy species or the
// target build's reward schema. Missing bindings abort, never grant a victory.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	maps\mp\gametypes\_zombiemode_join::init();
	level.zm_state = "waiting";
	level.zm_result = undefined;
	level.zm_end_reason = undefined;
	level.zm_escaped_count = 0;
	level.zm_rounds_completed = 0;
	level.zm_cortex_silent = false;
	level.zm_final_configured = false;
	level.zm_cleanup_done = false;
	level.zm_wait_for_team_extraction = false;
	level.zm_commit_result_func = undefined;
	level.zm_escape_input_func = undefined;
	level.zm_round_limit = maps\mp\gametypes\_zombiemode_rules::historical_round_limit( level.zm_difficulty );
}

// Called by a map before the first round. exits are actual trigger entities;
// phase_func must present/close its real portals, spawn_func owns its verified
// species, escape_func moves a player into the map's real extracted state.
// All phase callbacks must stop work on zm_phase_changed and end_game.
// escape_func runs on the player and must not wait. No client escape request
// or anonymous notify can award completion; touches are checked server-side.
configure( rounds, holdout, charge, window, exits, required, spawn_func, phase_func, escape_func )
{
	if ( level.zm_state != "waiting" || !isDefined( exits ) || !isDefined( spawn_func ) ||
		!isDefined( phase_func ) || !isDefined( escape_func ) || !isDefined( level.zm_clear_enemies_func ) )
		return false;
	if ( !maps\mp\gametypes\_zombiemode_rules::valid_final_config( rounds, holdout, charge,
		window, exits.size, required, level.zm_expected_players ) )
		return false;
	for ( i = 0; i < exits.size; i++ )
	{
		if ( !isDefined( exits[ i ] ) || !isDefined( exits[ i ].classname ) ||
			( exits[ i ].classname != "trigger_radius" && exits[ i ].classname != "trigger_multiple" ) )
			return false;
	}
	level.zm_round_limit = rounds;
	level.zm_holdout_seconds = holdout;
	level.zm_charge_seconds = charge;
	level.zm_portal_seconds = window;
	level.zm_exit_triggers = exits;
	level.zm_required_escapes = required;
	level.zm_final_spawn_func = spawn_func;
	level.zm_final_phase_func = phase_func;
	level.zm_escape_func = escape_func;
	level.zm_final_configured = true;
	return true;
}

set_phase( phase )
{
	level.zm_state = phase;
	if ( phase == "final_holdout" )
		maps\mp\gametypes\_zombiemode_audio::final_round_started();
	setDvar( "scr_zm_join_open", !level.gameEnded && ( phase == "round_active" || phase == "round_break" ) );
	level notify( "zm_phase_changed", phase );
	codolprintln( "CoDOL zm phase: " + phase );
}

// The result is committed BEFORE notify/wait, so competing death, timeout and
// extraction callbacks cannot replace a terminal result or pay completion twice.
finish( result, reason )
{
	if ( isDefined( level.zm_result ) || level.gameEnded )
		return false;
	if ( result != "success" && result != "failed" && result != "aborted" )
		return false;
	level.zm_result = result;
	level.zm_end_reason = reason;
	level.gameEndTime = getTime();
	level.gameEnded = true;
	level.no_zombies = true;
	flag_clear( "spawn_zombies" );
	if ( isDefined( level.zm_commit_result_func ) )
		[[ level.zm_commit_result_func ]]( result );
	set_phase( result );
	level notify( "end_of_round" );
	level notify( "end_game" );
	return true;
}

run_final_round()
{
	level endon( "end_game" );
	if ( !level.zm_final_configured )
	{
		finish( "aborted", "missing_verified_final_bindings" );
		return;
	}
	set_phase( "final_holdout" );
	[[ level.zm_final_phase_func ]]( "final_holdout" );
	level thread [[ level.zm_final_spawn_func ]]( "final_holdout" );
	wait_seconds( level.zm_holdout_seconds );

	// No per-kill reward/drop for the EMP sweep, and no survival spawner left
	// running while the map switches to its special-enemy phase.
	set_phase( "emp" );
	level.no_zombies = true;
	flag_clear( "spawn_zombies" );
	level notify( "end_of_round" );
	[[ level.zm_final_phase_func ]]( "emp" );
	[[ level.zm_clear_enemies_func ]]();
	level.zombie_total = 0;
	waittillframeend;

	set_phase( "portal_charge" );
	level.no_zombies = false;
	flag_set( "spawn_zombies" );
	[[ level.zm_final_phase_func ]]( "portal_charge" );
	level thread [[ level.zm_final_spawn_func ]]( "portal_charge" );
	wait_seconds( level.zm_charge_seconds );

	set_phase( "portal_open" );
	[[ level.zm_final_phase_func ]]( "portal_open" );
	// Charge and open are separate worker lifetimes; the map explicitly owns
	// which enemy composition should continue during the extraction window.
	level thread [[ level.zm_final_spawn_func ]]( "portal_open" );
	deadline = getTime() + level.zm_portal_seconds * 1000;
	grace = 2000;
	if ( isDefined( level.zm_extraction_animation_grace ) )
		grace = level.zm_extraction_animation_grace;
	// A jump accepted before collapse may finish its presentation. Never
	// admit another player after the original deadline or wait without a bound.
	while ( getTime() < deadline || ( getTime() < deadline + grace && has_extraction_animation() ) )
	{
		players = getPlayers();
		for ( i = 0; i < players.size; i++ )
		{
			player = players[ i ];
			if ( !is_player_valid( player ) || is_true( player.zm_escaped ) )
				continue;
			if ( getTime() >= deadline )
				continue;
			for ( j = 0; j < level.zm_exit_triggers.size; j++ )
			{
				if ( isDefined( level.zm_exit_triggers[ j ] ) && player isTouching( level.zm_exit_triggers[ j ] ) )
				{
					if ( isDefined( level.zm_escape_input_func ) &&
						!player [[ level.zm_escape_input_func ]]( level.zm_exit_triggers[ j ] ) )
						continue;
					player.zm_escaped = true;
					player.ignoreme = true;
					level.zm_escaped_count++;
					if ( isDefined( level.zm_escape_input_func ) )
						player [[ level.zm_escape_func ]]( level.zm_exit_triggers[ j ] );
					else
						player [[ level.zm_escape_func ]]();
					player notify( "zm_extracted" );
					break;
				}
			}
		}
		if ( level.zm_escaped_count >= level.zm_required_escapes &&
			!has_extraction_animation() &&
			( !level.zm_wait_for_team_extraction || !has_unextracted_survivor() ) )
		{
			finish( "success", "extraction_requirement_met" );
			return;
		}
		wait( 0.05 );
	}
	if ( level.zm_escaped_count >= level.zm_required_escapes )
		finish( "success", "extraction_requirement_met" );
	else
		finish( "failed", "portal_closed" );
}

has_extraction_animation()
{
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		if ( is_true( players[ i ].zm_extracting ) )
			return true;
	}
	return false;
}

has_unextracted_survivor()
{
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		if ( !is_true( players[ i ].zm_escaped ) && isAlive( players[ i ] ) &&
			players[ i ].sessionstate != "spectator" && players[ i ].sessionstate != "intermission" )
			return true;
	}
	return false;
}

wait_seconds( seconds )
{
	level.zm_phase_deadline = getTime() + seconds * 1000;
	while ( getTime() < level.zm_phase_deadline )
		wait( 0.05 );
}

cleanup()
{
	if ( level.zm_cleanup_done || !isDefined( level.zm_result ) )
		return;
	level.zm_cleanup_done = true;
	level.no_zombies = true;
	flag_clear( "spawn_zombies" );
	level notify( "end_of_round" );
	level notify( "zm_phase_changed", "closed" );
	if ( level.zm_final_configured )
		[[ level.zm_final_phase_func ]]( "closed" );
	if ( isDefined( level.countdown_hud ) )
	{
		level.countdown_hud destroy_hud();
		level.countdown_hud = undefined;
	}
	level notify( "zm_result_ready", level.zm_result, level.zm_end_reason );
	// Persistence/after-action consumers must bind to the measured build164
	// schema. A script result is not an already committed GP/profile update.
}
