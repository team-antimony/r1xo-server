// Clean-room Zarena economy (xp_event_table), gambler crystal, optional pickups, scavenger, chests, cannons.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_events()
{
	level.za_pickup_cfg = maps\mp\gametypes\_zarena_hooks::hook_pickup_config();
	level.za_gambler_cfg = maps\mp\gametypes\_zarena_hooks::hook_gambler_config();
	level.za_active_pickups = [];
	level.za_last_pickup_ms = 0;
	level.za_double_points_until = 0;
	level.za_instakill_until = 0;
	level.za_active_event = "";
	level.za_event_seq = 0;
	level.za_quicksand_zones = [];
	level.za_water_zones = [];
	precache_pickup_assets();
	if ( !za_is_coliseum() )
	{
		init_island_event_assets();
	}
	init_gambler();
	init_chests();
	init_cannons();
	level thread clear_events_on_end();
}

init_island_event_assets()
{
	level.za_quicksand_zones = getEntArray( "quicksand", "targetname" );
	level.za_water_zones = getEntArray( "water_trigger", "targetname" );
	level.za_fx_quicksand = loadfx( "zombie/island/fx_zi_beach_quicksand" );
	level.za_fx_cave_rocks = loadfx( "zombie/island/fx_zi_cave_cavein_rocks_a" );
	level.za_fx_cave_impact = loadfx( "zombie/island/fx_zi_cave_cavein_impact_dirt" );
	level.za_fx_elec_water = loadfx( "zombie/island/fx_zi_cave_electric_river_sparks" );
	precacheString( &"ZARENA_RANDOM_EVENT_FOG" );
	precacheString( &"ZARENA_RANDOM_EVENT_FOG_DESC" );
	precacheString( &"ZARENA_RANDOM_EVENT_QUICKSAND" );
	precacheString( &"ZARENA_RANDOM_EVENT_QUICKSAND_DESC" );
	precacheString( &"ZARENA_RANDOM_EVENT_QUICKSAND_HINT" );
	precacheString( &"ZARENA_RANDOM_EVENT_RAINSTORM" );
	precacheString( &"ZARENA_RANDOM_EVENT_RAINSTORM_DESC" );
	precacheString( &"ZARENA_RANDOM_EVENT_ECLIPSE" );
	precacheString( &"ZARENA_RANDOM_EVENT_ECLIPSE_DESC" );
	precacheString( &"ZARENA_RANDOM_EVENT_CAVEIN" );
	precacheString( &"ZARENA_RANDOM_EVENT_CAVEIN_DESC" );
	precacheString( &"ZARENA_RANDOM_EVENT_ELEC_RIVER" );
	precacheString( &"ZARENA_RANDOM_EVENT_ELEC_RIVER_DESC" );
}

clear_events_on_end()
{
	level waittill( "zarena_end_game" );
	clear_wave_random_event();
}

pick_island_event_kind( wave, region )
{
	if ( region == "beach" )
	{
		if ( wave == 1 || randomInt( 2 ) == 0 )
		{
			return "fog";
		}
		return "sand";
	}
	if ( region == "jungle" )
	{
		if ( randomInt( 2 ) == 0 )
		{
			return "rain";
		}
		return "eclipse";
	}
	if ( region == "cavern" )
	{
		if ( randomInt( 2 ) == 0 )
		{
			return "fall";
		}
		return "electric";
	}
	return "";
}

start_wave_random_event( wave, region )
{
	if ( za_is_coliseum() )
	{
		return;
	}
	clear_wave_random_event();
	kind = pick_island_event_kind( wave, region );
	if ( kind == "" )
	{
		return;
	}
	level.za_event_seq = level.za_event_seq + 1;
	level.za_active_event = kind;
	level thread run_island_wave_event( level.za_event_seq, kind );
}

