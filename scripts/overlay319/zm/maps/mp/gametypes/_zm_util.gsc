// Clean-room ZM shared utilities, flags, tuning, and player helpers.
// SPDX-License-Identifier: AGPL-3.0-or-later

zm_log( msg )
{
	printConsole( "CoDOL zm: " + msg + "\n" );
}

init_flags()
{
	if ( !isDefined( level.zm_flags ) )
	{
		level.zm_flags = [];
	}
}

zm_flag_init( name )
{
	init_flags();
	if ( !isDefined( level.zm_flags[ name ] ) )
	{
		level.zm_flags[ name ] = false;
	}
}

zm_flag_set( name )
{
	init_flags();
	level.zm_flags[ name ] = true;
	level notify( name );
}

zm_flag_clear( name )
{
	init_flags();
	level.zm_flags[ name ] = false;
}

zm_flag( name )
{
	init_flags();
	if ( !isDefined( level.zm_flags[ name ] ) )
	{
		return false;
	}
	return level.zm_flags[ name ];
}

zm_flag_wait( name )
{
	level endon( "game_ended" );
	zm_flag_init( name );
	for ( ;; )
	{
		if ( level.zm_flags[ name ] )
		{
			return;
		}
		level waittill( name );
	}
}

zm_set_var( key, value )
{
	if ( !isDefined( level.zm_vars ) )
	{
		level.zm_vars = [];
	}
	level.zm_vars[ key ] = value;
}

zm_get_var( key, fallback )
{
	if ( isDefined( level.zm_vars ) && isDefined( level.zm_vars[ key ] ) )
	{
		return level.zm_vars[ key ];
	}
	if ( isDefined( fallback ) )
	{
		return fallback;
	}
	return 0;
}

zm_difficulty_column()
{
	diff = 0;
	if ( isDefined( level.zm_difficulty ) )
	{
		diff = level.zm_difficulty;
	}
	else
	{
		diff = getDvarInt( "g_difficulty", 0 );
	}
	if ( diff < 0 )
	{
		diff = 0;
	}
	if ( diff > 3 )
	{
		diff = 3;
	}
	return diff + 1;
}

zm_table_int( table, key, fallback )
{
	if ( !isDefined( fallback ) )
	{
		fallback = key;
		key = table;
		table = "mp/zombiemode.csv";
	}
	col = zm_difficulty_column();
	raw = tableLookup( table, 0, key, col );
	if ( !isDefined( raw ) || raw == "" )
	{
		if ( col != 1 )
		{
			raw = tableLookup( table, 0, key, 1 );
		}
	}
	if ( isDefined( raw ) && raw != "" )
	{
		return int( raw );
	}
	return fallback;
}

zm_table_float( table, key, fallback )
{
	if ( !isDefined( fallback ) )
	{
		fallback = key;
		key = table;
		table = "mp/zombiemode.csv";
	}
	col = zm_difficulty_column();
	raw = tableLookup( table, 0, key, col );
	if ( !isDefined( raw ) || raw == "" )
	{
		if ( col != 1 )
		{
			raw = tableLookup( table, 0, key, 1 );
		}
	}
	if ( isDefined( raw ) && raw != "" )
	{
		return castFloat( raw );
	}
	return fallback;
}

zm_health_table()
{
	mapname = getDvar( "mapname" );
	if ( mapname == "zm_asylum_sh" )
	{
		return "mp/zombiemode_asylum.csv";
	}
	if ( mapname == "zm_sumpf_sh" )
	{
		return "mp/zombiemode_sumpf.csv";
	}
	if ( mapname == "zm_factory_sh" )
	{
		return "mp/zombiemode_factory.csv";
	}
	return "mp/zombiemode.csv";
}

zm_table_health_int( key, fallback )
{
	col = zm_difficulty_column();
	raw = tableLookup( zm_health_table(), 0, key, col );
	if ( ( !isDefined( raw ) || raw == "" ) && col != 1 )
	{
		raw = tableLookup( zm_health_table(), 0, key, 1 );
	}
	if ( isDefined( raw ) && raw != "" )
	{
		return int( raw );
	}
	return zm_table_int( "mp/zombiemode.csv", key, fallback );
}

zm_table_health_float( key, fallback )
{
	col = zm_difficulty_column();
	raw = tableLookup( zm_health_table(), 0, key, col );
	if ( ( !isDefined( raw ) || raw == "" ) && col != 1 )
	{
		raw = tableLookup( zm_health_table(), 0, key, 1 );
	}
	if ( isDefined( raw ) && raw != "" )
	{
		return castFloat( raw );
	}
	return zm_table_float( "mp/zombiemode.csv", key, fallback );
}

