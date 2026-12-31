// Clean-room ZM downs, bleedout, and revives.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_laststand()
{
	precacheString( &"MPUI_BLEEDING_OUT" );
	precacheMenu( "respawnpopupmenurevive" );
	level.zm_laststand_ready = true;
}

player_is_in_laststand()
{
	return isDefined( self.laststand ) && self.laststand;
}

player_laststand()
{
	if ( self player_is_in_laststand() )
	{
		return;
	}
	if ( isDefined( level.game_ended ) && level.game_ended )
	{
		return;
	}
	if ( zm_get_players().size <= 1 )
	{
		self zm_solo_instant_loss();
		return;
	}
	if ( !isDefined( self.downs ) )
	{
		self.downs = 0;
	}
	self.downs = self.downs + 1;
	zm_apply_down_penalty();
	self.laststand = true;
	self.zm_bled_out = false;
	self.health = 1;
	self.ignoreme = false;
	self setDontTarget( true );
	self disableOffhandWeapons();
	self allowAds( false );
	self setStance( "prone" );
	self zm_apply_downed_vision();
	zm_laststand_store_weapons();
	self notify( "player_downed" );
	zm_laststand_start_mode();
}

zm_solo_instant_loss()
{
	if ( !isDefined( self.downs ) )
	{
		self.downs = 0;
	}
	self.downs = self.downs + 1;
	if ( !isDefined( self.deaths ) )
	{
		self.deaths = 0;
	}
	self.deaths = self.deaths + 1;
	self.laststand = false;
	self.zm_bled_out = true;
	self.zm_death_counted = true;
	self zm_apply_downed_vision();
	self thread zm_dismiss_revive_menu();
	self notify( "player_downed" );
	maps\mp\gametypes\_zombiemode::end_game( "all_players_dead" );
}

zm_apply_downed_vision()
{
	self visionSetNakedForPlayer( "cheat_bw", 0.35 );
	self setBlurForPlayer( 6, 0.35 );
}

zm_clear_downed_vision()
{
	restoreVision = "";
	if ( isDefined( level.zm_vision ) && level.zm_vision != "" )
	{
		restoreVision = level.zm_vision;
	}
	self visionSetNakedForPlayer( restoreVision, 0.25 );
	self setBlurForPlayer( 0, 0.25 );
	self zm_destroy_bleedout_hud();
}

zm_destroy_bleedout_hud()
{
	if ( isDefined( self.zm_bleedout_hud ) )
	{
		self.zm_bleedout_hud destroy();
		self.zm_bleedout_hud = undefined;
	}
}

zm_create_bleedout_hud( seconds )
{
	self zm_destroy_bleedout_hud();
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
	hud.hidewheninmenu = false;
	hud.alpha = 1;
	hud.label = &"MPUI_BLEEDING_OUT";
	hud setValue( int( seconds ) );
	self.zm_bleedout_hud = hud;
}

zm_apply_down_penalty()
{
	if ( !isDefined( self.score ) )
	{
		self.score = 0;
	}
	lost = int( self.score * 0.05 );
	if ( lost > 0 )
	{
		lost = int( ( lost + 9 ) / 10 ) * 10;
		if ( lost > self.score )
		{
			lost = self.score;
		}
		self.score = self.score - lost;
		if ( isDefined( self.pers ) )
		{
			self.pers[ "score" ] = self.score;
		}
	}
	self.score_lost_when_downed = lost;
}

zm_laststand_store_weapons()
{
	self.zm_laststand_weapons = [];
	weapons = self getWeaponsListPrimaries();
	if ( isDefined( weapons ) )
	{
		for ( i = 0; i < weapons.size; i++ )
		{
			w = weapons[ i ];
			if ( isDefined( w ) && w != "" && w != "none" )
			{
				rec = spawnStruct();
				rec.name = w;
				rec.clip = self getWeaponAmmoClip( w );
				rec.stock = self getWeaponAmmoStock( w );
				self.zm_laststand_weapons[ self.zm_laststand_weapons.size ] = rec;
			}
		}
	}
	self takeAllWeapons();
	pistol = self.zm_starting_pistol;
	if ( !isDefined( pistol ) || !codol_isWeaponMounted( pistol ) )
	{
		pistol = "m9_mp";
	}
	if ( codol_isWeaponMounted( pistol ) )
	{
		self giveWeapon( pistol );
		self giveMaxAmmo( pistol );
		self switchToWeapon( pistol );
	}
}

