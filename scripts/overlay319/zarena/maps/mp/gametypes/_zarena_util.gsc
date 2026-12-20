// Clean-room Zarena utilities, player helpers, region coordinates, and dvar push.
// SPDX-License-Identifier: AGPL-3.0-or-later

za_log( msg )
{
	printConsole( "CoDOL zarena: " + msg + "\n" );
}

za_get_players()
{
	players = getPlayers();
	out = [];
	if ( !isDefined( players ) )
	{
		return out;
	}
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) && isPlayer( players[ i ] ) )
		{
			out[ out.size ] = players[ i ];
		}
	}
	return out;
}

za_player_valid( player )
{
	if ( !isDefined( player ) || !isPlayer( player ) )
	{
		return false;
	}
	if ( !isAlive( player ) )
	{
		return false;
	}
	if ( isDefined( player.za_downed ) && player.za_downed )
	{
		return false;
	}
	if ( isDefined( player.laststand ) && player.laststand )
	{
		return false;
	}
	if ( isDefined( player.zm_bled_out ) && player.zm_bled_out )
	{
		return false;
	}
	return true;
}

za_get_alive_players()
{
	players = za_get_players();
	out = [];
	for ( i = 0; i < players.size; i++ )
	{
		if ( za_player_valid( players[ i ] ) )
		{
			out[ out.size ] = players[ i ];
		}
	}
	return out;
}

za_get_closest_player( origin )
{
	players = za_get_alive_players();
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

za_safe_weapon( weaponName )
{
	if ( !isDefined( weaponName ) || weaponName == "" || weaponName == "none" )
	{
		return false;
	}
	if ( !codol_isWeaponMounted( weaponName ) )
	{
		return false;
	}
	return true;
}

za_remove_item( list, item )
{
	out = [];
	if ( !isDefined( list ) )
	{
		return out;
	}
	for ( i = 0; i < list.size; i++ )
	{
		if ( list[ i ] != item )
		{
			out[ out.size ] = list[ i ];
		}
	}
	return out;
}

za_safe_ground( pos )
{
	top = pos + ( 0, 0, 160 );
	bottom = pos - ( 0, 0, 320 );
	trace = bulletTrace( top, bottom, false, undefined );
	if ( isDefined( trace ) && trace[ "fraction" ] < 1 && trace[ "normal" ][ 2 ] >= 0.5 )
	{
		return trace[ "position" ] + ( 0, 0, 8 );
	}
	return pos;
}

za_is_coliseum()
{
	return getDvar( "mapname" ) == "za_coliseum";
}

za_coliseum_start_positions()
{
	points = [];
	points[ 0 ] = ( -68, 20, 268 );
	points[ 1 ] = ( 20, 68, 268 );
	points[ 2 ] = ( 68, -20, 268 );
	points[ 3 ] = ( -20, -68, 268 );
	return points;
}

za_coliseum_start_angles()
{
	angles = [];
	angles[ 0 ] = ( 0, 180, 0 );
	angles[ 1 ] = ( 0, 90, 0 );
	angles[ 2 ] = ( 0, 0, 0 );
	angles[ 3 ] = ( 0, 270, 0 );
	return angles;
}

za_region_starts( region )
{
	if ( za_is_coliseum() )
	{
		return za_coliseum_start_positions();
	}
	points = [];
	if ( region == "jungle" )
	{
		points[ 0 ] = ( -6880, -176, 309.2 );
		points[ 1 ] = ( -6880, -96, 304 );
		points[ 2 ] = ( -6880, -16, 304 );
		points[ 3 ] = ( -6880, 64, 310 );
	}
	else if ( region == "cavern" )
	{
		points[ 0 ] = ( -4224, 344, 533.4 );
		points[ 1 ] = ( -4208, 456, 530.8 );
		points[ 2 ] = ( -4480, 376, 524 );
		points[ 3 ] = ( -4512, 536, 519.3 );
	}
	else if ( region == "fortress" )
	{
		points[ 0 ] = ( -2068.2, 323.8, 631.7 );
		points[ 1 ] = ( -2167.6, 200.4, 623.8 );
		points[ 2 ] = ( -2131.7, 288.3, 620 );
		points[ 3 ] = ( -1963.8, 252.2, 628 );
	}
	else
	{
		points[ 0 ] = ( -9192, -408, 184 );
		points[ 1 ] = ( -8668.9, 29.9, 148 );
		points[ 2 ] = ( -8584.1, -130.3, 156 );
		points[ 3 ] = ( -8920, -900, 148 );
	}
	return points;
}

za_compute_map_center()
{
	if ( za_is_coliseum() )
	{
		return ( 0, 0, 220 );
	}
	regions = [];
	regions[ 0 ] = "beach";
	regions[ 1 ] = "jungle";
	regions[ 2 ] = "cavern";
	regions[ 3 ] = "fortress";
	mins = undefined;
	maxs = undefined;
	for ( r = 0; r < regions.size; r++ )
	{
		points = za_region_starts( regions[ r ] );
		for ( j = 0; j < points.size; j++ )
		{
			o = points[ j ];
			if ( !isDefined( mins ) )
			{
				mins = o;
				maxs = o;
			}
			mins = ( min( mins[ 0 ], o[ 0 ] ), min( mins[ 1 ], o[ 1 ] ), min( mins[ 2 ], o[ 2 ] ) );
			maxs = ( max( maxs[ 0 ], o[ 0 ] ), max( maxs[ 1 ], o[ 1 ] ), max( maxs[ 2 ], o[ 2 ] ) );
		}
	}
	return ( ( mins[ 0 ] + maxs[ 0 ] ) / 2, ( mins[ 1 ] + maxs[ 1 ] ) / 2, ( mins[ 2 ] + maxs[ 2 ] ) / 2 );
}

za_apply_map_center()
{
	level.mapCenter = za_compute_map_center();
	setMapCenter( level.mapCenter );
	za_log( "map centre " + level.mapCenter );
}

za_set_hud_dvars( nextWaveMs, currentWave, totalWaves, skillHint, enemiesLeft )
{
	maps\mp\gametypes\_zarena_waves::set_dvar( "3440", nextWaveMs );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3441", currentWave );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3442", totalWaves );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3443", skillHint );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", enemiesLeft );
}

