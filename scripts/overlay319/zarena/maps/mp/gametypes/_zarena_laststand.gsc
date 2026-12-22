// Clean-room Zarena last stand, 45s bleedout, LOS revive, inventory restore, and revive coins.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_laststand_assets()
{
	precacheShader( "waypoint_last_stand_localized" );
	precacheShader( "waypoint_revive" );
	precacheMenu( "respawnpopupmenurevive" );
	precacheString( &"MPUI_BLEEDING_OUT" );
}

za_apply_downed_vision()
{
	self visionSetNakedForPlayer( "cheat_bw", 0.35 );
	self setBlurForPlayer( 6, 0.35 );
}

za_clear_downed_vision()
{
	restoreVision = getDvar( "mapname" );
	if ( isDefined( level.za_current_vision ) && level.za_current_vision != "" )
	{
		restoreVision = level.za_current_vision;
	}
	self visionSetNakedForPlayer( restoreVision, 0.25 );
	self setBlurForPlayer( 0, 0.25 );
	self za_destroy_bleedout_hud();
}

za_destroy_bleedout_hud()
{
	if ( isDefined( self.za_bleedout_hud ) )
	{
		self.za_bleedout_hud destroy();
		self.za_bleedout_hud = undefined;
	}
}

za_create_bleedout_hud( seconds )
{
	self za_destroy_bleedout_hud();
	hud = newClientHudElem( self );
	hud.alignX = "center";
	hud.alignY = "middle";
	hud.horzAlign = "center";
	hud.vertAlign = "middle";
	hud.x = 0;
	hud.y = -60;
	hud.font = "big";
	hud.fontScale = 1.6;
	hud.color = ( 1.0, 0.88, 0.1 );
	hud.glowColor = ( 0, 0, 0 );
	hud.glowAlpha = 0;
	hud.archived = false;
	hud.foreground = true;
	hud.hidewheninmenu = true;
	hud.alpha = 1;
	hud.label = &"MPUI_BLEEDING_OUT";
	hud setValue( int( seconds ) );
	self.za_bleedout_hud = hud;
}

za_cleanup_vision_on_exit()
{
	self endon( "player_revived" );
	self endon( "za_downed_over" );
	self endon( "disconnect" );
	level waittill( "zarena_end_game" );
	self za_clear_downed_vision();
}

grant_downed_ability( player )
{
	// Ability bit 23 keeps MP Last Stand perk icon hidden while enabling downed callbacks.
	player setAbilityModifier( "modPistolDeath" );
}

begin_down()
{
	if ( ( isDefined( self.za_downed ) && self.za_downed ) || level.game_ended )
	{
		return;
	}
	self.za_downed = true;
	self.laststand = true;
	self.health = 1;
	if ( !isDefined( self.downs ) )
	{
		self.downs = 0;
	}
	self.downs = self.downs + 1;
	self.za_saved_inv = za_save_inventory( self );
	self equip_downed_pistol();
	self setDontTarget( true );
	self.ignoreme = true;
	self disableOffhandWeapons();
	self allowAds( false );
	self setStance( "prone" );
	self za_apply_downed_vision();
	self notify( "player_downed" );
	za_log( "player downed " + self.name );

	bleedSec = getDvarInt( "zarena_bleedout_seconds", 45 );
	self za_create_bleedout_hud( bleedSec );
	self thread za_cleanup_vision_on_exit();
	self thread bleedout_watch( bleedSec );
	self thread teammate_revive_watch();
	self thread revive_coin_watch();
	self thread downed_waypoint_loop( bleedSec );
}

equip_downed_pistol()
{
	pistol = za_pick_downed_pistol( self );
	self takeAllWeapons();
	if ( pistol == "" )
	{
		return;
	}
	self giveWeapon( pistol );
	self giveStartAmmo( pistol );
	self switchToWeapon( pistol );
}

