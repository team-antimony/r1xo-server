// Clean-room Zarena 17-wave campaign tables, regions, and wave HUD dvar sync.
// SPDX-License-Identifier: AGPL-3.0-or-later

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

total_waves( difficulty )
{
	return 17;
}

table( difficulty )
{
	return wave_totals();
}

wave_totals()
{
	totals = [];
	totals[ 0 ] = 15;
	totals[ 1 ] = 20;
	totals[ 2 ] = 25;
	totals[ 3 ] = 30;
	totals[ 4 ] = 25;
	totals[ 5 ] = 30;
	totals[ 6 ] = 35;
	totals[ 7 ] = 40;
	totals[ 8 ] = 35;
	totals[ 9 ] = 40;
	totals[ 10 ] = 40;
	totals[ 11 ] = 45;
	totals[ 12 ] = 35;
	totals[ 13 ] = 40;
	totals[ 14 ] = 45;
	totals[ 15 ] = 50;
	totals[ 16 ] = 55;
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
	if ( wave < 1 || wave > totals.size )
	{
		return totals[ totals.size - 1 ];
	}
	return totals[ wave - 1 ];
}

wave_health_total( difficulty, wave )
{
	healths = wave_healths();
	if ( wave < 1 || wave > healths.size )
	{
		return healths[ healths.size - 1 ];
	}
	return healths[ wave - 1 ];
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
	if ( wave == 1 )
	{
		return 6;
	}
	return 15;
}

region_for_wave( wave )
{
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
	if ( getDvar( "mapname" ) == "za_coliseum" )
	{
		return maps\mp\gametypes\_zarena_coliseum::coliseum_wave_specials( wave );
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
		// First warp wave (beach -> jungle): pirate wraiths lead the assault.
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