announce_event_banner_and_voice( seq, kind )
{
	title = &"ZARENA_RANDOM_EVENT_FOG";
	desc = &"ZARENA_RANDOM_EVENT_FOG_DESC";
	alias = "za_m1_re_fog" + ( 1 + randomInt( 2 ) );
	if ( kind == "sand" )
	{
		title = &"ZARENA_RANDOM_EVENT_QUICKSAND";
		desc = &"ZARENA_RANDOM_EVENT_QUICKSAND_DESC";
		alias = "za_m1_re_quicksand";
	}
	else if ( kind == "rain" )
	{
		title = &"ZARENA_RANDOM_EVENT_RAINSTORM";
		desc = &"ZARENA_RANDOM_EVENT_RAINSTORM_DESC";
		alias = "za_m1_re_rain" + ( 1 + randomInt( 3 ) );
	}
	else if ( kind == "eclipse" )
	{
		title = &"ZARENA_RANDOM_EVENT_ECLIPSE";
		desc = &"ZARENA_RANDOM_EVENT_ECLIPSE_DESC";
		alias = "za_m1_re_eclipse" + ( 1 + randomInt( 2 ) );
	}
	else if ( kind == "fall" )
	{
		title = &"ZARENA_RANDOM_EVENT_CAVEIN";
		desc = &"ZARENA_RANDOM_EVENT_CAVEIN_DESC";
		alias = "za_m1_re_cavein" + ( 1 + randomInt( 2 ) );
	}
	else if ( kind == "electric" )
	{
		title = &"ZARENA_RANDOM_EVENT_ELEC_RIVER";
		desc = &"ZARENA_RANDOM_EVENT_ELEC_RIVER_DESC";
		alias = "za_m1_re_elecriver" + ( 1 + randomInt( 2 ) );
	}
	maps\mp\gametypes\_zarena_scoreboard::show_info_card( "luckyevent" );
	maps\mp\gametypes\_zarena_hud::show_event_banner( title, desc );
	level thread play_event_voice_when_free( seq, alias );
}

play_event_voice_when_free( seq, alias )
{
	level endon( "zarena_end_game" );
	deadline = getTime() + 9000;
	while ( event_is_active( seq ) && getTime() < deadline )
	{
		if ( !isDefined( level.zarena_voice_until ) || getTime() >= level.zarena_voice_until )
		{
			maps\mp\gametypes\_zarena_hud::announce_priority( alias, true, 1800 );
			return;
		}
		wait( 0.1 );
	}
}

event_is_active( seq )
{
	return isDefined( level.za_event_seq ) && level.za_event_seq == seq && level.za_active_event != "" && !level.game_ended;
}

apply_event_atmosphere( kind )
{
	if ( kind == "fog" )
	{
		setExpFog( 48, 260, 0.56, 0.62, 0.67, 0.98, 1.0, 1, 0, 90 );
	}
	else if ( kind == "eclipse" )
	{
		setExpFog( 24, 210, 0.06, 0.07, 0.10, 0.98, 1.0, 1, 0, 90 );
	}
	else if ( kind == "rain" )
	{
		setExpFog( 96, 540, 0.25, 0.30, 0.37, 0.75, 1.0, 1, 0, 90 );
	}
}

run_island_wave_event( seq, kind )
{
	level endon( "zarena_end_game" );
	za_log( "random event active: " + kind );
	apply_event_atmosphere( kind );
	// Let the wave-start banner (2.5s + 0.5s fade) clear before drawing the event banner.
	wait( 3.2 );
	if ( !event_is_active( seq ) )
	{
		return;
	}
	announce_event_banner_and_voice( seq, kind );
	nextCaveMs = getTime() + 1500;
	while ( event_is_active( seq ) )
	{
		now = getTime();
		if ( kind == "fall" && now >= nextCaveMs )
		{
			nextCaveMs = now + 5500;
			trigger_cave_in_rockfall( seq );
		}
		tick_event_players( kind, now );
		wait( 0.05 );
	}
}