za_set_hint( trig, text )
{
	if ( !isDefined( trig ) )
	{
		return;
	}
	trig setCursorHint( "HINT_NOICON" );
	trig setHintString( text );
}

show_hitmarker( isKill, headshot )
{
	if ( !isDefined( self ) || !isPlayer( self ) )
	{
		return;
	}
	if ( !isDefined( self.za_hitmarker ) )
	{
		hud = newClientHudElem( self );
		hud.alignX = "center";
		hud.alignY = "middle";
		hud.horzAlign = "center";
		hud.vertAlign = "middle";
		hud.x = -12;
		hud.y = -12;
		hud.alpha = 0;
		hud.archived = true;
		hud.foreground = true;
		hud.hidewheninmenu = true;
		hud setShader( "damage_feedback", 24, 48 );
		self.za_hitmarker = hud;
	}
	shader = "damage_feedback";
	if ( isKill )
	{
		shader = "kill_feedback";
	}
	if ( isDefined( headshot ) && headshot )
	{
		shader = shader + "_headshot";
	}
	self.za_hitmarker setShader( shader, 24, 48 );
	self.za_hitmarker.alpha = 1.0;
	self.za_hitmarker fadeOverTime( 1.0 );
	self.za_hitmarker.alpha = 0;
	if ( isDefined( headshot ) && headshot )
	{
		if ( isKill )
		{
			self playLocalSound( "mp_headshot" );
		}
		else
		{
			self playLocalSound( "MP_hit_alert" );
		}
	}
	else if ( isKill )
	{
		self playLocalSound( "mp_hit_kill" );
	}
	else
	{
		self playLocalSound( "MP_hit_alert" );
	}
	if ( isKill )
	{
		self za_score_popup( 100 );
	}
}

za_score_popup( amount )
{
	if ( !isDefined( self ) || !isPlayer( self ) || !isDefined( amount ) || amount <= 0 )
	{
		return;
	}
	if ( !isDefined( self.za_score_popups ) )
	{
		self.za_score_popups = [];
		self.za_score_popup_idx = 0;
	}
	idx = self.za_score_popup_idx % 5;
	self.za_score_popup_idx = self.za_score_popup_idx + 1;
	if ( !isDefined( self.za_score_popups[ idx ] ) )
	{
		hud = newClientHudElem( self );
		hud.alignX = "center";
		hud.alignY = "middle";
		hud.horzAlign = "center";
		hud.vertAlign = "middle";
		hud.font = "big";
		hud.fontScale = 1.4;
		hud.color = ( 0.25, 0.72, 1.0 );
		hud.glowColor = ( 0, 0, 0 );
		hud.glowAlpha = 0;
		hud.archived = true;
		hud.foreground = true;
		hud.hidewheninmenu = true;
		hud.alpha = 0;
		self.za_score_popups[ idx ] = hud;
	}
	hud = self.za_score_popups[ idx ];
	hud.x = 24;
	hud.y = -32 - idx * 14;
	hud.alpha = 1;
	hud setText( &"MP_PLUS", amount );
	hud moveOverTime( 0.65 );
	hud.y = hud.y - 24;
	hud fadeOverTime( 0.65 );
	hud.alpha = 0;
}