zm_revive_token_cap()
{
	cap = int( zm_get_var( "zombie_token_limit", 3 ) );
	if ( cap < 0 )
	{
		cap = 0;
	}
	return cap;
}

zm_revive_tokens_spent()
{
	if ( !isDefined( self.zm_tokens_used ) )
	{
		self.zm_tokens_used = 0;
	}
	return self.zm_tokens_used;
}

zm_revive_tokens_remaining()
{
	cap = zm_revive_token_cap();
	spent = self zm_revive_tokens_spent();
	capLeft = cap - spent;
	if ( capLeft <= 0 )
	{
		return 0;
	}
	inv = self codol_getTokenCount( 50000 );
	if ( !isDefined( inv ) || inv <= 0 )
	{
		return 0;
	}
	if ( inv < capLeft )
	{
		return int( inv );
	}
	return capLeft;
}

zm_push_revive_token_ui()
{
	if ( isDefined( self.isbot ) && self.isbot )
	{
		return;
	}
	cap = zm_revive_token_cap();
	spent = self zm_revive_tokens_spent();
	usable = self zm_revive_tokens_remaining();
	tokInfo = spent + "," + usable + ",0," + cap + ",1,1,1";
	self setClientDvar( "ui_tok_info", tokInfo );
}

zm_laststand_start_mode()
{
	delay = 40.0;
	if ( isDefined( level.zm_rule_profile ) && isDefined( level.zm_rule_profile.bleedout_seconds ) )
	{
		delay = level.zm_rule_profile.bleedout_seconds;
	}
	self.zm_token_consuming = false;
	self thread bleedout_think( delay );
	self thread teammate_revive_think();
	if ( self zm_revive_tokens_remaining() > 0 )
	{
		self zm_push_revive_token_ui();
		if ( !( isDefined( self.isbot ) && self.isbot ) )
		{
			self openMenuNoMouse( "respawnpopupmenurevive" );
		}
		self thread zm_watch_revive_menu_response();
		self thread zm_self_revive_token_watch();
	}
}