tick_event_players( kind, now )
{
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( !za_player_valid( p ) )
		{
			release_player_sand( p );
			continue;
		}
		if ( kind == "sand" )
		{
			p update_player_quicksand( now );
		}
		else if ( kind == "rain" )
		{
			p update_player_rain_slip();
		}
		else if ( kind == "electric" )
		{
			p update_player_electric_water( now );
		}
	}
}

player_touches_any( zones )
{
	if ( !isDefined( zones ) )
	{
		return false;
	}
	for ( i = 0; i < zones.size; i++ )
	{
		if ( isDefined( zones[ i ] ) && self isTouching( zones[ i ] ) )
		{
			return true;
		}
	}
	return false;
}

is_hard_surface( mat )
{
	return isSubStr( mat, "wood" ) || isSubStr( mat, "plank" ) || isSubStr( mat, "brick" ) || isSubStr( mat, "stone" ) || isSubStr( mat, "rock" );
}

player_on_wet_surface()
{
	if ( !self isOnGround() )
	{
		return false;
	}
	mat = codol_groundMaterial( self.origin );
	if ( is_hard_surface( mat ) )
	{
		return false;
	}
	if ( codol_isPointInWater( self.origin + ( 0, 0, 2 ) ) )
	{
		return true;
	}
	return self player_touches_any( level.za_water_zones ) && isSubStr( mat, "water" );
}

player_on_sand_surface()
{
	if ( !self isOnGround() )
	{
		return false;
	}
	mat = codol_groundMaterial( self.origin );
	if ( is_hard_surface( mat ) || isSubStr( mat, "concrete" ) || isSubStr( mat, "metal" ) )
	{
		return false;
	}
	tr = bulletTrace( self.origin + ( 0, 0, 12 ), self.origin - ( 0, 0, 24 ), false, self );
	if ( tr[ "fraction" ] >= 1 || !isDefined( tr[ "surfacetype" ] ) )
	{
		return false;
	}
	if ( tr[ "surfacetype" ] == "sand" || isSubStr( mat, "sand" ) )
	{
		return true;
	}
	inZone = self player_touches_any( level.za_quicksand_zones );
	return inZone && ( tr[ "surfacetype" ] == "mud" || tr[ "surfacetype" ] == "dirt" );
}

player_pressed_escape()
{
	return self jumpButtonPressed() || self forwardButtonPressed() || self backButtonPressed() || self moveLeftButtonPressed() || self moveRightButtonPressed();
}

update_player_quicksand( now )
{
	if ( isDefined( self.za_sand_start_ms ) && isDefined( self.za_sand_top ) )
	{
		if ( self player_pressed_escape() )
		{
			release_player_sand( self );
			self.za_sand_cool_until = now + 1000;
			return;
		}
		sink = min( 24, ( now - self.za_sand_start_ms ) / 1000.0 * 4.0 );
		self setOrigin( self.za_sand_top - ( 0, 0, sink ) );
		if ( now >= self.za_sand_next_ms )
		{
			self.za_sand_next_ms = now + 1000;
			self doDamage( 8, self.za_sand_top );
		}
		return;
	}
	if ( !self player_on_sand_surface() )
	{
		self.za_sand_next_ms = undefined;
		return;
	}
	if ( isDefined( self.za_sand_cool_until ) && now < self.za_sand_cool_until )
	{
		return;
	}
	if ( !isDefined( self.za_sand_next_ms ) )
	{
		self.za_sand_next_ms = now + 2500;
		return;
	}
	if ( now >= self.za_sand_next_ms )
	{
		self begin_player_quicksand( now );
	}
}

begin_player_quicksand( now )
{
	self.za_sand_top = self.origin;
	self.za_sand_start_ms = now;
	self.za_sand_next_ms = now + 1000;
	self iprintlnbold( &"ZARENA_RANDOM_EVENT_QUICKSAND_HINT" );
	if ( !isDefined( self.za_sand_fx_ent ) )
	{
		self thread attach_quicksand_fx( self.origin );
	}
	if ( !isDefined( self.za_sand_dc_watch ) )
	{
		self.za_sand_dc_watch = true;
		self thread watch_quicksand_disconnect();
	}
}

