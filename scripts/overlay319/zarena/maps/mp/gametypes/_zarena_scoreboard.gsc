// Clean-room Zarena overhead 3D scoreboard, advert ring, info cards, and island env triggers.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_scoreboard_world()
{
	if ( isDefined( level.za_sb_ready ) && level.za_sb_ready )
	{
		return;
	}
	level.za_sb_ready = true;
	level.za_total_kills = 0;
	level.za_scoreboard_wave = 0;
	level.za_digit_chains = [];
	level.za_info_cards = [];
	level.za_advert_rings = [];

	collect_digit_chains();
	collect_info_cards();
	init_advert_rings();
	init_pillar_fx_loop();
	init_island_env_triggers();
	update_scoreboard_display( 0, 0 );
	show_info_card( "welcome" );
	za_log( "scoreboard ready digits=" + level.za_digit_chains.size + " rings=" + level.za_advert_rings.size + " cards=" + level.za_info_cards.size );
}

collect_digit_chains()
{
	heads = getEntArray( "digit_0", "script_noteworthy" );
	for ( i = 0; i < heads.size; i++ )
	{
		chain = [];
		cur = heads[ i ];
		guard = 0;
		while ( isDefined( cur ) && guard < 5 )
		{
			chain[ chain.size ] = cur;
			guard = guard + 1;
			if ( !isDefined( cur.target ) || cur.target == "" )
			{
				break;
			}
			cur = getEnt( cur.target, "targetname" );
		}
		rec = spawnStruct();
		rec.planes = chain;
		rec.kind = "kills";
		if ( chain.size <= 2 )
		{
			rec.kind = "round";
		}
		level.za_digit_chains[ level.za_digit_chains.size ] = rec;
	}
}

add_scoreboard_kill()
{
	if ( !isDefined( level.za_total_kills ) )
	{
		level.za_total_kills = 0;
	}
	level.za_total_kills = level.za_total_kills + 1;
	update_scoreboard_display( level.za_total_kills, level.za_scoreboard_wave );
}

set_scoreboard_wave( wave )
{
	level.za_scoreboard_wave = wave;
	update_scoreboard_display( level.za_total_kills, wave );
}

update_scoreboard_display( kills, wave )
{
	if ( !isDefined( level.za_digit_chains ) )
	{
		return;
	}
	// Note: retail number planes carry no mounted *_0..9 swap models or verified tag names,
	// so toggle leading-zero plane visibility cleanly without calling failing tag lookups.
	killDigits = digit_count( kills );
	waveDigits = digit_count( wave );
	for ( i = 0; i < level.za_digit_chains.size; i++ )
	{
		rec = level.za_digit_chains[ i ];
		needed = killDigits;
		if ( rec.kind == "round" )
		{
			needed = waveDigits;
		}
		for ( d = 0; d < rec.planes.size; d++ )
		{
			if ( !isDefined( rec.planes[ d ] ) )
			{
				continue;
			}
			if ( d < needed )
			{
				rec.planes[ d ] show();
			}
			else
			{
				rec.planes[ d ] hide();
			}
		}
	}
}

digit_count( val )
{
	if ( !isDefined( val ) || val < 10 )
	{
		return 1;
	}
	if ( val < 100 )
	{
		return 2;
	}
	if ( val < 1000 )
	{
		return 3;
	}
	return 4;
}

init_advert_rings()
{
	rings = getEntArray( "scoreboard_rotate", "targetname" );
	level.za_advert_rings = rings;
	for ( i = 0; i < rings.size; i++ )
	{
		rings[ i ] thread advert_ring_spin_loop();
	}
}

advert_ring_spin_loop()
{
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		if ( !isDefined( self ) )
		{
			return;
		}
		self rotateYaw( 360, 14.0 );
		wait( 14.0 );
	}
}

collect_info_cards()
{
	names = info_card_names();
	for ( i = 0; i < names.size; i++ )
	{
		ents = getEntArray( names[ i ], "targetname" );
		for ( j = 0; j < ents.size; j++ )
		{
			rec = spawnStruct();
			rec.name = names[ i ];
			rec.ent = ents[ j ];
			ents[ j ] hide();
			level.za_info_cards[ level.za_info_cards.size ] = rec;
		}
	}
}

info_card_names()
{
	names = [];
	base = [];
	base[ 0 ] = "welcome";
	base[ 1 ] = "nextround";
	base[ 2 ] = "wavecomplete";
	base[ 3 ] = "luckyevent";
	base[ 4 ] = "rampage";
	base[ 5 ] = "victory";
	base[ 6 ] = "herecomes";
	base[ 7 ] = "stageattack";
	for ( i = 0; i < base.size; i++ )
	{
		names[ names.size ] = "info_card_" + base[ i ] + "0";
		names[ names.size ] = "info_card_" + base[ i ] + "1";
		names[ names.size ] = "info_card_" + base[ i ] + "2";
	}
	return names;
}

