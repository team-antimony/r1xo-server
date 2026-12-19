// Clean-room ZM shared utilities & CSV tuning loader for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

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
	return isDefined( level.zm_flags[ name ] ) && level.zm_flags[ name ];
}

zm_flag_wait( name )
{
	level endon( "game_ended" );
	zm_flag_init( name );
	while ( !level.zm_flags[ name ] )
	{
		level waittill( name );
	}
}

init_vars()
{
	level.zm_vars = [];
	zm_set_var( "zombie_health_start", 100 );
	zm_set_var( "zombie_health_increase", 15 );
	zm_set_var( "zombie_health_increase_multiplier", 0.05 );
	zm_set_var( "zombie_spawn_delay", 1.4 );
	zm_set_var( "zombie_new_runner_interval", 10 );
	zm_set_var( "zombie_move_speed_multiplier", 3 );
	zm_set_var( "zombie_max_spawned", 6 );
	zm_set_var( "zombie_max_ai", 24 );
	zm_set_var( "zombie_ai_per_player", 6 );
	zm_set_var( "zombie_score_start", 500 );
	zm_set_var( "zombie_score_kill", 60 );
	zm_set_var( "zombie_score_hit", 10 );
	zm_set_var( "zombie_score_bonus_head", 40 );
	zm_set_var( "zombie_score_bonus_melee", 70 );
	zm_set_var( "zombie_intermission_time", 10.0 );
	zm_set_var( "zombie_powerup_drop_increment", 2000 );
	zm_set_var( "zombie_powerup_drop_max_per_round", 4 );
	zm_set_var( "zombie_powerup_insta_kill_time", 30.0 );
	zm_set_var( "zombie_powerup_point_doubler_time", 30.0 );
	zm_set_var( "zombie_perk_juggernaut_health", 250 );
	zm_set_var( "rebuild_barrier_cap_per_round", 6 );

	// Overlay values from mounted retail mp/zombiemode.csv when present (column 2 = MEDIUM).
	load_csv_vars( "mp/zombiemode.csv", 2 );
	if ( isDefined( level.zm_map_csv ) && level.zm_map_csv != "" )
	{
		load_csv_vars( level.zm_map_csv, 2 );
	}
}

load_csv_vars( tablePath, col )
{
	keys = [];
	keys[ keys.size ] = "zombie_health_start";
	keys[ keys.size ] = "zombie_health_increase";
	keys[ keys.size ] = "zombie_health_increase_multiplier";
	keys[ keys.size ] = "zombie_spawn_delay";
	keys[ keys.size ] = "zombie_new_runner_interval";
	keys[ keys.size ] = "zombie_move_speed_multiplier";
	keys[ keys.size ] = "zombie_max_spawned";
	keys[ keys.size ] = "zombie_max_ai";
	keys[ keys.size ] = "zombie_ai_per_player";
	keys[ keys.size ] = "zombie_intermission_time";
	keys[ keys.size ] = "zombie_powerup_drop_increment";
	keys[ keys.size ] = "zombie_powerup_drop_max_per_round";
	keys[ keys.size ] = "zombie_powerup_insta_kill_time";
	keys[ keys.size ] = "zombie_powerup_point_doubler_time";
	keys[ keys.size ] = "zombie_perk_juggernaut_health";
	keys[ keys.size ] = "rebuild_barrier_cap_per_round";

	for ( i = 0; i < keys.size; i++ )
	{
		raw = tableLookup( tablePath, 0, keys[ i ], col );
		if ( isDefined( raw ) && raw != "" )
		{
			num = castFloat( raw );
			if ( num > 0 )
			{
				level.zm_vars[ keys[ i ] ] = num;
			}
		}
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

zm_get_players()
{
	result = [];
	players = getEntArray( "player", "classname" );
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) && isPlayer( players[ i ] ) )
		{
			result[ result.size ] = players[ i ];
		}
	}
	return result;
}

zm_get_alive_players()
{
	result = [];
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isAlive( p ) && p.sessionstate == "playing" && !( isDefined( p.zm_downed ) && p.zm_downed ) )
		{
			result[ result.size ] = p;
		}
	}
	return result;
}