init_vars()
{
	level.zm_vars = [];

	zm_set_var( "zombie_health_start", zm_table_health_int( "zombie_health_start", 150 ) );
	zm_set_var( "zombie_health_increase", zm_table_health_int( "zombie_health_increase", 100 ) );
	zm_set_var( "zombie_health_increase_multiplier", zm_table_health_float( "zombie_health_increase_multiplier", 0.1 ) );
	zm_set_var( "zombie_spawn_delay", zm_table_health_float( "zombie_spawn_delay", 1.4 ) );
	zm_set_var( "zombie_max_ai", zm_table_health_int( "zombie_max_ai", 30 ) );
	zm_set_var( "zombie_ai_per_player", zm_table_health_int( "zombie_ai_per_player", 6 ) );
	zm_set_var( "zombie_move_speed_multiplier", zm_table_int( "zombie_move_speed_multiplier", 8 ) );
	zm_set_var( "zombie_between_round_time", zm_table_int( "zombie_between_round_time", 10 ) );
	zm_set_var( "zombie_intermission_time", zm_table_int( "zombie_intermission_time", 1 ) );
	zm_set_var( "rebuild_barrier_cap_per_round", 500 );
	zm_set_var( "zombie_powerup_drop_increment", 2000 );
	zm_set_var( "zombie_powerup_drop_max_per_round", 4 );
	zm_set_var( "zombie_powerup_insta_kill_time", 30.0 );
	zm_set_var( "zombie_powerup_point_doubler_time", 30.0 );
	zm_set_var( "zombie_perk_juggernaut_health", zm_table_int( "zombie_perk_juggernaut_health", 160 ) );
	zm_set_var( "player_starting_health", zm_table_int( "player_starting_health", 100 ) );
	zm_set_var( "player_health_regen_delay", zm_table_int( "player_health_regen_delay", 4500 ) );
	zm_set_var( "zombie_point_scalar", 1 );
	zm_set_var( "zombie_score_start_1p", zm_table_int( "zombie_score_start_1p", 500 ) );
	zm_set_var( "zombie_score_kill_1player", zm_table_int( "zombie_score_kill_1player", 80 ) );
	zm_set_var( "zombie_score_kill_2player", zm_table_int( "zombie_score_kill_2player", 80 ) );
	zm_set_var( "zombie_score_kill_3player", zm_table_int( "zombie_score_kill_3player", 80 ) );
	zm_set_var( "zombie_score_kill_4player", zm_table_int( "zombie_score_kill_4player", 80 ) );
	zm_set_var( "zombie_score_damage_normal", zm_table_int( "zombie_score_damage_normal", 10 ) );
	zm_set_var( "zombie_score_bonus_head", zm_table_int( "zombie_score_bonus_head", 50 ) );
	zm_set_var( "zombie_score_bonus_neck", 20 );
	zm_set_var( "zombie_score_bonus_torso", 10 );
	zm_set_var( "zombie_score_bonus_burn", 10 );
	zm_set_var( "zombie_score_bonus_melee", zm_table_int( "zombie_score_bonus_melee", 80 ) );
	zm_set_var( "battery_multiplier", zm_table_health_float( "battery_multiplier", 1.0 ) );
	if ( zm_get_var( "battery_multiplier", 1 ) < 0.001 )
	{
		zm_set_var( "battery_multiplier", 1.0 );
	}
	zm_set_var( "zombie_bleedout_time", 40 );
	zm_set_var( "zombie_revive_time", 3 );
	zm_set_var( "zombie_revive_trigger_radius", 75 );
	zm_set_var( "zombie_token_limit", 99 );
	zm_set_var( "starting_lives", 1 );
	zm_set_var( "below_world_check", -1000 );
	zm_set_var( "game_start_delay", 0 );
}

zm_battery_unit()
{
	unit = int( 1000 * zm_get_var( "battery_multiplier", 1 ) );
	if ( unit < 1 )
	{
		unit = 1000;
	}
	return unit;
}

zm_battery_capacity()
{
	return 5 * zm_battery_unit();
}

zm_get_players()
{
	all = getPlayers();
	out = [];
	if ( !isDefined( all ) )
	{
		return out;
	}
	for ( i = 0; i < all.size; i++ )
	{
		if ( isDefined( all[ i ] ) && isPlayer( all[ i ] ) )
		{
			out[ out.size ] = all[ i ];
		}
	}
	return out;
}

