// Clean-room ZM special rounds, special actor spawners, and extraction flow.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_special()
{
	level.zm_challenges_done = [];
	level.zm_heavy_death_radius = 300;
	level.zm_heavy_death_damage = 450;
	level.zm_heavy_death_damage_max = 5000;
	level.zm_heavy_death_delay = 2.0;
	level.zm_heavy_death_fx = loadFx( "weapon/satchel/fx_explosion_satchel_generic" );
	level.zm_special_spawners = [];
	level.zm_special_spawners[ "dog" ] = spawnActorSpawner( "actor_zombie_dog", ( 0, 0, 0 ) );
	if ( isDefined( level.zm_special_spawners[ "dog" ] ) )
	{
		level.zm_special_spawners[ "dog" ] setSpawnerTeam( "axis" );
	}
	level.zm_special_spawners[ "heavy" ] = spawnActorSpawner( "actor_zombie_juggernaut_melee", ( 0, 0, 0 ) );
	if ( isDefined( level.zm_special_spawners[ "heavy" ] ) )
	{
		level.zm_special_spawners[ "heavy" ] setSpawnerTeam( "axis" );
	}
	level.zm_special_spawners[ "heavy_armed" ] = spawnActorSpawner( "actor_zombie_juggernaut", ( 0, 0, 0 ) );
	if ( isDefined( level.zm_special_spawners[ "heavy_armed" ] ) )
	{
		level.zm_special_spawners[ "heavy_armed" ] setSpawnerTeam( "axis" );
	}
	level.zm_final_active = false;
	level.zm_final_phase = "idle";
	level.zm_final_spawned = 0;
	level.zm_escaped_count = 0;
	level.zm_next_heavy_time = undefined;
	level thread watch_round_challenges();
}

special_map_enabled()
{
	mapname = getDvar( "mapname" );
	return mapname == "zm_asylum_sh" || mapname == "zm_prototype_sh" ||
		mapname == "zm_sumpf_sh" || mapname == "zm_factory_sh";
}

round_kind( roundNum, ordinal )
{
	if ( !special_map_enabled() )
	{
		return "zombie";
	}
	if ( roundNum >= 4 && roundNum % 4 == 0 && ordinal == 0 )
	{
		return "heavy";
	}
	if ( roundNum >= 8 && roundNum % 4 == 0 && ordinal == 1 )
	{
		return "heavy_armed";
	}
	if ( roundNum >= 3 && ordinal % 5 == 2 )
	{
		return "dog";
	}
	return "zombie";
}

final_kind( ordinal )
{
	return round_kind( 8, ordinal );
}

on_actor_killed( actor )
{
	if ( !isDefined( actor ) )
	{
		return;
	}
	kind = "";
	if ( isDefined( actor.zm_special_kind ) )
	{
		kind = actor.zm_special_kind;
	}
	if ( kind == "heavy" || kind == "heavy_armed" )
	{
		actor thread heavy_death_explosion();
	}
}

heavy_death_explosion()
{
	if ( isDefined( self.zm_heavy_explosion_pending ) && self.zm_heavy_explosion_pending )
	{
		return;
	}
	if ( ( isDefined( self.zm_bookkeeping_death ) && self.zm_bookkeeping_death ) ||
	     ( isDefined( self.no_powerup_drop ) && self.no_powerup_drop ) )
	{
		return;
	}
	self.zm_heavy_explosion_pending = true;
	level endon( "game_ended" );
	wait( level.zm_heavy_death_delay );
	if ( level.game_ended )
	{
		return;
	}
	self playSound( "zmb_juggernaut_death" );
	if ( isDefined( level.zm_heavy_death_fx ) )
	{
		playFx( level.zm_heavy_death_fx, self.origin );
	}
	codol_radiusdamage( self.origin + ( 0, 0, 40 ), level.zm_heavy_death_radius,
		level.zm_heavy_death_damage_max, level.zm_heavy_death_damage, self,
		"zombie_cymbal_monkey", "MOD_GRENADE_SPLASH" );
	self hide();
}

watch_round_challenges()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "end_of_round" );
		award_round_milestone( level.round_number );
	}
}

award_round_milestone( clearedRound )
{
	bonus = 0;
	label = "";
	if ( clearedRound == 5 )
	{
		bonus = 500;
		label = "Survivor I (Round 5)";
	}
	else if ( clearedRound == 10 )
	{
		bonus = 1000;
		label = "Survivor II (Round 10)";
	}
	else if ( clearedRound == 15 )
	{
		bonus = 2000;
		label = "Survivor III (Round 15)";
	}
	if ( bonus <= 0 )
	{
		return;
	}
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] maps\mp\gametypes\_zm_score::add_points( bonus );
		players[ i ] iprintlnbold( "Challenge: " + label + " (+" + bonus + ")" );
	}
}

