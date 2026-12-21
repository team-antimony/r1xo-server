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
	precache_pickup_assets();
	init_gambler();
	init_chests();
	init_cannons();
}

start_wave_random_event( wave, region )
{
	if ( za_is_coliseum() )
	{
		return;
	}
	level thread run_island_wave_event( wave, region );
}

run_island_wave_event( wave, region )
{
	level endon( "zarena_end_game" );
	if ( region == "beach" )
	{
		if ( wave == 1 || randomInt( 2 ) == 0 )
		{
			level.za_active_event = "fog";
			maps\mp\gametypes\_zarena_scoreboard::show_info_card( "luckyevent" );
			setExpFog( 48, 260, 0.45, 0.50, 0.55, 0.65, 1.5 );
			za_log( "random event active: ghostly fog" );
			wait( 3.0 );
			maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_re_fog2", false, 2000 );
		}
		else
		{
			level.za_active_event = "sand";
			setExpFog( 96, 520, 0.72, 0.60, 0.40, 0.50, 1.5 );
			za_log( "random event active: sandstorm" );
		}
	}
	else if ( region == "jungle" )
	{
		if ( randomInt( 2 ) == 0 )
		{
			level.za_active_event = "rain";
			setExpFog( 96, 540, 0.35, 0.42, 0.50, 0.60, 1.5 );
			wait( 3.0 );
			maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_re_rain2", false, 2000 );
		}
		else
		{
			level.za_active_event = "eclipse";
			setExpFog( 24, 210, 0.06, 0.07, 0.12, 0.85, 1.5 );
			wait( 3.0 );
			maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_re_eclipse2", false, 2000 );
		}
	}
	else if ( region == "cavern" )
	{
		level.za_active_event = "cave";
		setExpFog( 64, 340, 0.28, 0.34, 0.30, 0.65, 1.5 );
		wait( 3.0 );
		maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_re_cavein1", false, 2000 );
	}
}

clear_wave_random_event()
{
	if ( za_is_coliseum() || !isDefined( level.za_active_event ) || level.za_active_event == "" )
	{
		return;
	}
	level.za_active_event = "";
	setExpFog( 128, 2200, 0.48, 0.52, 0.60, 0.35, 1.5 );
}

precache_pickup_assets()
{
	models = [];
	models[ 0 ] = "zombie_x2_icon";
	models[ 1 ] = "zombie_skull";
	models[ 2 ] = "zombie_ammocan";
	models[ 3 ] = "zombie_charge";
	models[ 4 ] = "zombie_z_money_icon";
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
	if ( kind == "double" ) return "zombie_x2_icon";
	if ( kind == "instant" ) return "zombie_skull";
	if ( kind == "ammo" ) return "zombie_ammocan";
	if ( kind == "ultimate" ) return "zombie_charge";
	return "zombie_z_money_icon";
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
	else if ( za_safe_model( "tag_origin" ) )
	{
		ent setModel( "tag_origin" );
	}
	ent notSolid();
	level.za_active_pickups[ level.za_active_pickups.size ] = ent;
	ttl = level.za_pickup_cfg.ttl;
	endMs = getTime() + int( ttl * 1000 );
	blinkStart = endMs - 5000;
	shown = true;
	while ( isDefined( ent ) && getTime() < endMs && !level.game_ended )
	{
		taker = find_orb_taker( ent.origin );
		if ( isDefined( taker ) )
		{
			apply_pickup_orb( taker, kind );
			break;
		}
		if ( getTime() >= blinkStart )
		{
			shown = !shown;
			if ( shown )
			{
				ent show();
			}
			else
			{
				ent hide();
			}
		}
		wait( 0.25 );
	}
	level.za_active_pickups = za_remove_item( level.za_active_pickups, ent );
	if ( isDefined( ent ) )
	{
		ent delete();
	}
}

find_orb_taker( origin )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( distanceSquared( players[ i ].origin, origin ) <= 4096 )
		{
			return players[ i ];
		}
	}
	return undefined;
}

apply_pickup_orb( player, kind )
{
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
		wait( 0.2 );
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
	if ( isDefined( p.za_hint_owner ) && p.za_hint_owner == "gambler" )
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
	cost = 1000;
	za_set_hint( self, &"ZARENA_GAMBLER_HINT" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) )
		{
			continue;
		}
		if ( !maps\mp\gametypes\_zarena::za_spend_points( player, cost ) )
		{
			player iprintln( "Need " + cost + " points for Gambler." );
			wait( 0.4 );
			continue;
		}
		player showHudSplash( "za_gambler_activated", 0 );
		execute_gambler_roll( player, level.za_gambler_cfg );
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
