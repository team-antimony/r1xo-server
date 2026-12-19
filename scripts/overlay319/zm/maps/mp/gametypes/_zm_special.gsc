// Clean-room ZM special rounds, challenges, and optional extraction.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_special()
{
	level.zm_challenges_done = [];
	level.zm_heavy_death_radius = 300;
	level.zm_heavy_death_damage = 450;
	level thread watch_round_challenges();
	level thread watch_extraction();
}

round_kind( roundNum, ordinal )
{
	if ( roundNum >= 4 && roundNum % 4 == 0 && ordinal == 0 )
	{
		return "heavy";
	}
	if ( roundNum >= 8 && roundNum % 4 == 0 && ordinal == 1 )
	{
		return "heavy_armed";
	}
	return "zombie";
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
		origin = actor.origin + ( 0, 0, 40 );
		codol_radiusdamage( origin, level.zm_heavy_death_radius, 5000, level.zm_heavy_death_damage, actor, "zombie_cymbal_monkey", "MOD_GRENADE_SPLASH" );
	}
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

watch_extraction()
{
	level endon( "game_ended" );
	targetRound = getDvarInt( "zm_extraction_round" );
	if ( targetRound <= 0 )
	{
		return;
	}
	for ( ;; )
	{
		level waittill( "end_of_round" );
		if ( level.round_number >= targetRound )
		{
			run_extraction_holdout();
			return;
		}
	}
}

run_extraction_holdout()
{
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] iprintlnbold( "EXTRACTION READY - Hold out for 30 seconds!" );
	}
	players[ 0 ] setClientDvar( "ui_hud_final_round", "1" );
	wait( 30.0 );
	alive = zm_get_valid_players();
	if ( alive.size > 0 )
	{
		for ( i = 0; i < alive.size; i++ )
		{
			alive[ i ] maps\mp\gametypes\_zm_score::add_points( 2500 );
			alive[ i ] iprintlnbold( "EXTRACTION COMPLETE!" );
		}
		maps\mp\gametypes\_zombiemode::end_game( "extraction_success" );
	}
}