attach_quicksand_fx( pos )
{
	self endon( "disconnect" );
	if ( !isDefined( level.za_fx_quicksand ) || level.za_fx_quicksand <= 0 )
	{
		return;
	}
	ent = spawn( "script_model", pos );
	if ( !isDefined( ent ) )
	{
		return;
	}
	ent setModel( "tag_origin" );
	ent notSolid();
	ent.angles = ( 270, 0, 0 );
	self.za_sand_fx_ent = ent;
	wait( 0.05 );
	if ( !isDefined( self.za_sand_start_ms ) )
	{
		stop_quicksand_fx( self );
		return;
	}
	playFxOnTag( level.za_fx_quicksand, ent, "tag_origin" );
}

stop_quicksand_fx( player )
{
	if ( !isDefined( player ) || !isDefined( player.za_sand_fx_ent ) )
	{
		return;
	}
	if ( isDefined( level.za_fx_quicksand ) && level.za_fx_quicksand > 0 )
	{
		stopFxOnTag( level.za_fx_quicksand, player.za_sand_fx_ent, "tag_origin" );
	}
	player.za_sand_fx_ent delete();
	player.za_sand_fx_ent = undefined;
}

watch_quicksand_disconnect()
{
	self waittill( "disconnect" );
	stop_quicksand_fx( self );
	self.za_sand_dc_watch = undefined;
}

release_player_sand( player )
{
	if ( !isDefined( player ) )
	{
		return;
	}
	if ( isDefined( player.za_sand_start_ms ) )
	{
		if ( isDefined( player.za_sand_top ) )
		{
			player setOrigin( player.za_sand_top );
		}
		stop_quicksand_fx( player );
		player.za_sand_start_ms = undefined;
		player.za_sand_top = undefined;
	}
	player.za_sand_next_ms = undefined;
}

update_player_rain_slip()
{
	vel = self getVelocity();
	if ( self player_on_wet_surface() )
	{
		tr = bulletTrace( self.origin + ( 0, 0, 12 ), self.origin - ( 0, 0, 24 ), false, self );
		if ( tr[ "fraction" ] < 1 && isDefined( tr[ "normal" ] ) )
		{
			n = tr[ "normal" ];
			flat = sqrt( n[ 0 ] * n[ 0 ] + n[ 1 ] * n[ 1 ] );
			if ( flat >= 0.05 )
			{
				self setVelocity( ( vel[ 0 ] + ( n[ 0 ] / flat ) * 65, vel[ 1 ] + ( n[ 1 ] / flat ) * 65, vel[ 2 ] ) );
			}
		}
		return;
	}
	if ( self player_on_sand_surface() && vel[ 0 ] * vel[ 0 ] + vel[ 1 ] * vel[ 1 ] > 10000 )
	{
		self setVelocity( ( vel[ 0 ] * 1.07, vel[ 1 ] * 1.07, vel[ 2 ] ) );
	}
}

update_player_electric_water( now )
{
	if ( !self player_on_wet_surface() )
	{
		return;
	}
	if ( isDefined( self.za_elec_next_ms ) && now < self.za_elec_next_ms )
	{
		return;
	}
	self.za_elec_next_ms = now + 1000;
	if ( isDefined( level.za_fx_elec_water ) && level.za_fx_elec_water > 0 )
	{
		playFX( level.za_fx_elec_water, self.origin );
	}
	self doDamage( 12, self.origin );
}

trigger_cave_in_rockfall( seq )
{
	players = za_get_alive_players();
	if ( players.size <= 0 )
	{
		return;
	}
	target = players[ randomInt( players.size ) ];
	pt = target.origin;
	ceil = bulletTrace( pt + ( 0, 0, 44 ), pt + ( 0, 0, 540 ), false, target );
	if ( ceil[ "fraction" ] >= 1 || ceil[ "normal" ][ 2 ] > -0.35 )
	{
		return;
	}
	fallPt = pt + ( 0, 0, 44 ) + ( ceil[ "position" ] - ( pt + ( 0, 0, 44 ) ) ) * 0.9;
	if ( isDefined( level.za_fx_cave_rocks ) && level.za_fx_cave_rocks > 0 )
	{
		playFX( level.za_fx_cave_rocks, fallPt );
	}
	level thread resolve_cave_in_impact( seq, pt );
}