bleedout_watch( delay )
{
	self endon( "player_revived" );
	self endon( "za_downed_over" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	deadline = getTime() + int( delay * 1000 );
	lastSec = -1;
	while ( getTime() < deadline && !level.game_ended )
	{
		if ( !( isDefined( self.za_downed ) && self.za_downed ) )
		{
			self za_clear_downed_vision();
			return;
		}
		rem = int( ( deadline - getTime() + 999 ) / 1000 );
		if ( rem < 0 )
		{
			rem = 0;
		}
		if ( rem != lastSec && isDefined( self.za_bleedout_hud ) )
		{
			lastSec = rem;
			self.za_bleedout_hud setValue( rem );
		}
		wait( 0.25 );
	}
	while ( ( isDefined( self.za_being_revived ) && self.za_being_revived ) || ( isDefined( self.za_coin_pending ) && self.za_coin_pending ) )
	{
		if ( !( isDefined( self.za_downed ) && self.za_downed ) || level.game_ended )
		{
			return;
		}
		wait( 0.1 );
	}
	if ( !( isDefined( self.za_downed ) && self.za_downed ) )
	{
		return;
	}
	self finish_bleedout();
}

finish_bleedout()
{
	self notify( "za_downed_over" );
	self notify( "bled_out" );
	self.za_downed = false;
	self.laststand = false;
	self.zm_bled_out = true;
	self.za_saved_inv = undefined;
	self.ignoreme = false;
	self setDontTarget( false );
	self za_clear_downed_vision();
	self destroy_downed_waypoint();
	self laststand_engine_cleanup();
	self thread dismiss_revive_menu();
	za_log( "player bled out " + self.name );
	if ( !maps\mp\gametypes\_zarena::check_team_alive() )
	{
		level thread start_team_wipe_window();
		return;
	}
	self suicide();
	level notify( "player_bled_out", self );
	level thread maps\mp\gametypes\_zarena::check_team_wipe();
}

laststand_engine_cleanup()
{
	if ( isDefined( self.zarena_engine_laststand ) && self.zarena_engine_laststand )
	{
		self laststandrevive();
		self.zarena_engine_laststand = false;
	}
}

teammate_revive_watch()
{
	self endon( "player_revived" );
	self endon( "za_downed_over" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	progressMs = 0;
	lastMs = getTime();
	for ( ;; )
	{
		wait( 0.1 );
		now = getTime();
		dt = now - lastMs;
		lastMs = now;
		if ( !( isDefined( self.za_downed ) && self.za_downed ) )
		{
			return;
		}
		reviver = self find_valid_reviver();
		if ( !isDefined( reviver ) )
		{
			self.za_being_revived = false;
			progressMs = 0;
			continue;
		}
		self.za_being_revived = true;
		rate = 1.0;
		if ( isDefined( reviver.za_revive_rate ) && reviver.za_revive_rate > 0 )
		{
			rate = reviver.za_revive_rate;
		}
		if ( isDefined( reviver.za_instant_revive ) && reviver.za_instant_revive )
		{
			self revive_success( reviver, 0 );
			return;
		}
		progressMs = progressMs + int( dt * rate );
		if ( progressMs >= 3000 )
		{
			self revive_success( reviver, 0 );
			return;
		}
	}
}

find_valid_reviver()
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( p == self || distanceSquared( p.origin, self.origin ) > 5625 )
		{
			continue;
		}
		if ( !p useButtonPressed() || !za_facing_cone( p, self.origin, 0.9 ) )
		{
			continue;
		}
		if ( !za_line_clear( p getEye(), self.origin + ( 0, 0, 18 ), p ) )
		{
			continue;
		}
		return p;
	}
	return undefined;
}

