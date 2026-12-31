// Clean-room Zarena wave metadata loader (Recruit/Veteran/Hero/Unlimited) and dvar sync.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

set_dvar( name, value )
{
	SetDvar( name, "" + value );
	players = getPlayers();
	if ( !isDefined( players ) )
	{
		return;
	}
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) )
		{
			players[ i ] setClientDvar( name, "" + value );
		}
	}
}

is_unlimited_mode()
{
	return getDvar( "zarena_round_table" ) == "unlimited";
}

island_wave_table( difficulty )
{
	if ( is_unlimited_mode() )
	{
		return "mp/zarena_island_waves_unlimited.csv";
	}
	if ( isDefined( difficulty ) && difficulty == 2 )
	{
		return "mp/zarena_island_waves_hero.csv";
	}
	if ( isDefined( difficulty ) && difficulty == 1 )
	{
		return "mp/zarena_island_waves_veteran.csv";
	}
	return "mp/zarena_island_waves_recruit.csv";
}

island_csv_cell( difficulty, wave, col )
{
	tbl = island_wave_table( difficulty );
	row = wave - 1;
	if ( row < 0 )
	{
		row = 0;
	}
	raw = tableLookupByRow( tbl, row, col );
	if ( isDefined( raw ) && raw != "" )
	{
		return raw;
	}
	return "";
}

island_csv_spawn_rate( difficulty, wave )
{
	raw = island_csv_cell( difficulty, wave, 4 );
	if ( raw != "" )
	{
		rate = float( raw );
		if ( rate > 0.0 )
		{
			if ( rate < 0.05 )
			{
				return 0.05;
			}
			return rate;
		}
	}
	if ( wave >= 14 )
	{
		return 0.25;
	}
	if ( wave >= 9 )
	{
		return 0.35;
	}
	return 0.5;
}

island_csv_lane_mask( difficulty, wave )
{
	return island_csv_cell( difficulty, wave, 10 );
}

island_csv_special_pool( difficulty, wave )
{
	raw = island_csv_cell( difficulty, wave, 9 );
	out = [];
	if ( raw == "" )
	{
		return out;
	}
	entries = strTok( raw, "|" );
	for ( i = 0; i < entries.size; i++ )
	{
		parts = strTok( entries[ i ], "-" );
		if ( parts.size < 1 || parts[ 0 ] == "" )
		{
			continue;
		}
		tok = parts[ 0 ];
		weight = 2;
		if ( parts.size >= 2 )
		{
			if ( parts[ 1 ] == "common" )
			{
				weight = 3;
			}
			else if ( parts[ 1 ] == "rare" )
			{
				weight = 1;
			}
		}
		for ( w = 0; w < weight; w++ )
		{
			out[ out.size ] = tok;
		}
	}
	return out;
}

total_waves( difficulty )
{
	if ( za_is_coliseum() )
	{
		if ( is_unlimited_mode() )
		{
			return 999;
		}
		if ( difficulty == 2 )
		{
			return 15;
		}
		if ( difficulty == 1 )
		{
			return 12;
		}
		return 10;
	}
	if ( is_unlimited_mode() )
	{
		return 999;
	}
	if ( difficulty == 2 )
	{
		return 23;
	}
	if ( difficulty == 1 )
	{
		return 21;
	}
	return 17;
}

seat_scale_factor( numPlayers )
{
	if ( numPlayers <= 1 )
	{
		return 0.85;
	}
	if ( numPlayers >= 4 )
	{
		return 1.00;
	}
	return 0.85 + ( numPlayers - 1 ) * 0.05;
}

alive_ai_cap( wave )
{
	// Native server holds 24 AI slots total; reserve 4 for summons and atomic swaps.
	cap = 10 + int( wave / 2 );
	if ( cap > 20 )
	{
		cap = 20;
	}
	return cap;
}

table( difficulty )
{
	return wave_totals();
}

wave_totals()
{
	totals = [];
	totals[ 0 ] = 18;
	totals[ 1 ] = 24;
	totals[ 2 ] = 28;
	totals[ 3 ] = 34;
	totals[ 4 ] = 30;
	totals[ 5 ] = 35;
	totals[ 6 ] = 40;
	totals[ 7 ] = 45;
	totals[ 8 ] = 38;
	totals[ 9 ] = 44;
	totals[ 10 ] = 44;
	totals[ 11 ] = 48;
	totals[ 12 ] = 38;
	totals[ 13 ] = 44;
	totals[ 14 ] = 48;
	totals[ 15 ] = 52;
	totals[ 16 ] = 58;
	return totals;
}