zm_watch_revive_menu_response()
{
	self endon( "player_revived" );
	self endon( "laststand_over" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	for ( ;; )
	{
		self waittill( "menuresponse", menu, response );
		if ( !self player_is_in_laststand() )
		{
			return;
		}
		if ( isDefined( response ) && ( response == "use_token" || response == "use_rampage_token" ) )
		{
			self zm_consume_self_revive_token();
			return;
		}
	}
}

zm_self_revive_token_watch()
{
	self endon( "player_revived" );
	self endon( "laststand_over" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	avail = self zm_revive_tokens_remaining();
	if ( avail <= 0 )
	{
		return;
	}
	self iprintln( "Hold USE to consume a Revive Token (" + avail + " left)" );
	holdStart = 0;
	for ( ;; )
	{
		wait( 0.1 );
		if ( !self player_is_in_laststand() )
		{
			return;
		}
		if ( !self useButtonPressed() )
		{
			holdStart = 0;
			continue;
		}
		if ( holdStart == 0 )
		{
			holdStart = getTime();
		}
		if ( getTime() - holdStart < 750 )
		{
			continue;
		}
		holdStart = 0;
		self zm_consume_self_revive_token();
		return;
	}
}

zm_consume_self_revive_token()
{
	if ( isDefined( self.zm_token_consuming ) && self.zm_token_consuming )
	{
		return;
	}
	if ( self zm_revive_tokens_remaining() <= 0 )
	{
		self iprintlnbold( &"ZHUNT_TOKEN_USE_UP" );
		return;
	}
	self.zm_token_consuming = true;
	req_id = self codol_consumeToken( 50000, 1, "zm_self_revive" );
	if ( !isDefined( req_id ) || req_id <= 0 )
	{
		self.zm_token_consuming = false;
		return;
	}
	for ( ;; )
	{
		self waittill( "codol_token_result", got_id, ok, remaining, tx_key );
		if ( got_id == req_id )
		{
			break;
		}
	}
	self.zm_token_consuming = false;
	if ( !ok )
	{
		self iprintlnbold( &"ZHUNT_TOKEN_USE_UP" );
		return;
	}
	if ( !self player_is_in_laststand() )
	{
		self codol_refundToken( tx_key );
		return;
	}
	self.zm_tokens_used = self zm_revive_tokens_spent() + 1;
	self zm_push_revive_token_ui();
	left = self zm_revive_tokens_remaining();
	self iprintlnbold( "Revive Token used (" + left + " left this match)." );
	self revive_success( self );
}

zm_try_team_revive_token()
{
	self endon( "disconnect" );
	level endon( "game_ended" );

	if ( !isDefined( self codol_getTokenCount( 60207 ) ) || self codol_getTokenCount( 60207 ) <= 0 )
	{
		return false;
	}
	req_id = self codol_consumeToken( 60207, 1, "zm_team_revive" );
	if ( !isDefined( req_id ) || req_id <= 0 )
	{
		return false;
	}
	for ( ;; )
	{
		self waittill( "codol_token_result", got_id, ok, remaining, tx_key );
		if ( got_id == req_id )
		{
			break;
		}
	}
	if ( !ok )
	{
		return false;
	}
	revived_any = false;
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isDefined( p ) && p player_is_in_laststand() )
		{
			p revive_success( self );
			revived_any = true;
		}
	}
	if ( !revived_any )
	{
		self codol_refundToken( tx_key );
		return false;
	}
	self iprintlnbold( "Team Revive used (" + remaining + " left)." );
	return true;
}

bleedout_think( delay )
{
	self endon( "player_revived" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );
	remaining = int( delay );
	if ( remaining < 1 )
	{
		remaining = 40;
	}
	self zm_create_bleedout_hud( remaining );
	while ( remaining > 0 )
	{
		if ( !self player_is_in_laststand() )
		{
			self zm_clear_downed_vision();
			return;
		}
		if ( isDefined( self.zm_bleedout_hud ) )
		{
			self.zm_bleedout_hud setValue( remaining );
		}
		wait( 1.0 );
		remaining = remaining - 1;
	}
	self zm_clear_downed_vision();
	if ( !self player_is_in_laststand() )
	{
		return;
	}
	self notify( "bled_out" );
	self laststand_die();
}

laststand_die()
{
	if ( !self player_is_in_laststand() )
	{
		return;
	}
	self.laststand = false;
	self zm_clear_downed_vision();
	self laststandrevive();
	self thread zm_dismiss_revive_menu();

	// Penalize the remaining team for losing a player.
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( p == self || !zm_player_valid( p ) )
		{
			continue;
		}
		lost = int( p.score * 0.10 );
		if ( lost > 0 )
		{
			lost = int( ( lost + 9 ) / 10 ) * 10;
			if ( lost > p.score )
			{
				lost = p.score;
			}
			p.score = p.score - lost;
			if ( isDefined( p.pers ) )
			{
				p.pers[ "score" ] = p.score;
			}
		}
	}

	self.ignoreme = false;
	self setDontTarget( false );
	self.zm_bled_out = true;
	self.zm_death_counted = true;
	if ( !isDefined( self.deaths ) )
	{
		self.deaths = 0;
	}
	self.deaths = self.deaths + 1;
	self clear_laststand_perks();
	maps\mp\gametypes\_zombiemode::check_all_dead();
	if ( level.game_ended )
	{
		self notify( "laststand_over" );
		return;
	}
	self notify( "laststand_over" );
	level notify( "player_bled_out", self );
	self suicide();
}