resolve_cave_in_impact( seq, pt )
{
	level endon( "zarena_end_game" );
	wait( 1.35 );
	if ( !event_is_active( seq ) )
	{
		return;
	}
	if ( isDefined( level.za_fx_cave_impact ) && level.za_fx_cave_impact > 0 )
	{
		playFX( level.za_fx_cave_impact, pt );
	}
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( distanceSquared( players[ i ].origin, pt ) <= 9216 )
		{
			players[ i ] doDamage( 28, pt + ( 0, 0, 80 ) );
		}
	}
}

clear_wave_random_event()
{
	if ( za_is_coliseum() )
	{
		return;
	}
	if ( isDefined( level.za_event_seq ) )
	{
		level.za_event_seq = level.za_event_seq + 1;
	}
	had = isDefined( level.za_active_event ) && level.za_active_event != "";
	level.za_active_event = "";
	if ( had )
	{
		setExpFog( 128, 2200, 0.48, 0.52, 0.60, 0.35, 1.0, 1, 0, 90 );
	}
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		release_player_sand( players[ i ] );
		players[ i ].za_elec_next_ms = undefined;
	}
}

precache_pickup_assets()
{
	models = [];
	models[ 0 ] = "zombie_x2_icon";
	models[ 1 ] = "zombie_skull";
	models[ 2 ] = "zombie_ammocan";
	models[ 3 ] = "zombie_charge";
	models[ 4 ] = "zombie_z_money_icon";
	models[ 5 ] = "codo_coin_01_silver";
	for ( i = 0; i < models.size; i++ )
	{
		if ( za_safe_model( models[ i ] ) )
		{
			precacheModel( models[ i ] );
		}
	}
}

award_event_score( player, eventKey, fallbackPts )
{
	if ( !isDefined( player ) || !isPlayer( player ) )
	{
		return 0;
	}
	pts = za_csv_int( "mp/xp_event_table.csv", 0, eventKey, 38, fallbackPts );
	if ( isDefined( level.za_double_points_until ) && getTime() < level.za_double_points_until )
	{
		// Double Points doubles SCORE only (bonus XP waves double XP separately).
		pts = pts * 2;
	}
	maps\mp\gametypes\_zarena::add_points( player, pts );
	return pts;
}

is_instakill_active()
{
	return isDefined( level.za_instakill_until ) && getTime() < level.za_instakill_until;
}

maybe_drop_scavenger( attacker, origin )
{
	if ( !isDefined( level.za_pickup_cfg ) || !level.za_pickup_cfg.scavenger_enabled )
	{
		return;
	}
	if ( !isDefined( attacker ) || !isPlayer( attacker ) )
	{
		return;
	}
	if ( !attacker hasAbilityModifier( "modScavenger" ) )
	{
		return;
	}
	if ( za_safe_weapon( "scavenger_bag_mp" ) )
	{
		attacker dropScavengerBag( "scavenger_bag_mp" );
	}
}

maybe_drop_pickup( origin, isElite )
{
	if ( !isDefined( level.za_pickup_cfg ) || !level.za_pickup_cfg.enabled )
	{
		return;
	}
	if ( level.za_active_pickups.size >= level.za_pickup_cfg.max_active )
	{
		return;
	}
	now = getTime();
	if ( now - level.za_last_pickup_ms < int( level.za_pickup_cfg.cooldown * 1000 ) )
	{
		return;
	}
	chance = 12;
	if ( isDefined( isElite ) && isElite )
	{
		chance = 44;
	}
	if ( randomInt( 100 ) >= chance )
	{
		return;
	}
	level.za_last_pickup_ms = now;
	kind = pick_orb_kind();
	level thread spawn_pickup_orb( za_safe_ground( origin + ( 0, 0, 12 ) ), kind );
}

