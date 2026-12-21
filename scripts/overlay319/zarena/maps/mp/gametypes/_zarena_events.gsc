// Clean-room Zarena economy, gambler, treasure chests, and cannon capture events.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_events()
{
	init_gambler();
	init_chests();
	init_cannons();
}

init_gambler()
{
	trigs = getEntArray( "gambler_trigger", "targetname" );
	for ( i = 0; i < trigs.size; i++ )
	{
		trigs[ i ] thread gambler_think();
	}
}

gambler_think()
{
	level endon( "zarena_end_game" );
	cost = 1000;
	za_set_hint( self, "Hold Use to spin Gambler (Cost: " + cost + ")" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) )
		{
			continue;
		}
		if ( !isDefined( player.za_points ) || player.za_points < cost )
		{
			player iprintln( "Need " + cost + " points for Gambler." );
			wait 0.4;
			continue;
		}
		player.za_points = player.za_points - cost;
		maps\mp\gametypes\_zarena_scoreboard::show_info_card( "luckyevent" );
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_gambler_chosen" );
		roll = randomInt( 3 );
		if ( roll == 0 )
		{
			player.za_points = player.za_points + 1500;
			player iprintlnbold( "Gambler: +1500 bonus points!" );
		}
		else if ( roll == 1 )
		{
			player.health = player.maxhealth;
			player iprintlnbold( "Gambler: Full health restored!" );
		}
		else
		{
			weps = player getWeaponsListPrimaries();
			for ( w = 0; w < weps.size; w++ )
			{
				player giveMaxAmmo( weps[ w ] );
			}
			player iprintlnbold( "Gambler: Max Ammo!" );
		}
		wait 1.5;
	}
}

init_chests()
{
	chests = getEntArray( "treasure_chest_trigger", "script_noteworthy" );
	for ( i = 0; i < chests.size; i++ )
	{
		chests[ i ] thread chest_think( i );
	}
}

chest_think( chestIdx )
{
	level endon( "zarena_end_game" );
	cost = 1200;
	za_set_hint( self, "Hold Use to open Treasure Chest (Cost: " + cost + ")" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) )
		{
			continue;
		}
		if ( !isDefined( player.za_points ) || player.za_points < cost )
		{
			player iprintln( "Need " + cost + " points for Chest." );
			wait 0.4;
			continue;
		}
		wave = level.zarena_current_wave + 1;
		if ( !codol_zarenaGoldChestStatus( wave, chestIdx, 0 ) )
		{
			wait 0.5;
			continue;
		}
		player.za_points = player.za_points - cost;
		if ( codol_zarenaGoldChestOutcome( wave, chestIdx, 1 ) )
		{
			player.za_points = player.za_points + 500;
			weps = player getWeaponsListPrimaries();
			for ( w = 0; w < weps.size; w++ )
			{
				player giveMaxAmmo( weps[ w ] );
			}
			player iprintlnbold( "Chest opened! Ammo refilled +500 pts" );
		}
		wait 2.0;
	}
}

init_cannons()
{
	flags = getEntArray( "cannon_flag", "targetname" );
	for ( i = 0; i < flags.size; i++ )
	{
		flags[ i ] thread cannon_flag_think();
	}
}

cannon_flag_think()
{
	level endon( "zarena_end_game" );
	side = "cannon";
	if ( isDefined( self.script_noteworthy ) )
	{
		side = self.script_noteworthy;
	}
	progress = 0;
	for ( ;; )
	{
		wait 0.5;
		players = za_get_alive_players();
		inside = false;
		for ( i = 0; i < players.size; i++ )
		{
			if ( players[ i ] isTouching( self ) )
			{
				inside = true;
				break;
			}
		}
		if ( !inside )
		{
			continue;
		}
		progress = progress + 1;
		if ( progress >= 10 )
		{
			maps\mp\gametypes\_zarena_hud::announce( "za_m1_fort_capture" );
			za_log( "Cannon objective captured: " + side );
			for ( i = 0; i < players.size; i++ )
			{
				players[ i ] iprintlnbold( "Cannon captured: " + side );
				players[ i ].za_points = players[ i ].za_points + 400;
			}
			return;
		}
	}
}