downed_waypoint_loop( totalSec )
{
	self endon( "player_revived" );
	self endon( "za_downed_over" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	startMs = getTime();
	self.za_revive_waypoints = [];
	for ( ;; )
	{
		elapsed = ( getTime() - startMs ) / 1000.0;
		frac = 1.0 - ( elapsed / totalSec );
		color = waypoint_color_for_frac( frac );
		shader = "waypoint_last_stand_localized";
		if ( isDefined( self.za_being_revived ) && self.za_being_revived )
		{
			shader = "waypoint_revive";
		}
		self sync_downed_waypoints( shader, color );
		wait( 0.25 );
	}
}

waypoint_color_for_frac( frac )
{
	if ( frac > 0.66 )
	{
		return ( 1.0, 0.90, 0.15 );
	}
	if ( frac > 0.33 )
	{
		return ( 1.0, 0.50, 0.10 );
	}
	return ( 1.0, 0.15, 0.15 );
}

sync_downed_waypoints( shader, color )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		viewer = players[ i ];
		if ( viewer == self )
		{
			continue;
		}
		ent = viewer getEntityNumber();
		if ( !isDefined( self.za_revive_waypoints[ ent ] ) )
		{
			wp = newClientHudElem( viewer );
			wp.x = self.origin[ 0 ];
			wp.y = self.origin[ 1 ];
			wp.z = self.origin[ 2 ] + 48;
			wp.alpha = 0.92;
			wp.archived = true;
			wp.hidewheninmenu = true;
			wp setWaypoint( true, true );
			self.za_revive_waypoints[ ent ] = wp;
		}
		wp = self.za_revive_waypoints[ ent ];
		wp.x = self.origin[ 0 ];
		wp.y = self.origin[ 1 ];
		wp.z = self.origin[ 2 ] + 48;
		wp.color = color;
		wp setShader( shader, 14, 14 );
	}
}

destroy_downed_waypoint()
{
	if ( !isDefined( self.za_revive_waypoints ) )
	{
		return;
	}
	keys = getArrayKeys( self.za_revive_waypoints );
	for ( i = 0; i < keys.size; i++ )
	{
		wp = self.za_revive_waypoints[ keys[ i ] ];
		if ( isDefined( wp ) )
		{
			wp destroy();
		}
	}
	self.za_revive_waypoints = undefined;
}

push_revive_token_ui( player )
{
	if ( !isDefined( player.za_tokens_spent ) )
	{
		player.za_tokens_spent = 0;
	}
	ordinary = player codol_getTokenCount( 50000 );
	if ( !isDefined( ordinary ) )
	{
		ordinary = 0;
	}
	rampage = player codol_getTokenCount( 50001 );
	if ( !isDefined( rampage ) )
	{
		rampage = 0;
	}
	info = player.za_tokens_spent + "," + ordinary + "," + rampage + ",99,1,1,1";
	player setClientDvar( "ui_tok_info", info );
}

revive_coin_watch()
{
	self endon( "player_revived" );
	self endon( "za_downed_over" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	push_revive_token_ui( self );
	self openMenuNoMouse( "respawnpopupmenurevive" );
	holdUseStart = 0;
	holdRampStart = 0;
	for ( ;; )
	{
		wait( 0.05 );
		if ( !( isDefined( self.za_downed ) && self.za_downed ) )
		{
			return;
		}
		if ( self useButtonPressed() )
		{
			holdRampStart = 0;
			if ( holdUseStart == 0 )
			{
				holdUseStart = getTime();
			}
			if ( self maybe_trigger_coin_hold( holdUseStart, 50000, 5.0 ) )
			{
				return;
			}
			if ( getTime() - holdUseStart >= 650 )
			{
				holdUseStart = 0;
				wait( 0.35 );
			}
			continue;
		}
		holdUseStart = 0;
		if ( self fragButtonPressed() || self secondaryOffhandButtonPressed() )
		{
			if ( holdRampStart == 0 )
			{
				holdRampStart = getTime();
			}
			if ( self maybe_trigger_coin_hold( holdRampStart, 50001, 15.0 ) )
			{
				return;
			}
			if ( getTime() - holdRampStart >= 650 )
			{
				holdRampStart = 0;
				wait( 0.35 );
			}
			continue;
		}
		holdRampStart = 0;
	}
}

maybe_trigger_coin_hold( startMs, itemId, immunitySec )
{
	if ( getTime() - startMs < 650 )
	{
		return false;
	}
	return self try_spend_revive_coin( itemId, immunitySec );
}

try_spend_revive_coin( itemId, immunitySec )
{
	count = self codol_getTokenCount( itemId );
	if ( !isDefined( count ) || count <= 0 )
	{
		self iprintlnbold( "No Revive Coin available." );
		return false;
	}
	if ( isDefined( self.za_coin_pending ) && self.za_coin_pending )
	{
		return true;
	}
	self.za_coin_pending = true;
	reqId = self codol_consumeToken( itemId, 1, "za_revive_coin" );
	if ( !isDefined( reqId ) || reqId <= 0 )
	{
		self.za_coin_pending = false;
		return false;
	}
	self thread await_token_reply( reqId, immunitySec );
	return true;
}

await_token_reply( reqId, immunitySec )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	for ( ;; )
	{
		self waittill( "codol_token_result", gotId, ok, remaining, txKey );
		if ( gotId == reqId )
		{
			break;
		}
	}
	self.za_coin_pending = false;
	if ( !ok )
	{
		self iprintlnbold( "Revive Coin unavailable." );
		return;
	}
	if ( !( isDefined( self.za_downed ) && self.za_downed ) )
	{
		self codol_refundToken( txKey );
		return;
	}
	self.za_tokens_spent = self.za_tokens_spent + 1;
	push_revive_token_ui( self );
	self revive_success( self, immunitySec );
}