pick_orb_kind()
{
	roll = randomInt( 5 );
	if ( roll == 0 ) return "double";
	if ( roll == 1 ) return "instant";
	if ( roll == 2 ) return "ammo";
	if ( roll == 3 ) return "ultimate";
	return "score";
}

orb_model_for_kind( kind )
{
	if ( kind == "double" ) return pick_safe_model( "zombie_x2_icon", "codo_coin_01_silver" );
	if ( kind == "instant" ) return pick_safe_model( "zombie_skull", "codo_coin_01_silver" );
	if ( kind == "ammo" ) return pick_safe_model( "zombie_ammocan", "codo_coin_01_silver" );
	if ( kind == "ultimate" ) return pick_safe_model( "zombie_charge", "codo_coin_01_silver" );
	return pick_safe_model( "zombie_z_money_icon", "codo_coin_01_silver" );
}

pick_safe_model( primary, fallback )
{
	if ( za_safe_model( primary ) )
	{
		return primary;
	}
	if ( za_safe_model( fallback ) )
	{
		return fallback;
	}
	if ( za_safe_model( "zombie_ammocan" ) )
	{
		return "zombie_ammocan";
	}
	return "tag_origin";
}

spawn_pickup_orb( origin, kind )
{
	level endon( "zarena_end_game" );
	ent = spawn( "script_model", origin + ( 0, 0, 24 ) );
	model = orb_model_for_kind( kind );
	if ( za_safe_model( model ) )
	{
		ent setModel( model );
	}
	ent notSolid();
	level.za_active_pickups[ level.za_active_pickups.size ] = ent;
	za_log( "pickup orb spawned kind=" + kind + " model=" + model );
	ent thread attach_pickup_glow( ent );
	ttl = level.za_pickup_cfg.ttl;
	endMs = getTime() + int( ttl * 1000 );
	blinkStart = endMs - 5000;
	shown = true;
	while ( isDefined( ent ) && getTime() < endMs && !level.game_ended )
	{
		taker = find_orb_taker( ent.origin );
		if ( isDefined( taker ) )
		{
			apply_pickup_orb( taker, kind, ent.origin );
			break;
		}
		if ( getTime() >= blinkStart )
		{
			shown = !shown;
			toggle_pickup_vis( ent, shown );
		}
		wait( 0.2 );
	}
	cleanup_pickup_orb( ent );
}

attach_pickup_glow( ent )
{
	level endon( "zarena_end_game" );
	wait( 0.05 );
	if ( isDefined( ent ) && isDefined( level._effect[ "za_pwup_on" ] ) && level._effect[ "za_pwup_on" ] > 0 )
	{
		playFxOnTag( level._effect[ "za_pwup_on" ], ent, "tag_origin" );
	}
}

toggle_pickup_vis( ent, shown )
{
	if ( shown )
	{
		ent show();
		return;
	}
	ent hide();
}

cleanup_pickup_orb( ent )
{
	level.za_active_pickups = za_remove_item( level.za_active_pickups, ent );
	if ( !isDefined( ent ) )
	{
		return;
	}
	if ( isDefined( level._effect[ "za_pwup_on" ] ) && level._effect[ "za_pwup_on" ] > 0 )
	{
		stopFxOnTag( level._effect[ "za_pwup_on" ], ent, "tag_origin" );
	}
	ent delete();
}

find_orb_taker( origin )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( distanceSquared( players[ i ].origin, origin ) <= 6400 )
		{
			return players[ i ];
		}
	}
	return undefined;
}

