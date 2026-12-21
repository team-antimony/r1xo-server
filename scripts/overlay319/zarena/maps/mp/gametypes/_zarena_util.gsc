// Clean-room Zarena shared utilities, traces, inventory snapshot, hitmarkers, and floating damage.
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
	if ( !isDefined( player ) || !isPlayer( player ) || !isAlive( player ) )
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
	return codol_isWeaponMounted( weaponName );
}

za_safe_model( modelName )
{
	if ( !isDefined( modelName ) || modelName == "" || modelName == "none" )
	{
		return false;
	}
	return codol_isModelMounted( modelName );
}

za_has_part( ent, partName )
{
	if ( !isDefined( ent ) || !isDefined( ent.model ) || ent.model == "" || !isDefined( partName ) || partName == "" )
	{
		return false;
	}
	return za_model_has_part( ent.model, partName );
}

za_model_has_part( modelName, partName )
{
	if ( !isDefined( modelName ) || modelName == "" || !isDefined( partName ) || partName == "" )
	{
		return false;
	}
	if ( !codol_isModelMounted( modelName ) )
	{
		return false;
	}
	count = getNumParts( modelName );
	if ( !isDefined( count ) || count <= 0 )
	{
		return false;
	}
	for ( i = 0; i < count; i++ )
	{
		if ( getPartName( modelName, i ) == partName )
		{
			return true;
		}
	}
	return false;
}

za_line_clear( fromPos, toPos, ignoreEnt )
{
	if ( !sightTracePassed( fromPos, toPos, false, ignoreEnt ) )
	{
		return false;
	}
	return bulletTracePassed( fromPos, toPos, false, ignoreEnt );
}

za_facing_cone( player, targetPos, minDot )
{
	if ( !isDefined( player ) )
	{
		return false;
	}
	dir = vectorNormalize( targetPos - player.origin );
	fwd = anglesToForward( player getPlayerAngles() );
	return vectorDot( fwd, dir ) >= minDot;
}

za_copy_array( list )
{
	out = [];
	if ( !isDefined( list ) )
	{
		return out;
	}
	for ( i = 0; i < list.size; i++ )
	{
		out[ i ] = list[ i ];
	}
	return out;
}

za_safe_sound( player, alias )
{
	if ( !isDefined( player ) || !isDefined( alias ) || alias == "" )
	{
		return;
	}
	if ( soundExists( alias ) )
	{
		player playLocalSound( alias );
	}
}