teammate_revive_think()
{
	self endon( "player_revived" );
	self endon( "laststand_over" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );
	progressMs = 0;
	lastMs = getTime();
	for ( ;; )
	{
		wait( 0.1 );
		now = getTime();
		dt = now - lastMs;
		lastMs = now;
		if ( !self player_is_in_laststand() )
		{
			return;
		}
		players = zm_get_valid_players();
		reviver = undefined;
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( p == self )
			{
				continue;
			}
			if ( distanceSquared( p.origin, self.origin ) > 5625 )
			{
				continue;
			}
			if ( !p useButtonPressed() )
			{
				continue;
			}
			reviver = p;
			break;
		}
		if ( !isDefined( reviver ) )
		{
			progressMs = 0;
			continue;
		}
		progressMs = progressMs + dt;
		neededMs = 3000;
		if ( isDefined( reviver.zm_perks ) && isDefined( reviver.zm_perks[ "specialty_quickrevive" ] ) && reviver.zm_perks[ "specialty_quickrevive" ] )
		{
			neededMs = 1500;
		}
		if ( progressMs >= neededMs )
		{
			self revive_success( reviver );
			return;
		}
	}
}

revive_success( reviver )
{
	if ( !self player_is_in_laststand() )
	{
		return;
	}
	self.laststand = false;
	self.zm_bled_out = false;
	self.ignoreme = false;
	self setDontTarget( false );
	self zm_clear_downed_vision();
	self laststandrevive();
	self thread zm_dismiss_revive_menu();
	self.health = self.maxhealth;
	if ( isDefined( self.zm_laststand_weapons ) )
	{
		// Remove the temporary downed pistol before restoring saved weapons so downs never stack inventory.
		self takeAllWeapons();
		for ( i = 0; i < self.zm_laststand_weapons.size; i++ )
		{
			rec = self.zm_laststand_weapons[ i ];
			if ( isDefined( rec ) && isDefined( rec.name ) && codol_isWeaponMounted( rec.name ) )
			{
				self giveWeapon( rec.name );
				self setWeaponAmmoClip( rec.name, rec.clip );
				self setWeaponAmmoStock( rec.name, rec.stock );
			}
		}
		self.zm_laststand_weapons = undefined;
	}
	self enableOffhandWeapons();
	self allowAds( true );
	self setStance( "stand" );

	if ( isDefined( reviver ) && reviver != self )
	{
		pts = 0;
		if ( isDefined( self.score_lost_when_downed ) )
		{
			pts = self.score_lost_when_downed;
		}
		reviver maps\mp\gametypes\_zm_score::add_points( pts * 2 );
		if ( !isDefined( reviver.revives ) )
		{
			reviver.revives = 0;
		}
		reviver.revives = reviver.revives + 1;
		self.score_lost_when_downed = 0;
		reviver iprintlnbold( "Revived " + self.name );
	}
	else
	{
		self iprintlnbold( "You are back up!" );
	}
	self notify( "player_revived", reviver );
	self notify( "laststand_over" );
}

zm_dismiss_revive_menu()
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

clear_laststand_perks()
{
	if ( isDefined( self.zm_perks ) )
	{
		if ( isDefined( self.zm_perks[ "specialty_armorvest" ] ) && self.zm_perks[ "specialty_armorvest" ] )
		{
			self.maxhealth = 100;
			self.health = 100;
		}
		if ( isDefined( self.zm_perks[ "specialty_fastreload" ] ) && self.zm_perks[ "specialty_fastreload" ] )
		{
			self setAbilityModifierValue( "modReloadSpeedScale", 1 );
		}
		if ( isDefined( self.zm_perks[ "specialty_rof" ] ) && self.zm_perks[ "specialty_rof" ] )
		{
			self setAbilityModifierValue( "modRateOfFire", 1 );
		}
	}
	self.zm_perks = [];
	self.num_perks = 0;
	self.zm_barrier_reward = 0;
}