revive_success( reviver, immunitySec )
{
	if ( !( isDefined( self.za_downed ) && self.za_downed ) )
	{
		return;
	}
	self.za_downed = false;
	self.laststand = false;
	self.zm_bled_out = false;
	self.za_being_revived = false;
	self.ignoreme = false;
	self setDontTarget( false );
	self enableOffhandWeapons();
	self allowAds( true );
	self setStance( "stand" );
	self.health = self.maxhealth;
	self za_clear_downed_vision();
	self destroy_downed_waypoint();
	self laststand_engine_cleanup();
	self thread dismiss_revive_menu();
	if ( isDefined( self.za_saved_inv ) )
	{
		za_restore_inventory( self, self.za_saved_inv );
		self.za_saved_inv = undefined;
	}
	if ( isDefined( immunitySec ) && immunitySec > 0 )
	{
		self.za_immune_until = getTime() + int( immunitySec * 1000 );
	}
	self notify( "za_downed_over" );
	self notify( "player_revived", reviver );
	za_log( "player revived " + self.name );
	if ( isDefined( reviver ) && reviver != self )
	{
		maps\mp\gametypes\_zarena::add_points( reviver, 500 );
		if ( !isDefined( reviver.revives ) )
		{
			reviver.revives = 0;
		}
		reviver.revives = reviver.revives + 1;
		reviver iprintlnbold( "Revived " + self.name );
	}
	self iprintlnbold( "You are back up!" );
}

dismiss_revive_menu()
{
	self endon( "disconnect" );
	self setClientDvar( "ui_tok_info", "0,0,0,0,0,0,0" );
	self setClientDvar( "ui_allow_ingamepurchase", "0" );
	self closePopupMenu();
	self closeMenu( "respawnpopupmenurevive" );
	self closeInGameMenu();
	wait( 0.1 );
	self closePopupMenu();
	self closeMenu( "respawnpopupmenurevive" );
}

start_team_wipe_window()
{
	level endon( "zarena_end_game" );
	if ( isDefined( level.za_wipe_window_active ) && level.za_wipe_window_active )
	{
		return;
	}
	level.za_wipe_window_active = true;
	za_log( "team wipe window opened (10s)" );
	deadline = getTime() + 10000;
	while ( getTime() < deadline && !level.game_ended )
	{
		if ( maps\mp\gametypes\_zarena::check_team_alive() )
		{
			level.za_wipe_window_active = false;
			return;
		}
		wait( 0.25 );
	}
	level.za_wipe_window_active = false;
	if ( !maps\mp\gametypes\_zarena::check_team_alive() )
	{
		maps\mp\gametypes\_zarena::finish_match( false, "team_wipe" );
	}
}