za_safe_loop_sound( player, alias )
{
	if ( !isDefined( player ) || !isDefined( alias ) || alias == "" )
	{
		return;
	}
	if ( soundExists( alias ) )
	{
		player playLoopSound( alias );
	}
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

za_csv_int( tableName, searchCol, key, retCol, fallback )
{
	raw = tableLookup( tableName, searchCol, key, retCol );
	if ( !isDefined( raw ) || raw == "" )
	{
		return fallback;
	}
	val = int( raw );
	if ( val <= 0 && raw != "0" )
	{
		return fallback;
	}
	return val;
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

za_save_inventory( player )
{
	snap = spawnStruct();
	snap.items = [];
	snap.offhands = [];
	snap.active = player getCurrentWeapon();
	primaries = player getWeaponsListPrimaries();
	for ( i = 0; i < primaries.size; i++ )
	{
		w = primaries[ i ];
		rec = spawnStruct();
		rec.name = w;
		rec.clip = player getWeaponAmmoClip( w );
		rec.left = player getWeaponAmmoClip( w, "left" );
		rec.stock = player getWeaponAmmoStock( w );
		snap.items[ snap.items.size ] = rec;
	}
	offhands = player getWeaponsListOffhands();
	for ( j = 0; j < offhands.size; j++ )
	{
		ow = offhands[ j ];
		orec = spawnStruct();
		orec.name = ow;
		orec.clip = player getWeaponAmmoClip( ow );
		snap.offhands[ snap.offhands.size ] = orec;
	}
	return snap;
}

za_restore_inventory( player, snap )
{
	if ( !isDefined( player ) || !isDefined( snap ) || !isDefined( snap.items ) )
	{
		return;
	}
	// Clear the temporary downed pistol before restoring saved weapons so downs never stack inventory.
	player takeAllWeapons();
	for ( i = 0; i < snap.items.size; i++ )
	{
		rec = snap.items[ i ];
		if ( !za_safe_weapon( rec.name ) )
		{
			continue;
		}
		player giveWeapon( rec.name );
		player setWeaponAmmoClip( rec.name, rec.clip );
		if ( isDefined( rec.left ) && rec.left >= 0 )
		{
			player setWeaponAmmoClip( rec.name, rec.left, "left" );
		}
		player setWeaponAmmoStock( rec.name, rec.stock );
	}
	if ( isDefined( snap.offhands ) )
	{
		for ( j = 0; j < snap.offhands.size; j++ )
		{
			orec = snap.offhands[ j ];
			if ( za_safe_weapon( orec.name ) )
			{
				player giveWeapon( orec.name );
				player setWeaponAmmoClip( orec.name, orec.clip );
			}
		}
	}
	if ( za_safe_weapon( snap.active ) && player hasWeapon( snap.active ) )
	{
		player switchToWeapon( snap.active );
	}
}

za_pick_downed_pistol( player )
{
	primaries = player getWeaponsListPrimaries();
	for ( i = 0; i < primaries.size; i++ )
	{
		w = primaries[ i ];
		if ( isSubStr( w, "pistol" ) || isSubStr( w, "m9" ) || isSubStr( w, "colt" ) || isSubStr( w, "usp" ) || isSubStr( w, "glock" ) )
		{
			return w;
		}
	}
	if ( za_safe_weapon( "m9_mp" ) )
	{
		return "m9_mp";
	}
	if ( primaries.size > 0 )
	{
		return primaries[ 0 ];
	}
	return "";
}

za_clamp_melee_damage( attacker )
{
	caps = level.za_bite_caps;
	if ( !isDefined( caps ) )
	{
		caps = maps\mp\gametypes\_zarena_hooks::hook_bite_caps();
		level.za_bite_caps = caps;
	}
	if ( isDefined( attacker.zarena_boss_kind ) )
	{
		return caps.boss;
	}
	spec = "";
	if ( isDefined( attacker.zarena_species ) )
	{
		spec = attacker.zarena_species;
	}
	if ( spec == "dog" || spec == "fire_dog" )
	{
		return caps.dog;
	}
	if ( spec == "crab" )
	{
		return caps.crab;
	}
	if ( spec == "hammer_twin" )
	{
		return caps.boss;
	}
	if ( spec == "heavy" || spec == "cannon" || spec == "col_tank" || spec == "stop_sign" || spec == "pirate_wraith" )
	{
		return caps.heavy;
	}
	return caps.zombie;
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
	za_play_hit_sound( self, isKill, headshot );
}

za_play_hit_sound( player, isKill, headshot )
{
	if ( isDefined( headshot ) && headshot && isKill )
	{
		za_safe_sound( player, "mp_headshot" );
	}
	else if ( isKill )
	{
		za_safe_sound( player, "mp_hit_kill" );
	}
	else
	{
		za_safe_sound( player, "MP_hit_alert" );
	}
}

za_score_popup( amount )
{
	if ( !isDefined( self ) || !isPlayer( self ) || !isDefined( amount ) || amount <= 0 )
	{
		return;
	}
	if ( !isDefined( self.za_score_popup_total ) )
	{
		self.za_score_popup_total = 0;
	}
	self.za_score_popup_total = self.za_score_popup_total + amount;
	self thread za_score_popup_pulse();
}

za_score_popup_pulse()
{
	self notify( "za_score_popup_pulse" );
	self endon( "za_score_popup_pulse" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	hud = self ensure_score_popup_hud();
	hud.label = &"MP_PLUS";
	hud setValue( self.za_score_popup_total );
	hud.alpha = 0.9;
	hud changeFontScaleOverTime( 0.08 );
	hud.fontScale = 1.6;
	wait( 0.08 );
	hud changeFontScaleOverTime( 0.16 );
	hud.fontScale = 0.65;
	wait( 1.0 );
	hud fadeOverTime( 0.75 );
	hud.alpha = 0;
	wait( 0.75 );
	self.za_score_popup_total = 0;
}

ensure_score_popup_hud()
{
	if ( isDefined( self.za_score_popup_hud ) )
	{
		return self.za_score_popup_hud;
	}
	hud = newClientHudElem( self );
	hud.alignX = "center";
	hud.alignY = "middle";
	hud.horzAlign = "center";
	hud.vertAlign = "middle";
	hud.x = 29;
	hud.y = -45;
	hud.font = "hudbig";
	hud.fontScale = 0.65;
	hud.color = ( 0.16, 0.65, 1.0 );
	hud.glowColor = ( 0.0, 0.08, 0.22 );
	hud.glowAlpha = 0.9;
	hud.sort = 10000;
	hud.archived = false;
	hud.foreground = true;
	hud.hidewheninmenu = true;
	hud.alpha = 0;
	self.za_score_popup_hud = hud;
	return hud;
}

za_damage_number( amount, isCrit )
{
	if ( !isDefined( self ) || !isPlayer( self ) || !isDefined( amount ) || amount <= 0 )
	{
		return;
	}
	if ( !isDefined( self.za_dmg_nums ) )
	{
		self.za_dmg_nums = [];
		self.za_dmg_num_idx = 0;
	}
	idx = self.za_dmg_num_idx % 4;
	self.za_dmg_num_idx = self.za_dmg_num_idx + 1;
	hud = self ensure_dmg_num_slot( idx );
	hud.x = -18 + idx * 14;
	hud.y = -12;
	hud.color = ( 1.0, 0.92, 0.55 );
	if ( isDefined( isCrit ) && isCrit )
	{
		hud.color = ( 1.0, 0.35, 0.25 );
	}
	hud setValue( int( amount ) );
	hud.alpha = 0.95;
	hud moveOverTime( 0.6 );
	hud.y = hud.y - 42;
	hud fadeOverTime( 0.6 );
	hud.alpha = 0;
}

ensure_dmg_num_slot( idx )
{
	if ( isDefined( self.za_dmg_nums[ idx ] ) )
	{
		return self.za_dmg_nums[ idx ];
	}
	hud = newClientHudElem( self );
	hud.alignX = "center";
	hud.alignY = "middle";
	hud.horzAlign = "center";
	hud.vertAlign = "middle";
	hud.font = "objective";
	hud.fontScale = 1.1;
	hud.archived = true;
	hud.foreground = true;
	hud.hidewheninmenu = true;
	hud.alpha = 0;
	self.za_dmg_nums[ idx ] = hud;
	return hud;
}

za_destroy_player_huds( player )
{
	if ( !isDefined( player ) )
	{
		return;
	}
	if ( isDefined( player.za_hitmarker ) )
	{
		player.za_hitmarker destroy();
		player.za_hitmarker = undefined;
	}
	if ( isDefined( player.za_score_popup_hud ) )
	{
		player.za_score_popup_hud destroy();
		player.za_score_popup_hud = undefined;
	}
	if ( isDefined( player.za_dmg_nums ) )
	{
		for ( j = 0; j < player.za_dmg_nums.size; j++ )
		{
			if ( isDefined( player.za_dmg_nums[ j ] ) )
			{
				player.za_dmg_nums[ j ] destroy();
			}
		}
		player.za_dmg_nums = undefined;
	}
}