wave_healths()
{
	healths = [];
	healths[ 0 ] = 150;
	healths[ 1 ] = 175;
	healths[ 2 ] = 200;
	healths[ 3 ] = 200;
	healths[ 4 ] = 225;
	healths[ 5 ] = 225;
	healths[ 6 ] = 250;
	healths[ 7 ] = 250;
	healths[ 8 ] = 275;
	healths[ 9 ] = 300;
	healths[ 10 ] = 300;
	healths[ 11 ] = 325;
	healths[ 12 ] = 325;
	healths[ 13 ] = 350;
	healths[ 14 ] = 350;
	healths[ 15 ] = 375;
	healths[ 16 ] = 400;
	return healths;
}

wave_spawn_total( difficulty, wave )
{
	totals = wave_totals();
	idx = wave - 1;
	if ( idx < 0 )
	{
		idx = 0;
	}
	if ( idx >= totals.size )
	{
		idx = totals.size - 1;
	}
	base = totals[ idx ];
	players = za_get_players();
	scaled = int( base * seat_scale_factor( players.size ) );
	if ( scaled < 6 )
	{
		scaled = 6;
	}
	return scaled;
}

wave_health_total( difficulty, wave )
{
	healths = wave_healths();
	idx = wave - 1;
	if ( idx < 0 )
	{
		idx = 0;
	}
	if ( idx >= healths.size )
	{
		idx = healths.size - 1;
	}
	hp = healths[ idx ];
	if ( difficulty == 1 )
	{
		hp = int( hp * 1.25 );
	}
	else if ( difficulty >= 2 )
	{
		hp = int( hp * 1.40 );
	}
	if ( wave > 17 )
	{
		hp = hp + ( wave - 17 ) * 25;
	}
	if ( hp > 2400 )
	{
		hp = 2400;
	}
	return hp;
}

spawn_interval_total( difficulty, wave )
{
	if ( wave <= 2 )
	{
		return 6;
	}
	return 15;
}

ready_seconds( wave )
{
	if ( wave <= 1 )
	{
		return 6;
	}
	return 15;
}

is_bonus_xp_wave( difficulty, wave )
{
	if ( za_is_coliseum() && difficulty == 2 )
	{
		return wave == 8 || wave == 9 || wave == 11 || wave == 13;
	}
	return false;
}

is_boss_wave( difficulty, wave )
{
	if ( za_is_coliseum() )
	{
		if ( is_unlimited_mode() )
		{
			return wave > 0 && wave % 15 == 0;
		}
		if ( difficulty == 2 )
		{
			return wave == 15;
		}
		if ( difficulty == 1 )
		{
			return wave == 12;
		}
		return wave == 10;
	}
	if ( is_unlimited_mode() )
	{
		return wave > 0 && wave % 20 == 0;
	}
	if ( difficulty == 2 )
	{
		return wave == 23;
	}
	if ( difficulty == 1 )
	{
		return wave == 21;
	}
	return wave == 17;
}

timed_spawn_window_seconds( difficulty, wave )
{
	if ( za_is_coliseum() && difficulty == 2 && ( wave == 8 || wave == 11 ) )
	{
		return 45;
	}
	return 0;
}

region_for_wave( wave )
{
	if ( za_is_coliseum() )
	{
		return "coliseum";
	}
	if ( wave <= 4 )
	{
		return "beach";
	}
	if ( wave <= 8 )
	{
		return "jungle";
	}
	if ( wave <= 12 )
	{
		return "cavern";
	}
	if ( wave <= 16 )
	{
		return "fortress";
	}
	return "final_beach";
}

wave_specials( wave )
{
	return maps\mp\gametypes\_zarena_hooks::hook_wave_specials( wave );
}

island_wave_specials( wave )
{
	diff = 0;
	if ( isDefined( level.zarena_difficulty ) )
	{
		diff = level.zarena_difficulty;
	}
	csvPool = island_csv_special_pool( diff, wave );
	if ( csvPool.size > 0 )
	{
		return csvPool;
	}
	if ( wave <= 8 )
	{
		return wave_specials_early( wave );
	}
	if ( wave <= 12 )
	{
		return wave_specials_mid( wave );
	}
	return wave_specials_final( wave );
}