zm_player_valid( player )
{
	if ( !isDefined( player ) || !isPlayer( player ) )
	{
		return false;
	}
	if ( !isAlive( player ) )
	{
		return false;
	}
	if ( isDefined( player.laststand ) && player.laststand )
	{
		return false;
	}
	if ( isDefined( player.zm_escaped ) && player.zm_escaped )
	{
		return false;
	}
	if ( isDefined( player.zm_pending_join ) && player.zm_pending_join )
	{
		return false;
	}
	return true;
}

zm_get_valid_players()
{
	out = [];
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( zm_player_valid( players[ i ] ) )
		{
			out[ out.size ] = players[ i ];
		}
	}
	return out;
}

zm_get_alive_players()
{
	return zm_get_valid_players();
}

zm_get_closest_player( origin )
{
	players = zm_get_valid_players();
	best = undefined;
	bestDist = 999999999;
	for ( i = 0; i < players.size; i++ )
	{
		d = distanceSquared( origin, players[ i ].origin );
		if ( d < bestDist )
		{
			bestDist = d;
			best = players[ i ];
		}
	}
	return best;
}

zm_get_closest_struct( origin, list )
{
	best = undefined;
	bestDist = 999999999;
	for ( i = 0; i < list.size; i++ )
	{
		if ( !isDefined( list[ i ] ) )
		{
			continue;
		}
		d = distanceSquared( origin, list[ i ].origin );
		if ( d < bestDist )
		{
			bestDist = d;
			best = list[ i ];
		}
	}
	return best;
}

zm_safe_ground( pos )
{
	trace = bulletTrace( pos + ( 0, 0, 32 ), pos - ( 0, 0, 256 ), false, undefined );
	if ( trace[ "fraction" ] < 1 )
	{
		return trace[ "position" ];
	}
	return pos;
}

zm_set_hint( trig, text )
{
	if ( isDefined( trig ) && isDefined( text ) )
	{
		trig setHintString( text );
		trig setCursorHint( "HINT_NOICON" );
	}
}

zm_safe_weapon( weaponName )
{
	if ( !isDefined( weaponName ) || weaponName == "" || weaponName == "none" )
	{
		return false;
	}
	return codol_isWeaponMounted( weaponName ) && codol_isWeaponPublished( weaponName );
}

zm_precache_safe_model( modelName )
{
	if ( isDefined( modelName ) && modelName != "" && codol_isModelMounted( modelName ) )
	{
		precacheModel( modelName );
		return true;
	}
	return false;
}

zm_precache_safe_weapon( weaponName )
{
	if ( zm_safe_weapon( weaponName ) )
	{
		precacheItem( weaponName );
		return true;
	}
	return false;
}

zm_load_array_remove( list, item )
{
	out = [];
	for ( i = 0; i < list.size; i++ )
	{
		if ( isDefined( list[ i ] ) && list[ i ] != item )
		{
			out[ out.size ] = list[ i ];
		}
	}
	return out;
}

zm_array_contains( list, item )
{
	for ( i = 0; i < list.size; i++ )
	{
		if ( isDefined( list[ i ] ) && list[ i ] == item )
		{
			return true;
		}
	}
	return false;
}

zm_compute_map_center()
{
	names = [];
	names[ 0 ] = "mp_tdm_spawn_allies_start";
	names[ 1 ] = "mp_tdm_spawn_axis_start";
	names[ 2 ] = "mp_dm_spawn";
	names[ 3 ] = "mp_tdm_spawn";
	names[ 4 ] = "mp_global_intermission";
	names[ 5 ] = "info_player_start";

	mins = undefined;
	maxs = undefined;
	for ( i = 0; i < names.size; i++ )
	{
		points = getEntArray( names[ i ], "classname" );
		for ( j = 0; j < points.size; j++ )
		{
			o = points[ j ].origin;
			if ( !isDefined( mins ) )
			{
				mins = o;
				maxs = o;
			}
			mins = ( min( mins[ 0 ], o[ 0 ] ), min( mins[ 1 ], o[ 1 ] ), min( mins[ 2 ], o[ 2 ] ) );
			maxs = ( max( maxs[ 0 ], o[ 0 ] ), max( maxs[ 1 ], o[ 1 ] ), max( maxs[ 2 ], o[ 2 ] ) );
		}
	}
	if ( !isDefined( mins ) )
	{
		return ( 0, 0, 0 );
	}
	return ( ( mins[ 0 ] + maxs[ 0 ] ) / 2, ( mins[ 1 ] + maxs[ 1 ] ) / 2, ( mins[ 2 ] + maxs[ 2 ] ) / 2 );
}

zm_apply_map_center()
{
	level.mapCenter = zm_compute_map_center();
	setMapCenter( level.mapCenter );
	zm_log( "map centre " + level.mapCenter );
}
