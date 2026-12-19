// Clean-room Zarena shared utilities & 3.19 HUD/wire helpers for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

za_log( msg )
{
	printConsole( "[ZARENA] " + msg + "\n" );
}

za_get_players()
{
	out = [];
	players = getEntArray( "player", "classname" );
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) && isPlayer( players[ i ] ) )
		{
			out[ out.size ] = players[ i ];
		}
	}
	return out;
}

za_get_alive_players()
{
	out = [];
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isAlive( p ) && p.sessionstate == "playing" && !( isDefined( p.za_downed ) && p.za_downed ) )
		{
			out[ out.size ] = p;
		}
	}
	return out;
}

za_get_closest_player( origin )
{
	players = za_get_alive_players();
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

za_safe_weapon( weaponName )
{
	if ( !isDefined( weaponName ) || weaponName == "" || weaponName == "none" )
	{
		return false;
	}
	return codol_isWeaponMounted( weaponName ) && codol_isWeaponPublished( weaponName );
}

za_remove_item( list, item )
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

za_compute_map_center()
{
	corners = getEntArray( "minimap_corner", "targetname" );
	if ( corners.size >= 2 )
	{
		a = corners[ 0 ].origin;
		b = corners[ 1 ].origin;
		return ( ( a[ 0 ] + b[ 0 ] ) * 0.5, ( a[ 1 ] + b[ 1 ] ) * 0.5, ( a[ 2 ] + b[ 2 ] ) * 0.5 );
	}
	starts = getEntArray( "info_player_start", "classname" );
	if ( starts.size > 0 )
	{
		return starts[ 0 ].origin;
	}
	return ( -5000, -128, 128 );
}

za_set_hud_dvars( nextWaveMs, currentWave, totalWaves, skillHint, enemiesLeft )
{
	setDvar( "3440", "" + nextWaveMs );
	setDvar( "3441", "" + currentWave );
	setDvar( "3442", "" + totalWaves );
	setDvar( "3443", "" + skillHint );
	setDvar( "3444", "" + enemiesLeft );
}

za_set_hint( trig, text )
{
	if ( isDefined( trig ) && isDefined( text ) )
	{
		trig setHintString( text );
		trig setCursorHint( "HINT_NOICON" );
	}
}