show_info_card( kind )
{
	if ( !isDefined( level.za_info_cards ) )
	{
		return;
	}
	level.za_active_card = kind;
	prefix = "info_card_" + kind;
	for ( i = 0; i < level.za_info_cards.size; i++ )
	{
		rec = level.za_info_cards[ i ];
		if ( !isDefined( rec ) || !isDefined( rec.ent ) )
		{
			continue;
		}
		if ( isSubStr( rec.name, prefix ) )
		{
			rec.ent show();
		}
		else
		{
			rec.ent hide();
		}
	}
}

on_match_state( state )
{
	if ( state == "prematch_intro" || state == "launch_intermission" )
	{
		show_info_card( "welcome" );
	}
	else if ( state == "wave_countdown" || state == "region_transition" )
	{
		show_info_card( "nextround" );
	}
	else if ( state == "wave_active" )
	{
		show_info_card( "rampage" );
	}
	else if ( state == "wave_summary" )
	{
		show_info_card( "wavecomplete" );
	}
	else if ( state == "boss_intro" )
	{
		show_info_card( "herecomes" );
	}
	else if ( state == "boss_active" )
	{
		show_info_card( "stageattack" );
	}
	else if ( state == "victory" )
	{
		show_info_card( "victory" );
	}
}

init_pillar_fx_loop()
{
	if ( !isDefined( level.za_pillars ) || level.za_pillars.size < 1 )
	{
		return;
	}
	level thread pillar_fx_driver();
}

pillar_fx_driver()
{
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( 2.0 );
		state = level.za_match_state;
		if ( state != "launch_intermission" && state != "boss_intro" && state != "boss_active" )
		{
			continue;
		}
		if ( !isDefined( level._effect[ "za_sparks" ] ) )
		{
			continue;
		}
		for ( i = 0; i < level.za_pillars.size; i++ )
		{
			rec = level.za_pillars[ i ];
			if ( isDefined( rec ) && isDefined( rec.ent ) )
			{
				playFX( level._effect[ "za_sparks" ], rec.ent.origin + ( 0, 0, 28 ) );
			}
		}
	}
}

init_island_env_triggers()
{
	if ( za_is_coliseum() )
	{
		return;
	}
	init_quicksand_hazard();
	init_slide_boosts();
	init_airdrop_crates();
}

init_quicksand_hazard()
{
	trigs = getEntArray( "quicksand", "targetname" );
	for ( i = 0; i < trigs.size; i++ )
	{
		trigs[ i ] thread quicksand_watch();
	}
}

quicksand_watch()
{
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( 0.35 );
		players = za_get_alive_players();
		for ( i = 0; i < players.size; i++ )
		{
			if ( players[ i ] isTouching( self ) )
			{
				players[ i ] doDamage( 4, self.origin, self, self, "MOD_TRIGGER_HURT", "none" );
			}
		}
	}
}

init_slide_boosts()
{
	trigs = getEntArray( "slide_triggers", "targetname" );
	for ( i = 0; i < trigs.size; i++ )
	{
		trigs[ i ] thread slide_trigger_watch();
	}
}

slide_trigger_watch()
{
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( isDefined( player ) && isPlayer( player ) )
		{
			if ( isDefined( level._effect[ "za_sparks" ] ) )
			{
				playFX( level._effect[ "za_sparks" ], player.origin );
			}
		}
		wait( 0.5 );
	}
}

init_airdrop_crates()
{
	crates = getEntArray( "airdrop_crate", "targetname" );
	for ( i = 0; i < crates.size; i++ )
	{
		crate = crates[ i ];
		trig = spawn( "trigger_radius", crate.origin, 0, 84, 96 );
		trig thread airdrop_crate_watch( crate );
	}
}

airdrop_crate_watch( crate )
{
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( 0.25 );
		p = find_crate_opener( self.origin );
		if ( !isDefined( p ) )
		{
			continue;
		}
		weps = p getWeaponsListPrimaries();
		for ( w = 0; w < weps.size; w++ )
		{
			p giveMaxAmmo( weps[ w ] );
		}
		maps\mp\gametypes\_zarena::add_points( p, 300 );
		p iprintlnbold( "Supply Drop: Max Ammo +300 pts!" );
		show_info_card( "luckyevent" );
		return;
	}
}

find_crate_opener( origin )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( distanceSquared( p.origin, origin ) <= 7225 && p useButtonPressed() )
		{
			return p;
		}
	}
	return undefined;
}
