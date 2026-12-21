// Clean-room Zarena 3D scoreboard bone-masking driver, variant-1 info cards, advert ring, and island env.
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
	level.za_sb_config = maps\mp\gametypes\_zarena_hooks::hook_scoreboard_config();
	level.za_digit_chains = [];
	level.za_digit_bones_ok = false;
	level.za_info_cards = [];
	level.za_advert_rings = [];

	collect_digit_chains();
	probe_digit_bone_support();
	raise_billboard_ads();
	collect_info_cards();
	init_advert_rings();
	init_pillar_fx_loop();
	init_island_env_triggers();
	update_scoreboard_display( 0, 0 );
	show_info_card( "welcome" );
	za_log( "scoreboard ready digits=" + level.za_digit_chains.size + " bone_swap=" + level.za_digit_bones_ok + " rings=" + level.za_advert_rings.size + " cards=" + level.za_info_cards.size );
}

collect_digit_chains()
{
	if ( za_is_coliseum() )
	{
		collect_coliseum_digit_chains();
		return;
	}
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

collect_coliseum_digit_chains()
{
	model = "zcol_score_board_numbers";
	if ( !za_safe_model( model ) )
	{
		return;
	}
	precacheModel( model );
	// Addon entities live in zarena_addon_za_coliseum.mapents:3022-3112; reuse or spawn.
	level.za_digit_chains[ level.za_digit_chains.size ] = build_coliseum_face( model, ( -206.2, -44, 965 ), ( 0, 84, 0 ), 270, "kills" );
	level.za_digit_chains[ level.za_digit_chains.size ] = build_coliseum_face( model, ( 206.2, 44, 965 ), ( 0, -84, 0 ), 90, "kills" );
	level.za_digit_chains[ level.za_digit_chains.size ] = build_coliseum_face( model, ( 44, -206.2, 965 ), ( -84, 0, 0 ), 0, "round" );
	level.za_digit_chains[ level.za_digit_chains.size ] = build_coliseum_face( model, ( -44, 206.2, 965 ), ( 84, 0, 0 ), 180, "round" );
}

build_coliseum_face( model, origin, step, yaw, kind )
{
	rec = spawnStruct();
	rec.planes = [];
	rec.kind = kind;
	angles = ( 0, yaw, 15 );
	for ( d = 0; d < 3; d++ )
	{
		pos = origin + step * d;
		ent = spawn( "script_model", pos );
		if ( isDefined( ent ) )
		{
			ent.angles = angles;
			ent setModel( model );
			ent notSolid();
			rec.planes[ d ] = ent;
		}
	}
	return rec;
}

probe_digit_bone_support()
{
	if ( !level.za_sb_config.digits_enabled || level.za_digit_chains.size <= 0 )
	{
		level.za_digit_bones_ok = false;
		return;
	}
	sample = level.za_digit_chains[ 0 ].planes[ 0 ];
	if ( !isDefined( sample ) )
	{
		level.za_digit_bones_ok = false;
		return;
	}
	for ( d = 0; d <= 9; d++ )
	{
		if ( !za_has_part( sample, "zcol_bone_number_" + d ) )
		{
			level.za_digit_bones_ok = false;
			return;
		}
	}
	level.za_digit_bones_ok = true;
}

set_plane_digit( ent, digit )
{
	if ( !isDefined( ent ) )
	{
		return;
	}
	if ( !isDefined( ent.za_digit ) )
	{
		ent showAllParts();
		for ( d = 0; d <= 9; d++ )
		{
			if ( d != digit )
			{
				ent hidePart( "zcol_bone_number_" + d );
			}
		}
		ent.za_digit = digit;
		return;
	}
	if ( ent.za_digit != digit )
	{
		ent hidePart( "zcol_bone_number_" + ent.za_digit );
		ent showPart( "zcol_bone_number_" + digit );
		ent.za_digit = digit;
	}
}

raise_billboard_ads()
{
	ads = getEntArray( "billboard_ad", "targetname" );
	targetZ = 651;
	if ( isDefined( level.za_sb_config ) && isDefined( level.za_sb_config.billboard_z ) )
	{
		targetZ = level.za_sb_config.billboard_z;
	}
	for ( i = 0; i < ads.size; i++ )
	{
		ads[ i ] notSolid();
		if ( za_is_coliseum() )
		{
			ads[ i ].origin = ( ads[ i ].origin[ 0 ], ads[ i ].origin[ 1 ], targetZ );
		}
		ads[ i ] show();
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
	for ( i = 0; i < level.za_digit_chains.size; i++ )
	{
		rec = level.za_digit_chains[ i ];
		val = kills;
		if ( rec.kind == "round" )
		{
			val = wave;
		}
		update_digit_chain( rec, int( val ) );
	}
}

update_digit_chain( rec, val )
{
	if ( val < 0 )
	{
		val = 0;
	}
	needed = digit_count( val );
	rem = val;
	for ( d = 0; d < rec.planes.size; d++ )
	{
		ent = rec.planes[ d ];
		if ( !isDefined( ent ) )
		{
			continue;
		}
		if ( d >= needed )
		{
			ent hide();
			continue;
		}
		ent show();
		if ( isDefined( level.za_digit_bones_ok ) && level.za_digit_bones_ok )
		{
			digit = rem % 10;
			rem = int( rem / 10 );
			set_plane_digit( ent, digit );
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
	period = 240.0;
	if ( isDefined( level.za_sb_config ) && isDefined( level.za_sb_config.ring_period ) )
	{
		period = level.za_sb_config.ring_period;
	}
	for ( i = 0; i < rings.size; i++ )
	{
		rings[ i ] thread advert_ring_spin_loop( period );
	}
}

advert_ring_spin_loop( period )
{
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		if ( !isDefined( self ) )
		{
			return;
		}
		self rotateYaw( 360, period );
		wait( period );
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
			rec.is_variant1 = is_variant_one( names[ i ] );
			ents[ j ] hide();
			level.za_info_cards[ level.za_info_cards.size ] = rec;
		}
	}
}

is_variant_one( name )
{
	len = name.size;
	if ( len <= 0 )
	{
		return false;
	}
	return getSubStr( name, len - 1, len ) == "1";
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
	target = "info_card_" + kind + "1";
	for ( i = 0; i < level.za_info_cards.size; i++ )
	{
		rec = level.za_info_cards[ i ];
		if ( !isDefined( rec ) || !isDefined( rec.ent ) )
		{
			continue;
		}
		// Variant-1-only rule: showing variant 2 simultaneously duplicates geometry and z-fights.
		if ( rec.is_variant1 && rec.name == target )
		{
			if ( za_is_coliseum() )
			{
				rec.ent moveTo( ( 0, 0, 906 ), 0.35 );
			}
			rec.ent show();
		}
		else
		{
			if ( za_is_coliseum() )
			{
				rec.ent moveTo( ( 0, 0, 1242 ), 0.25 );
			}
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
				players[ i ] doDamage( 4, self.origin, self, self, 0, "MOD_TRIGGER_HURT" );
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
		if ( isDefined( player ) && isPlayer( player ) && isDefined( level._effect[ "za_sparks" ] ) )
		{
			playFX( level._effect[ "za_sparks" ], player.origin );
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
		if ( isDefined( self ) )
		{
			self delete();
		}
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