apply_pickup_orb( player, kind, origin )
{
	if ( isDefined( level._effect[ "za_pwup_grab" ] ) && level._effect[ "za_pwup_grab" ] > 0 )
	{
		playFX( level._effect[ "za_pwup_grab" ], origin );
	}
	if ( isDefined( level._effect[ "za_pwup_wave" ] ) && level._effect[ "za_pwup_wave" ] > 0 )
	{
		playFX( level._effect[ "za_pwup_wave" ], origin );
	}
	if ( kind == "double" )
	{
		level.za_double_points_until = getTime() + 30000;
		player iprintlnbold( "Double Points (30s)!" );
	}
	else if ( kind == "instant" )
	{
		level.za_instakill_until = getTime() + 20000;
		player iprintlnbold( "Insta-Kill (20s)!" );
	}
	else if ( kind == "ammo" )
	{
		refill_all_players_ammo();
		player showHudSplash( "za_pwup_ammo", 0 );
	}
	else if ( kind == "ultimate" )
	{
		player.za_ult_ready_at = 0;
		player showHudSplash( "za_pwup_ult", 0 );
	}
	else
	{
		maps\mp\gametypes\_zarena::add_points( player, 100 );
		player showHudSplash( "za_pwup_score", 0 );
	}
	za_safe_sound( player, "zmb_powerup_grabbed" );
}

refill_all_players_ammo()
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		weps = players[ i ] getWeaponsListPrimaries();
		for ( w = 0; w < weps.size; w++ )
		{
			players[ i ] giveMaxAmmo( weps[ w ] );
		}
	}
}

init_gambler()
{
	precacheString( &"ZARENA_GAMBLER_HINT" );
	precacheString( &"ZARENA_GAMBLER_ACTIVATED" );
	precacheString( &"ZARENA_TREASURE_CHEST_HINT" );
	trigs = getEntArray( "gambler_trigger", "targetname" );
	if ( trigs.size > 0 )
	{
		for ( i = 0; i < trigs.size; i++ )
		{
			trigs[ i ] thread gambler_think();
		}
		return;
	}
	cfg = level.za_gambler_cfg;
	trig = spawn( "trigger_radius", cfg.origin, 0, cfg.radius, cfg.z_half * 2 );
	trig thread gambler_volume_think( cfg );
}

gambler_volume_think( cfg )
{
	level endon( "zarena_end_game" );
	level thread clear_gambler_hints_on_end();
	za_log( "gambler fallback volume ready at " + cfg.origin );
	for ( ;; )
	{
		wait( 0.1 );
		update_gambler_prompts( cfg );
		if ( !gambler_window_open( cfg ) )
		{
			continue;
		}
		p = find_gambler_user( cfg );
		if ( !isDefined( p ) )
		{
			continue;
		}
		if ( !cfg.free_per_wave )
		{
			p.za_gambler_unlocked = true;
		}
		clear_player_gambler_hint( p );
		p showHudSplash( "za_gambler_activated", 0 );
		execute_gambler_roll( p, cfg );
		wait( 2.0 );
	}
}

gambler_window_open( cfg )
{
	if ( level.game_ended )
	{
		return false;
	}
	if ( cfg.free_per_wave )
	{
		return true;
	}
	return level.zarena_current_wave <= cfg.max_wave;
}

player_in_gambler_volume( p, cfg )
{
	dx = p.origin[ 0 ] - cfg.origin[ 0 ];
	dy = p.origin[ 1 ] - cfg.origin[ 1 ];
	dz = abs( p.origin[ 2 ] - cfg.origin[ 2 ] );
	if ( dz > cfg.z_half )
	{
		return false;
	}
	return ( dx * dx + dy * dy ) <= ( cfg.radius * cfg.radius );
}

update_gambler_prompts( cfg )
{
	windowOpen = gambler_window_open( cfg );
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		alreadyTaken = !cfg.free_per_wave && isDefined( p.za_gambler_unlocked ) && p.za_gambler_unlocked;
		want = windowOpen && !alreadyTaken && za_player_valid( p ) && player_in_gambler_volume( p, cfg );
		if ( want )
		{
			show_player_gambler_hint( p );
		}
		else
		{
			clear_player_gambler_hint( p );
		}
	}
}