run_final_extraction()
{
	if ( level.zm_final_active )
	{
		return;
	}
	level.zm_final_active = true;
	portals = getEntArray( "teleporter_portal", "targetname" );
	if ( !isDefined( portals ) || portals.size < 1 )
	{
		maps\mp\gametypes\_zombiemode::end_game( "round_limit" );
		return;
	}
	portal = portals[ randomInt( portals.size ) ];
	level.zm_final_portal = portal;
	level.zm_final_exit = spawn( "trigger_radius", portal.origin - ( 0, 0, 224 ), 0, 176, 384 );
	if ( isDefined( level.zm_final_exit ) )
	{
		level.zm_final_exit enableLinkTo();
	}
	level thread final_extraction_driver();
}

final_timing()
{
	holdout = 0.0;
	charge = 180.0;
	window = 30.0;
	if ( isDefined( level.zm_rule_profile ) )
	{
		holdout = level.zm_rule_profile.holdout_seconds;
		charge = level.zm_rule_profile.charge_seconds;
		window = level.zm_rule_profile.portal_seconds;
	}
	timing = [];
	timing[ 0 ] = holdout;
	timing[ 1 ] = charge;
	timing[ 2 ] = window;
	return timing;
}

final_begin_charge()
{
	level.zm_final_phase = "portal_charge";
	level.no_zombies = false;
	level.zm_portal_charge_time = getTime();
	interval = 60;
	first_delay = 15;
	if ( isDefined( level.zm_rule_profile ) )
	{
		interval = level.zm_rule_profile.boss_interval_sec;
		first_delay = level.zm_rule_profile.boss_first_delay_sec;
	}
	level.zm_next_heavy_time = level.zm_portal_charge_time + int( first_delay * 1000 );
}

final_try_escape_player( player )
{
	if ( !zm_player_valid( player ) || ( isDefined( player.zm_escaped ) && player.zm_escaped ) )
	{
		return false;
	}
	if ( !isDefined( level.zm_final_exit ) || !player isTouching( level.zm_final_exit ) )
	{
		return false;
	}
	player.zm_escaped = true;
	player.ignoreme = true;
	level.zm_escaped_count = level.zm_escaped_count + 1;
	player notify( "zm_extracted" );
	return true;
}

final_wait_for_escape( window )
{
	deadline = getTime() + int( window * 1000.0 );
	while ( getTime() < deadline && !level.game_ended )
	{
		players = zm_get_players();
		for ( i = 0; i < players.size; i++ )
		{
			if ( final_try_escape_player( players[ i ] ) )
			{
				maps\mp\gametypes\_zombiemode::end_game( "extraction_success" );
				return;
			}
		}
		wait( 0.25 );
	}
}

final_extraction_driver()
{
	level endon( "end_game" );
	timing = final_timing();
	level.zm_final_phase = "final_holdout";
	level.no_zombies = false;
	level thread final_spawn_loop();
	if ( timing[ 0 ] > 0.0 )
	{
		wait( timing[ 0 ] * 1.0 );
	}
	if ( level.game_ended )
	{
		return;
	}
	level.zm_final_phase = "emp";
	level.no_zombies = true;
	maps\mp\gametypes\_zm_spawner::clear_zombies();
	level.zombie_total = 0;
	wait( 0.2 );
	if ( level.game_ended )
	{
		return;
	}
	final_begin_charge();
	maps\mp\gametypes\_zm_audio::play_voice_all( "fx_zm_gen_portal_timer_start" );
	wait( timing[ 1 ] * 1.0 );
	if ( level.game_ended )
	{
		return;
	}
	level.zm_final_phase = "portal_open";
	maps\mp\gametypes\_zm_audio::play_voice_all( "fx_zm_gen_portal_opening_01" );
	final_wait_for_escape( timing[ 2 ] );
	if ( !level.game_ended )
	{
		maps\mp\gametypes\_zombiemode::end_game( "extraction_failed" );
	}
}

final_spawn_loop()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		phase = level.zm_final_phase;
		if ( phase != "final_holdout" && phase != "portal_charge" && phase != "portal_open" )
		{
			return;
		}
		wait( 1.5 );
		if ( level.game_ended )
		{
			return;
		}
		if ( maps\mp\gametypes\_zm_spawner::get_alive_zombie_count() >= level.zombie_ai_limit )
		{
			continue;
		}
		kind = final_kind( level.zm_final_spawned );
		if ( phase != "final_holdout" && isDefined( level.zm_next_heavy_time ) && getTime() >= level.zm_next_heavy_time )
		{
			kind = "heavy";
			now = getTime();
			interval = int( level.zm_rule_profile.boss_interval_sec * 1000 );
			while ( level.zm_next_heavy_time <= now )
			{
				level.zm_next_heavy_time = level.zm_next_heavy_time + interval;
			}
		}
		if ( kind != "zombie" )
		{
			level.zm_final_spawned = level.zm_final_spawned + 1;
		}
		ai = maps\mp\gametypes\_zm_spawner::spawn_final_enemy( kind );
		if ( !isDefined( ai ) )
		{
			wait( 0.5 );
		}
	}
}