wave_specials_early( wave )
{
	specials = [];
	if ( wave == 2 )
	{
		specials[ 0 ] = "Crab";
		specials[ 1 ] = "Bugger";
	}
	else if ( wave == 3 )
	{
		specials[ 0 ] = "Crab";
		specials[ 1 ] = "Crab";
		specials[ 2 ] = "Heavy";
		specials[ 3 ] = "StopSign";
	}
	else if ( wave == 4 )
	{
		specials[ 0 ] = "Crab";
		specials[ 1 ] = "Crab";
		specials[ 2 ] = "Heavy";
		specials[ 3 ] = "Cannoneer";
		specials[ 4 ] = "Teleporter";
	}
	else if ( wave == 5 )
	{
		specials[ 0 ] = "PirateWraith";
		specials[ 1 ] = "PirateWraith";
		specials[ 2 ] = "PirateWraith";
		specials[ 3 ] = "Heavy";
	}
	else if ( wave == 6 )
	{
		specials[ 0 ] = "Dog";
		specials[ 1 ] = "Dog";
		specials[ 2 ] = "Bugger";
		specials[ 3 ] = "StopSign";
	}
	else if ( wave == 7 )
	{
		specials[ 0 ] = "Dog";
		specials[ 1 ] = "Dog";
		specials[ 2 ] = "Cannoneer";
		specials[ 3 ] = "Teleporter";
		specials[ 4 ] = "Heavy";
	}
	else if ( wave == 8 )
	{
		specials[ 0 ] = "Dog";
		specials[ 1 ] = "Dog";
		specials[ 2 ] = "Dog";
		specials[ 3 ] = "PirateWraith";
		specials[ 4 ] = "Cannoneer";
		specials[ 5 ] = "Heavy";
	}
	return specials;
}

wave_specials_mid( wave )
{
	specials = [];
	if ( wave == 9 || wave == 10 )
	{
		specials[ 0 ] = "Crab";
		specials[ 1 ] = "Bugger";
		specials[ 2 ] = "Bugger";
		specials[ 3 ] = "Teleporter";
	}
	else if ( wave == 11 )
	{
		specials[ 0 ] = "Keggernaut";
		specials[ 1 ] = "Keggernaut";
		specials[ 2 ] = "Bugger";
		specials[ 3 ] = "Bugger";
		specials[ 4 ] = "Dog";
		specials[ 5 ] = "StopSign";
	}
	else if ( wave == 12 )
	{
		specials[ 0 ] = "Crab";
		specials[ 1 ] = "Bugger";
		specials[ 2 ] = "Keggernaut";
		specials[ 3 ] = "Cannoneer";
		specials[ 4 ] = "Teleporter";
		specials[ 5 ] = "Heavy";
	}
	return specials;
}

wave_specials_final( wave )
{
	specials = [];
	if ( wave == 13 )
	{
		specials[ 0 ] = "PirateWraith";
		specials[ 1 ] = "Cannoneer";
		specials[ 2 ] = "Heavy";
	}
	else if ( wave == 14 )
	{
		specials[ 0 ] = "Dog";
		specials[ 1 ] = "Dog";
		specials[ 2 ] = "Keggernaut";
		specials[ 3 ] = "StopSign";
		specials[ 4 ] = "Teleporter";
	}
	else if ( wave == 15 )
	{
		specials[ 0 ] = "Cannoneer";
		specials[ 1 ] = "Cannoneer";
		specials[ 2 ] = "Heavy";
		specials[ 3 ] = "Dog";
		specials[ 4 ] = "Dog";
		specials[ 5 ] = "Teleporter";
	}
	else if ( wave >= 16 )
	{
		specials[ 0 ] = "Crab";
		specials[ 1 ] = "Bugger";
		specials[ 2 ] = "Keggernaut";
		specials[ 3 ] = "Cannoneer";
		specials[ 4 ] = "PirateWraith";
		specials[ 5 ] = "Dog";
		specials[ 6 ] = "Heavy";
	}
	return specials;
}

publish_wave_dvars()
{
	set_dvar( "3442", level.zarena_total_waves );
}