show_player_gambler_hint( p )
{
	if ( isDefined( p.za_gambler_hint_on ) && p.za_gambler_hint_on )
	{
		return;
	}
	if ( isDefined( p.za_hint_owner ) && p.za_hint_owner != "gambler" )
	{
		return;
	}
	p forceUseHintOn( &"ZARENA_GAMBLER_HINT" );
	p.za_gambler_hint_on = true;
	p.za_hint_owner = "gambler";
}

clear_player_gambler_hint( p )
{
	if ( !isDefined( p ) || !isDefined( p.za_gambler_hint_on ) || !p.za_gambler_hint_on )
	{
		return;
	}
	if ( !isDefined( p.za_hint_owner ) || p.za_hint_owner == "gambler" )
	{
		p forceUseHintOff();
		p.za_hint_owner = undefined;
	}
	p.za_gambler_hint_on = false;
}

clear_gambler_hints_on_end()
{
	level waittill( "zarena_end_game" );
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		clear_player_gambler_hint( players[ i ] );
	}
}

find_gambler_user( cfg )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( !cfg.free_per_wave && isDefined( p.za_gambler_unlocked ) && p.za_gambler_unlocked )
		{
			continue;
		}
		if ( player_in_gambler_volume( p, cfg ) && p useButtonPressed() )
		{
			return p;
		}
	}
	return undefined;
}

gambler_think()
{
	level endon( "zarena_end_game" );
	cfg = level.za_gambler_cfg;
	za_set_hint( self, &"ZARENA_GAMBLER_HINT" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !gambler_window_open( cfg ) )
		{
			continue;
		}
		if ( !cfg.free_per_wave && isDefined( player.za_gambler_unlocked ) && player.za_gambler_unlocked )
		{
			continue;
		}
		if ( !cfg.free_per_wave )
		{
			player.za_gambler_unlocked = true;
		}
		player showHudSplash( "za_gambler_activated", 0 );
		execute_gambler_roll( player, cfg );
		wait( 1.5 );
	}
}

execute_gambler_roll( player, cfg )
{
	maps\mp\gametypes\_zarena_scoreboard::show_info_card( "luckyevent" );
	maps\mp\gametypes\_zarena_hud::announce( "za_m1_gambler_chosen" );
	cardId = 401 + randomInt( 8 );
	if ( isDefined( cfg ) && cfg.ui_mode == "native_dvar" )
	{
		maps\mp\gametypes\_zarena_waves::set_dvar( "3452", cardId );
		player setClientDvar( "3454", "1" );
	}
	player grant_gambler_card( cardId );
}

grant_gambler_card( cardId )
{
	slot = 6;
	label = maps\mp\gametypes\_zarena_skills::skill_label_for_id( cardId );
	self maps\mp\gametypes\_zarena_skills::grant_skill( slot, cardId, label );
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
	za_set_hint( self, &"ZARENA_TREASURE_CHEST_HINT" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) )
		{
			continue;
		}
		if ( !maps\mp\gametypes\_zarena::za_spend_points( player, cost ) )
		{
			player iprintln( "Need " + cost + " points for Chest." );
			wait( 0.4 );
			continue;
		}
		wave = level.zarena_current_wave + 1;
		if ( !codol_zarenaGoldChestStatus( wave, chestIdx, 0 ) )
		{
			maps\mp\gametypes\_zarena::add_points( player, cost );
			wait( 0.5 );
			continue;
		}
		if ( codol_zarenaGoldChestOutcome( wave, chestIdx, 1 ) )
		{
			maps\mp\gametypes\_zarena::add_points( player, 500 );
			refill_all_players_ammo();
			player showHudSplash( "za_pwup_ammo", 0 );
		}
		wait( 2.0 );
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
		wait( 0.5 );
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
				maps\mp\gametypes\_zarena::add_points( players[ i ], 400 );
			}
			return;
		}
	}
}
