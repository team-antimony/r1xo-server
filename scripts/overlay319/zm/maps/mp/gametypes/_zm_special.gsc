// Clean-room ZM special enemies (juggernaut/brute variants & dog wave hooks),
// round challenges, and optional extraction objective for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_special()
{
	level.zm_jugg_models = [];
	candidates = [];
	candidates[ 0 ] = "c_zom_juggernaut_body1";
	candidates[ 1 ] = "c_zom_juggernaut_body_BLUE";
	candidates[ 2 ] = "c_zom_juggernaut_body_ORANGE";
	candidates[ 3 ] = "c_zom_juggernaut_body_RED";
	candidates[ 4 ] = "c_zom_juggernaut_body_YEL";
	for ( i = 0; i < candidates.size; i++ )
	{
		if ( zm_precache_safe_model( candidates[ i ] ) )
		{
			level.zm_jugg_models[ level.zm_jugg_models.size ] = candidates[ i ];
		}
	}
	if ( zm_precache_safe_model( "zombie_wolf" ) )
	{
		level.zm_dog_model = "zombie_wolf";
	}
	level.zm_challenges_done = [];
	level thread watch_round_challenges();
	level thread watch_extraction();
}

is_special_round( roundNum )
{
	return roundNum >= 5 && ( roundNum % 5 == 0 );
}

apply_special_variant( actor, roundNum )
{
	if ( !isDefined( actor ) )
	{
		return;
	}
	if ( is_special_round( roundNum ) && level.zm_jugg_models.size > 0 && randomInt( 4 ) == 0 )
	{
		model = level.zm_jugg_models[ randomInt( level.zm_jugg_models.size ) ];
		actor setModel( model );
		actor.maxhealth = int( level.zm_zombie_health * 3.0 );
		actor.health = actor.maxhealth;
		actor.zm_is_brute = true;
		actor.zm_speed_tier = "run";
	}
}

watch_round_challenges()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "end_of_round" );
		award_round_milestone( level.zm_round );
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
		players[ i ] add_points( bonus );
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
		if ( level.zm_round >= targetRound )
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
		players[ i ] iprintlnbold( "EXTRACTION READY — Hold out for 30 seconds!" );
	}
	wait 30.0;
	alive = zm_get_alive_players();
	if ( alive.size > 0 )
	{
		for ( i = 0; i < alive.size; i++ )
		{
			alive[ i ] add_points( 2500 );
			alive[ i ] iprintlnbold( "EXTRACTION COMPLETE!" );
		}
		maps\mp\gametypes\_zombiemode::end_game();
	}
}