zm_get_valid_players()
{
	result = [];
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isAlive( p ) && p.sessionstate == "playing" )
		{
			result[ result.size ] = p;
		}
	}
	return result;
}

zm_get_closest_player( origin )
{
	players = zm_get_alive_players();
	if ( players.size == 0 )
	{
		players = zm_get_valid_players();
	}
	best = undefined;
	bestDistSq = 999999999;
	for ( i = 0; i < players.size; i++ )
	{
		d = distanceSquared( origin, players[ i ].origin );
		if ( d < bestDistSq )
		{
			bestDistSq = d;
			best = players[ i ];
		}
	}
	return best;
}

zm_get_closest_struct( origin, list )
{
	best = undefined;
	bestDistSq = 999999999;
	for ( i = 0; i < list.size; i++ )
	{
		if ( !isDefined( list[ i ] ) )
		{
			continue;
		}
		d = distanceSquared( origin, list[ i ].origin );
		if ( d < bestDistSq )
		{
			bestDistSq = d;
			best = list[ i ];
		}
	}
	return best;
}

zm_safe_weapon( weaponName )
{
	if ( !isDefined( weaponName ) || weaponName == "" || weaponName == "none" )
	{
		return false;
	}
	return codol_isWeaponMounted( weaponName ) && codol_isWeaponPublished( weaponName );
}

zm_pick_mounted_weapon( candidates, fallback )
{
	for ( i = 0; i < candidates.size; i++ )
	{
		if ( zm_safe_weapon( candidates[ i ] ) )
		{
			return candidates[ i ];
		}
	}
	if ( isDefined( fallback ) && zm_safe_weapon( fallback ) )
	{
		return fallback;
	}
	return "m9_mp";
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

zm_precache_safe_shader( shaderName )
{
	if ( isDefined( shaderName ) && shaderName != "" )
	{
		precacheShader( shaderName );
	}
}

zm_log( msg )
{
	printConsole( "[ZM] " + msg + "\n" );
}

zm_safe_ground( pos )
{
	trace = bulletTrace( pos + ( 0, 0, 32 ), pos + ( 0, 0, -128 ), false, undefined );
	if ( trace["fraction"] < 1.0 )
	{
		return trace["position"];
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

zm_play_sound_at( origin, alias )
{
	if ( !isDefined( alias ) || alias == "" )
	{
		return;
	}
	snd = spawn( "script_origin", origin );
	if ( isDefined( snd ) )
	{
		snd playSound( alias );
		snd thread delete_after( 4.0 );
	}
}

delete_after( seconds )
{
	wait seconds;
	if ( isDefined( self ) )
	{
		self delete();
	}
}

zm_player_can_afford( cost )
{
	if ( !isDefined( self.score ) )
	{
		return false;
	}
	return self.score >= cost;
}

zm_compute_map_center()
{
	pts = getEntArray( "player_volume", "script_noteworthy" );
	if ( pts.size == 0 )
	{
		pts = common_scripts\utility::getstructarray( "exterior_goal", "targetname" );
		if ( !isDefined( pts ) )
		{
			pts = [];
		}
	}
	if ( pts.size == 0 )
	{
		pts = getEntArray( "info_player_start", "classname" );
	}
	if ( pts.size == 0 )
	{
		return ( 0, 0, 0 );
	}
	minX = pts[ 0 ].origin[ 0 ];
	maxX = minX;
	minY = pts[ 0 ].origin[ 1 ];
	maxY = minY;
	minZ = pts[ 0 ].origin[ 2 ];
	maxZ = minZ;
	for ( i = 1; i < pts.size; i++ )
	{
		o = pts[ i ].origin;
		if ( o[ 0 ] < minX ) minX = o[ 0 ];
		if ( o[ 0 ] > maxX ) maxX = o[ 0 ];
		if ( o[ 1 ] < minY ) minY = o[ 1 ];
		if ( o[ 1 ] > maxY ) maxY = o[ 1 ];
		if ( o[ 2 ] < minZ ) minZ = o[ 2 ];
		if ( o[ 2 ] > maxZ ) maxZ = o[ 2 ];
	}
	return ( ( minX + maxX ) * 0.5, ( minY + maxY ) * 0.5, ( minZ + maxZ ) * 0.5 );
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
