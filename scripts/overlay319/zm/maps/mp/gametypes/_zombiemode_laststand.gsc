// zm downs, bleedout and revive.
//
// Port of T5's maps\_laststand.gsc (1,028 lines) plus the zombies-specific
// overrides in maps\_zombiemode.gsc:2140 player_laststand, :2025
// player_revive_monitor, :4818 wait_and_revive and :4700 the all-down rule.
//
// TAKEN, by T5 function (maps\_laststand.gsc unless noted):
//   player_is_in_laststand        :45
//   player_num_in_laststand       :51
//   player_all_players_in_laststand :68
//   PlayerLastStand               :80    -- the downs counter, the health-to-1
//                                           clamp, the revive trigger, the
//                                           weapon strip, the pistol, the
//                                           ignoreme flag and the bleedout.
//   laststand_disable_player_weapons :201
//   laststand_enable_player_weapons  :271
//   laststand_give_pistol         :326
//   Laststand_Bleedout            :366
//   revive_trigger_spawn          :431
//   revive_trigger_think          :452
//   revive_give_back_weapons      :529
//   can_revive                    :556   -- alive, not down, touching the
//                                           trigger, facing, sight and bullet
//                                           traces.
//   is_reviving                   :619
//   is_facing                     :627   -- getPlayerAngles, dot > 0.9.
//   revive_do_revive              :643   -- 3 s, halved by Quick Revive; the
//                                           reviver's progress bar and text,
//                                           the revivee's "being revived".
//   revive_success                :833
//   revive_hud_think / fadeReviveMessageOver :907/:961 -- the teammates'
//                                           "player down" notice.
//   _zombiemode.gsc:779            revive_trigger_radius 75.
//   _zombiemode.gsc:2025 player_revive_monitor -- the reviver is paid back
//                                           exactly what the downed player
//                                           lost (score_lost_when_downed).
//   _zombiemode.gsc:2140 player_laststand -- the points penalty, the offhand
//                                           disable, the perk teardown notify.
// CoDOL uses the inventory revive-token panel throughout the bleed-out
// window. T5's solo Quick Revive extra life/10 s auto revive is not used.
//
// THE DOWN ITSELF IS THE ENGINE'S.  C1 ability bit 23 (modPistolDeath) is
// published for every zm player (src/codol/player/codol_perk_runtime.c), so a
// lethal hit enters the native last stand: ps.pm_type 7, the 500 ms damage
// grace window, and Callback_PlayerLastStand -> player_laststand() here.
// revive_success calls laststandrevive(), which clears it again
// (src/codol/script/codol_script_laststand.c).
//
// WHY THE PROMPT IS FORCED, NOT A TRIGGER HINT.  T5's revive trigger is a
// trigger_radius whose hint string the T5 engine draws.  The retained cursor
// hint scan here (Player_UpdateCursorHints, src/asmsource/_player_use_mp.asm)
// only offers use triggers and usable entities, never a trigger_radius (the
// same finding _zombiemode_blockers.gsc records for the window repair), so the
// old setHintString on the revive trigger never reached any client: nobody
// near a downed teammate was told they could revive him.  The prompt is now
// pushed to each player who can revive through forceUseHintOn
// (src/codol/script/codol_script_usehint.c), exactly while can_revive holds.
//
// C1 DATA OVER T5 NAMES.  T5's GAME_* revive strings and syrette_sp are not
// in C1's zm data:
//   * prompt   &"SCRIPT_COOP_REVIVE"  "Hold [{+activate}] to revive"
//   * reviver  &"SCRIPT_COOP_REVIVING" "Reviving..."
//   * downed   &"SCRIPT_COOP_BLEEDING_OUT" "Bleeding Out"
//   * others   &"SCRIPT_COOP_BLEEDING_OUT_PARTNER" "Partner Down"
//     (all four in localized_common_gametype_zm, the zm gametype zone)
//   * revivee  &"MPUI_BEING_REVIVED"  (localized_code_post_gfx_mp)
//   * icons    waypoint_last_stand_localized while waiting, waypoint_revive
//              while being revived; bars progress_bar_bg /
//              progress_bar_fill (common_mp): all startup zones.
//   * voice    <character>_whilerevivingteammate (localized_common_gametype_zm;
//              lb / danby / hh / lg, column 1 of mp/cyborgclasstable.csv).
//   syrette_sp ships in common_gametype_zm but is not in the zm weapon window
//   (docs/CODOL_CATEGORY_WEAPON_WINDOW_20260917.md), so the reviver's weapon
//   is lowered with disableWeapons for the hold instead, as C1's own
//   multiplayer revive does (maps/mp/gametypes/_damage.gsc useHoldThink).

#include maps\mp\gametypes\_zombiemode_utility;

REVIVE_BAR_WIDTH = 120;
REVIVE_BAR_HEIGHT = 9;
ROSTER_TABLE = "mp/cyborgclasstable.csv";
REVIVE_TOKEN_MENU = "respawnpopupmenurevive";
REVIVE_TOKEN_HOLD_MSEC = 650;
REVIVE_TOKEN_PROTECTION_MSEC = 5000;
RAMPAGE_TOKEN_PROTECTION_MSEC = 15000;

init()
{
	set_zombie_var( "zombie_bleedout_time", 45 );
	set_zombie_var( "zombie_revive_time", 3 );
	set_zombie_var( "zombie_revive_trigger_radius", 75 );
	set_zombie_var( "zombie_token_limit", 99 );
	if ( isDefined( level.zm_rule_profile ) )
		level.zombie_vars[ "zombie_bleedout_time" ] = level.zm_rule_profile.bleedout_seconds;
	precacheMenu( REVIVE_TOKEN_MENU );
	precacheString( &"MPUI_BLEEDING_OUT" );
	precacheString( &"MPUI_GAME_OVER_IN" );
	precacheString( &"MPUI_RAMPAGE_TOKEN" );
	precacheString( &"SPLASHES_CYBORG_TOKEN_SELF_REVIVE" );
	precacheString( &"SPLASHES_CYBORG_TOKEN_SELF_REVIVE_DESC" );
	precacheShader( "damage_feedback_endgame" );

	precacheString( &"SCRIPT_COOP_REVIVE" );
	precacheString( &"SCRIPT_COOP_REVIVING" );
	precacheString( &"SCRIPT_COOP_BLEEDING_OUT" );
	precacheString( &"SCRIPT_COOP_BLEEDING_OUT_PARTNER" );
	precacheString( &"MPUI_BEING_REVIVED" );
	precacheShader( "waypoint_last_stand_localized" );
	precacheShader( "waypoint_revive" );
	precacheShader( "progress_bar_bg" );
	precacheShader( "progress_bar_fill" );

	// T5 _zombiemode.gsc:653. Keep the starting pistol as the fallback for
	// players whose equipped backpack has no pistol.
	if ( !isDefined( level.laststandpistol ) )
		level.laststandpistol = level.zombie_start_weapon;

	level thread revive_hint_think();
}

// T5 :45.
player_is_in_laststand()
{
	return is_true( self.laststand );
}

// T5 :51.
player_num_in_laststand()
{
	players = getPlayers();
	num = 0;
	for ( i = 0; i < players.size; i++ )
	{
		if ( players[ i ] player_is_in_laststand() )
			num++;
	}
	return num;
}

// T5 :68.
player_all_players_in_laststand()
{
	players = getPlayers();
	if ( players.size < 1 )
		return false;

	for ( i = 0; i < players.size; i++ )
	{
		if ( !players[ i ] player_is_in_laststand() && isAlive( players[ i ] ) )
			return false;
	}
	return true;
}

// T5 :80 PlayerLastStand + _zombiemode.gsc:2140 player_laststand.
player_laststand()
{
	if ( self player_is_in_laststand() )
		return;

	if ( !isDefined( self.downs ) )
		self.downs = 0;
	self.downs++;

	self.laststand = true;
	self.health = 1;

	// A solo player keeps the same bleed-out window for a revive token.
	players = getPlayers();
	solo = players.size == 1;

	// _zombiemode.gsc:2172 -- the downed player pays penalty_downed and
	// remembers it in score_lost_when_downed for the reviver.
	self maps\mp\gametypes\_zombiemode_score::player_downed_penalty();

	// _zombiemode.gsc:2176.
	self disableOffhandWeapons();

	self maps\mp\gametypes\_zombiemode_movement::allow_sprint( false );
	// PM_LASTSTAND already prevents jumping. The retained allowJump builtin
	// writes IW3 bit 0x80000, which C1 uses to suppress remote-control input.
	self allowAds( false );
	// C1's last-stand stance already applies the native 0.2 crawl scale.
	// A second 0.15 session multiplier reduces it to 0.03 of normal speed.
	self maps\mp\gametypes\_zombiemode_movement::set_move_speed_scale( 1 );
	self setStance( "prone" );

	// T5 :149 -- the AI stops caring about a downed player.
	// self.ignoreme is a plain SCRIPT variable here: no native field reads
	// it, so on its own zombies keep mobbing a downed player. setDontTarget
	// is the registered sentient method (codol_sentient.cpp:845) and
	// dontTarget IS honoured by the native acquisition pass, so the two are
	// paired. T5 gets the same effect through is_player_valid(p, true),
	// which drops last-stand players inside find_flesh.
	self.ignoreme = true;
	self setDontTarget( true );

	self laststand_disable_player_weapons();
	self laststand_give_pistol();

	// Anything that ends this down (revive, bleed-out, death, disconnect)
	// raises "laststand_over"; the HUD and the prompts are torn down there.
	self thread laststand_end_relay( "death" );
	self thread laststand_end_relay( "disconnect" );
	self thread laststand_end_cleanup();

	if ( !solo )
	{
		self revive_trigger_spawn();
		self thread laststand_partner_hud();
	}

	// Drinks and legacy lives must not bypass the inventory-backed panel.
	time = level.zombie_vars[ "zombie_bleedout_time" ];
	self laststand_self_hud( &"SCRIPT_COOP_BLEEDING_OUT", time, false );
	self thread laststand_bleedout( time );
	self thread revive_token_think();
	if ( solo && isDefined( level.zm_rule_profile ) &&
		level.zm_rule_profile.solo_end_display_seconds > 0 )
		self thread laststand_solo_warning();

	codolprintln( "CoDOL zm laststand: " + self.name + " down #" + self.downs + " (players " + players.size +
		", spare lives " + diag_val( self.pers[ "lives" ] ) + ", lost " + diag_val( self.score_lost_when_downed ) + ")" );

	// Every perk_think and every drink is waiting on this.
	self notify( "player_downed" );

	checkForAllDead();
}

// V13 confirms a second countdown, not what happens when it reaches zero:
// B revives before expiry. Do not replace the existing terminal/bleedout rule
// with a guessed 30-second defeat. The observed warning has its own lifetime.
laststand_solo_warning()
{
	self endon( "laststand_over" );
	self endon( "disconnect" );
	self laststand_solo_warning_destroy();
	seconds = level.zm_rule_profile.solo_end_display_seconds;
	self.zm_solo_end_deadline = getTime() + seconds * 1000;
	self.zm_solo_end_timer = self revive_text_create( -100, "" );
	self.zm_solo_end_timer.label = &"MPUI_GAME_OVER_IN";
	self.zm_solo_end_timer.hidewheninmenu = false;
	self.zm_solo_end_timer setTimer( seconds );
	while ( getTime() < self.zm_solo_end_deadline && !level.gameEnded )
		wait( 0.05 );
	self laststand_solo_warning_destroy();
}

laststand_solo_warning_destroy()
{
	if ( isDefined( self.zm_solo_end_timer ) )
		self.zm_solo_end_timer destroy();
	self.zm_solo_end_timer = undefined;
	self.zm_solo_end_deadline = undefined;
}

// The build164 menu reads spent, ordinary owned, rampage owned, limit,
// ordinary buy, rampage buy and rampage support from ui_tok_info.
revive_token_refresh_panel()
{
	count = self codol_zmReviveToken( 0, self.downs );
	rampage_count = self codol_zmReviveToken( 3, self.downs );
	if ( count < 0 || rampage_count < 0 )
		return;
	if ( is_true( self.zm_token_panel_open ) && count == self.zm_token_owned &&
		rampage_count == self.zm_rampage_token_owned )
		return;
	self.zm_token_owned = count;
	self.zm_rampage_token_owned = rampage_count;
	limit = level.zombie_vars[ "zombie_token_limit" ];
	can_buy = int( self.zm_tokens_spent < limit );
	self setClientDvar( "ui_tok_info", self.zm_tokens_spent + "," + count + "," + rampage_count + "," +
		limit + "," + can_buy + "," + can_buy + ",1" );
	if ( !is_true( self.zm_token_panel_open ) )
	{
		self setClientDvar( "ui_allow_ingamepurchase", 1 );
		self openMenuNoMouse( REVIVE_TOKEN_MENU );
		self.zm_token_panel_open = true;
	}
}

revive_token_panel_destroy()
{
	if ( is_true( self.zm_token_panel_open ) )
	{
		self closeMenu( REVIVE_TOKEN_MENU );
		self setClientDvar( "ui_tok_info", "0,0,0,0,0,0,0" );
		self setClientDvar( "ui_allow_ingamepurchase", 0 );
	}
	self.zm_token_panel_open = false;
	self.zm_token_checkout = 0;
	self.zm_token_menu_requested = 0;
}

revive_token_menu_response()
{
	self endon( "laststand_over" );
	self endon( "disconnect" );
	while ( true )
	{
		self waittill( "menuresponse", menu, response );
		if ( menu != REVIVE_TOKEN_MENU || !is_true( self.zm_token_panel_open ) ||
			is_true( self.zm_token_pending ) || self.bleedout_time <= 0 )
			continue;

		if ( self.zm_token_checkout != 0 )
		{
			if ( response == "cancelPurchase" )
				self.zm_token_checkout = 0;
			else if ( response.size > 12 && getSubStr( response, 0, 12 ) == "purchaseSku_" )
				self revive_token_purchase( response );
			continue;
		}
		if ( response == "use_token" && is_true( self.zm_token_use_ready ) && self.zm_token_owned > 0 )
			self.zm_token_menu_requested = 50000;
		else if ( response == "use_rampage_token" && is_true( self.zm_rampage_use_ready ) && self.zm_rampage_token_owned > 0 )
			self.zm_token_menu_requested = 50008;
	}
}

revive_token_purchase( response )
{
	sku = revive_token_purchase_sku( response );
	// The market validates the SKU and owns prices, balance and inventory.
	// Refuse a rampage SKU in the ordinary checkout, or vice versa.
	rampage = sku == 48 || sku == 49 || sku == 24231;
	result = -1;
	if ( sku > 0 && rampage == ( self.zm_token_checkout == 50008 ) )
	{
		result = self codol_zmReviveToken( 6, self.downs, sku );
		while ( result == 0 )
		{
			wait( 0.05 );
			result = self codol_zmReviveToken( 7, self.downs, sku );
		}
	}
	self.zm_token_checkout = 0;
	if ( result == 1 )
	{
		// The committed quantity is cached before the transaction reply. The
		// client reads ui_tok_info as soon as its success handler runs.
		self revive_token_refresh_panel();
		codolprintln( "CoDOL zm token: purchased down " + self.downs + " sku " + sku );
	}
	self reviveTokenUi( int( result == 1 ) );
}

revive_token_purchase_sku( response )
{
	// The client sends the decimal SKU with no leading zeros. Limit the
	// conversion to nine digits so it fits a signed script integer.
	if ( response.size > 21 || getSubStr( response, 12, 13 ) == "0" )
		return 0;
	for ( i = 12; i < response.size; i++ )
	{
		if ( !isSubStr( "0123456789", getSubStr( response, i, i + 1 ) ) )
			return 0;
	}
	return int( getSubStr( response, 12, response.size ) );
}

revive_token_think()
{
	self endon( "laststand_over" );
	self endon( "disconnect" );
	if ( !isDefined( self.zm_tokens_spent ) )
		self.zm_tokens_spent = 0;
	self.zm_token_pending = false;
	self.zm_token_panel_open = false;
	self.zm_token_checkout = 0;
	self thread revive_token_menu_response();
	while ( true )
	{
		// A held key cannot buy again or redeem the new coin until released.
		self.zm_token_use_ready = false;
		self.zm_rampage_use_ready = false;
		self.zm_token_menu_requested = 0;
		held_since = -1;
		rampage_held_since = -1;
		selected = 0;
		while ( selected == 0 )
		{
			self revive_token_refresh_panel();
			if ( !is_true( self.zm_token_panel_open ) || self.zm_token_checkout != 0 ||
				self.zm_tokens_spent >= level.zombie_vars[ "zombie_token_limit" ] || self.bleedout_time <= 0 )
			{
				wait( 0.05 );
				continue;
			}
			use_pressed = self useButtonPressed();
			frag_pressed = self fragButtonPressed();
			if ( !use_pressed )
			{
				self.zm_token_use_ready = true;
				held_since = -1;
			}
			else if ( self.zm_token_use_ready && held_since < 0 )
				held_since = getTime();
			if ( !frag_pressed )
			{
				self.zm_rampage_use_ready = true;
				rampage_held_since = -1;
			}
			else if ( self.zm_rampage_use_ready && rampage_held_since < 0 )
				rampage_held_since = getTime();
			if ( self.zm_token_menu_requested != 0 )
				selected = self.zm_token_menu_requested;
			else if ( held_since >= 0 && getTime() - held_since >= REVIVE_TOKEN_HOLD_MSEC )
				selected = 50000;
			else if ( rampage_held_since >= 0 && getTime() - rampage_held_since >= REVIVE_TOKEN_HOLD_MSEC )
				selected = 50008;
			if ( selected == 0 )
				wait( 0.05 );
		}

		rampage = selected == 50008;
		owned = self.zm_token_owned;
		if ( rampage )
			owned = self.zm_rampage_token_owned;
		if ( owned <= 0 )
		{
			self.zm_token_checkout = selected;
			self reviveTokenUi( 2 + int( rampage ) );
			continue;
		}
		if ( isDefined( self.revivetrigger ) && is_true( self.revivetrigger.beingRevived ) )
			continue;
		self.zm_token_pending = true;
		operation = 1 + 3 * int( rampage );
		result = self codol_zmReviveToken( operation, self.downs );
		while ( result == 0 )
		{
			wait( 0.05 );
			result = self codol_zmReviveToken( operation + 1, self.downs );
		}
		if ( result == 1 )
		{
			self.zm_tokens_spent++;
			codolprintln( "CoDOL zm token: committed down " + self.downs + " item " + selected );
			self thread revive_success( self, true, rampage );
			return;
		}
		self.zm_token_pending = false;
	}
}
laststand_end_relay( msg )
{
	self endon( "laststand_over" );
	self waittill( msg );
	self notify( "laststand_over" );
}

laststand_end_cleanup()
{
	self waittill( "laststand_over" );

	self laststand_hud_destroy();

	// Prompts aimed at this player go with him.
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ].zm_revive_hint_target ) && players[ i ].zm_revive_hint_target == self )
			players[ i ] revive_hint_set( undefined );
	}

	if ( isDefined( self.revivetrigger ) )
	{
		self.revivetrigger delete();
		self.revivetrigger = undefined;
	}
}

// T5 :201.  The downed player keeps nothing but the last-stand pistol.
is_transient_action_weapon( weapon )
{
	if ( !isDefined( weapon ) || weapon == "" || weapon == "none" )
		return true;
	if ( weapon == "zombie_knuckle_crack" || weapon == "defaultknife_mp" || weapon == "syrette_sp" )
		return true;
	return getSubStr( weapon, 0, 19 ) == "zombie_perk_bottle_";
}

laststand_disable_player_weapons()
{
	self.laststand_weapons = [];
	self.laststand_weapon_ammo = [];
	current = self getCurrentWeapon();
	if ( is_transient_action_weapon( current ) )
		current = undefined;
	self.laststand_weapon_current = current;

	weapons = self getWeaponsListPrimaries();
	for ( i = 0; i < weapons.size; i++ )
	{
		if ( is_transient_action_weapon( weapons[ i ] ) )
			continue;
		self.laststand_weapons[ self.laststand_weapons.size ] = weapons[ i ];
		self laststand_save_weapon_ammo( weapons[ i ] );
		alternate = weaponAltWeaponName( weapons[ i ] );
		if ( alternate != "none" && alternate != weapons[ i ] )
			self laststand_save_weapon_ammo( alternate );
	}
	// Capture every pool before taking any weapon: carried guns may share stock.
	for ( i = 0; i < weapons.size; i++ )
		self takeWeapon( weapons[ i ] );
	if ( self hasWeapon( "zombie_knuckle_crack" ) )
		self takeWeapon( "zombie_knuckle_crack" );
}

laststand_save_weapon_ammo( weapon )
{
	ammo = spawnStruct();
	ammo.clip = self getWeaponAmmoClip( weapon );
	ammo.clip_left = self getWeaponAmmoClip( weapon, "left" );
	ammo.stock = self getWeaponAmmoStock( weapon );
	self.laststand_weapon_ammo[ weapon ] = ammo;
}

laststand_restore_weapon_ammo( weapon )
{
	if ( !isDefined( self.laststand_weapon_ammo ) || !isDefined( self.laststand_weapon_ammo[ weapon ] ) )
		return;
	ammo = self.laststand_weapon_ammo[ weapon ];
	self setWeaponAmmoClip( weapon, ammo.clip );
	self setWeaponAmmoClip( weapon, ammo.clip_left, "left" );
	self setWeaponAmmoStock( weapon, ammo.stock );
}

// T5 :271 / :529 revive_give_back_weapons.
laststand_enable_player_weapons()
{
	if ( isDefined( self.laststand_pistol ) && self hasWeapon( self.laststand_pistol ) )
	{
		// Only take it back when it was not the player's own gun to begin
		// with; T5 makes the same distinction at :539.
		keep = false;
		if ( isDefined( self.laststand_weapons ) )
		{
			for ( i = 0; i < self.laststand_weapons.size; i++ )
			{
				if ( self.laststand_weapons[ i ] == self.laststand_pistol )
					keep = true;
			}
		}

		if ( !keep )
			self takeWeapon( self.laststand_pistol );
	}

	if ( isDefined( self.laststand_weapons ) )
	{
		for ( i = 0; i < self.laststand_weapons.size; i++ )
			self giveWeapon( self.laststand_weapons[ i ] );
		// Finish all grants before restoring shared ammo pools. The temporary
		// downed pistol must not carry its full ammunition into the saved loadout.
		for ( i = 0; i < self.laststand_weapons.size; i++ )
		{
			weapon = self.laststand_weapons[ i ];
			self laststand_restore_weapon_ammo( weapon );
			alternate = weaponAltWeaponName( weapon );
			if ( alternate != "none" && alternate != weapon )
				self laststand_restore_weapon_ammo( alternate );
		}
	}

	switch_target = self laststand_pick_restore_weapon();
	if ( isDefined( switch_target ) )
		self switchToWeapon( switch_target );

	self.laststand_weapons = undefined;
	self.laststand_weapon_ammo = undefined;
	self.laststand_weapon_current = undefined;
	self.laststand_pistol = undefined;
}

laststand_pick_restore_weapon()
{
	if ( isDefined( self.laststand_weapon_current ) && self.laststand_weapon_current != "none" &&
		self hasWeapon( self.laststand_weapon_current ) )
		return self.laststand_weapon_current;
	if ( isDefined( self.laststand_weapons ) )
	{
		for ( i = 0; i < self.laststand_weapons.size; i++ )
		{
			if ( self hasWeapon( self.laststand_weapons[ i ] ) )
				return self.laststand_weapons[ i ];
		}
	}
	primaries = self getWeaponsListPrimaries();
	if ( primaries.size > 0 )
		return primaries[ 0 ];
	return undefined;
}

// T5 :326.
laststand_give_pistol()
{
	// These are the exact recipes granted by the equipped backpack, including
	// attachments/camo. A pending combat menu choice applies only on respawn.
	pistol = level.laststandpistol;
	if ( isDefined( self.secondaryWeapon ) && self.secondaryWeapon != "none" &&
		weaponClass( self.secondaryWeapon ) == "pistol" )
		pistol = self.secondaryWeapon;
	else if ( isDefined( self.primaryWeapon ) && self.primaryWeapon != "none" &&
		weaponClass( self.primaryWeapon ) == "pistol" )
		pistol = self.primaryWeapon;

	self.laststand_pistol = pistol;
	if ( !isDefined( pistol ) )
		return;

	if ( !self hasWeapon( pistol ) )
		self giveWeapon( pistol );

	self giveMaxAmmo( pistol );
	self switchToWeapon( pistol );
}

// T5 :366.
laststand_bleedout( delay )
{
	self endon( "player_revived" );
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "laststand_over" );
	level endon( "end_game" );

	self.bleedout_time = delay;
	// The no-spare-life solo case starts inside the native lethal-hit
	// callback.  Let that callback unwind before forcing the death transition.
	if ( delay <= 0 )
		wait( 0.05 );

	while ( self.bleedout_time > 0 )
	{
		wait( 1 );
		self.bleedout_time -= 1;
		if ( is_true( self.zm_laststand_countdown ) && isDefined( self.zm_laststand_text ) )
			self.zm_laststand_text setValue( self.bleedout_time );
	}

	// T5 :404 -- do not bleed out mid-revive.
	while ( isDefined( self.revivetrigger ) && is_true( self.revivetrigger.beingRevived ) )
		wait( 0.1 );
	// Resolve a coin spend already requested before the countdown hit zero.
	// A successful revive ends this thread via player_revived.
	while ( is_true( self.zm_token_pending ) )
		wait( 0.05 );

	self notify( "bled_out" );

	// An uncommitted coin cannot revive a player after the bleed-out window.
	self laststand_die();
}

laststand_die()
{
	if ( !self player_is_in_laststand() || level.gameEnded )
		return;

	codolprintln( "CoDOL zm laststand: " + self.name + " bled out" );

	self.laststand = false;
	self laststandrevive();
	self notify( "laststand_over" );

	// The other players are penalised for not reviving.  T5
	// _zombiemode_score.gsc:222, from zombify_player.
	self maps\mp\gametypes\_zombiemode_score::player_died_penalty();

	self.ignoreme = false;
	self setDontTarget( false );
	// codoMP_319: the engine refuses this kill when the client has no server DObj ("CoDOL player_die refused:
	// ... gate missing server DObj", live 2026-11-19).  The player then stood up again with a full bleed-out behind
	// them and the game never ended.  Mark the bleed-out ourselves so checkForAllDead counts them as dead.
	self.zm_bled_out = true;
	// Resolve the team-wipe check before suicide: in solo this ends the match
	// immediately (the old order left the player at health 1 after a rejected
	// player_die and the round loop continued with the revive panel open).
	self checkForAllDead();
	if ( level.gameEnded )
		return;
	self suicide();
	if ( isAlive( self ) && self.sessionstate != "spectator" )
	{
		self.zm_spawn_ready = false;
		self.deaths++;
		self thread maps\mp\gametypes\_zombiemode::respawnPlayer();
	}

	level notify( "player_bled_out", self );
	level thread bled_out_all_dead_check();
}

// One frame after the bleed-out, so a kill that did go through has finished its own all-dead check first.
bled_out_all_dead_check()
{
	wait( 0.1 );
	checkForAllDead();
}

// T5 :431.  The trigger is the revive volume (can_revive's isTouching, and
// in_revive_trigger for the window repair); its hint is never drawn, see the
// header.
revive_trigger_spawn()
{
	radius = level.zombie_vars[ "zombie_revive_trigger_radius" ];

	self.revivetrigger = spawn( "trigger_radius", self.origin, 0, radius, radius );
	self.revivetrigger enableLinkTo();
	self.revivetrigger linkTo( self );
	self.revivetrigger.beingRevived = 0;
	self.revivetrigger.createtime = getTime();

	self thread revive_trigger_think();
}

// T5 :452.  self is the downed player.
revive_trigger_think()
{
	self endon( "disconnect" );
	self endon( "player_revived" );
	self endon( "bled_out" );
	self endon( "laststand_over" );

	for ( ;; )
	{
		wait( 0.05 );

		if ( !isDefined( self.revivetrigger ) )
			return;

		players = getPlayers();
		for ( i = 0; i < players.size; i++ )
		{
			reviver = players[ i ];
			if ( !reviver is_reviving( self ) )
				continue;
			if ( isDefined( reviver.zm_reviving ) )
				continue;

			revived = self revive_attempt( reviver );
			if ( revived )
			{
				self thread revive_success( reviver );
				return;
			}
		}
	}
}

// One hold.  The reviver's half runs in his own thread, so either player
// leaving or going down mid-hold cleans up only what belongs to him.
revive_attempt( reviver )
{
	revive_time = level.zombie_vars[ "zombie_revive_time" ];
	if ( reviver maps\mp\gametypes\_zombiemode_perks::has_perk( "specialty_quickrevive" ) )
		revive_time = revive_time / 2;
	revive_time = reviver maps\mp\gametypes\_zombiemode_loadoutperks::revive_time( revive_time );

	reviver.zm_reviving = self;
	self.zm_revive_result = false;
	self.revivetrigger.beingRevived = 1;

	codolprintln( "CoDOL zm laststand: " + reviver.name + " reviving " + self.name + " (" + revive_time + " s)" );

	self laststand_partner_icons_update();
	self laststand_being_revived_hud( revive_time );
	reviver thread revive_do_revive( self, revive_time );

	while ( isDefined( reviver ) && isDefined( reviver.zm_reviving ) )
		wait( 0.05 );

	self laststand_being_revived_hud_destroy();
	if ( isDefined( self.revivetrigger ) )
		self.revivetrigger.beingRevived = 0;
	self laststand_partner_icons_update();

	if ( !self.zm_revive_result )
		codolprintln( "CoDOL zm laststand: revive of " + self.name + " cancelled" );

	return self.zm_revive_result;
}

// T5 :643.  self is the reviver.
revive_do_revive( revivee, revive_time )
{
	self endon( "disconnect" );

	self revive_hint_set( undefined );
	self disableWeapons();
	self revive_vox();

	bar = self revive_bar_create( -61 );
	bar revive_bar_fill( 0, 1, revive_time );
	text = self revive_text_create( -75, &"SCRIPT_COOP_REVIVING" );

	timer = 0;
	revived = false;
	for ( ;; )
	{
		wait( 0.05 );
		if ( !isDefined( revivee ) || !revivee player_is_in_laststand() )
			break;
		if ( !self is_reviving( revivee ) )
			break;

		timer += 0.05;
		if ( timer >= revive_time )
		{
			revived = true;
			break;
		}
	}

	bar revive_bar_destroy();
	if ( isDefined( text ) )
		text destroy();

	// T5 revive_give_back_weapons; also when he went down mid-hold, or his
	// last-stand pistol would stay lowered.
	self enableWeapons();

	if ( isDefined( revivee ) )
		revivee.zm_revive_result = revived;
	self.zm_reviving = undefined;
}

// T5 :556.  revivee is the downed player.
can_revive( revivee )
{
	if ( !isDefined( revivee ) || !isDefined( revivee.revivetrigger ) )
		return false;
	if ( is_true( revivee.zm_token_pending ) )
		return false;

	if ( self == revivee )
		return false;

	if ( !is_player_valid( self ) )
		return false;

	// The perk bottle is in his hands (T5 makes the same exclusion through
	// the syrette swap, :494).
	if ( is_true( self.is_drinking ) )
		return false;

	if ( !self isTouching( revivee.revivetrigger ) )
		return false;

	if ( !self is_facing( revivee ) )
		return false;

	if ( !sightTracePassed( self.origin + ( 0, 0, 50 ), revivee.origin + ( 0, 0, 30 ), false, undefined ) )
		return false;

	// T5 :608 -- no reviving through a wall.
	if ( !bulletTracePassed( self.origin + ( 0, 0, 50 ), revivee.origin + ( 0, 0, 30 ), false, undefined ) )
		return false;

	return true;
}

// T5 :619.
is_reviving( revivee )
{
	return self can_revive( revivee ) && self useButtonPressed();
}

// T5 :627 -- a ~52-degree cone.
is_facing( facee )
{
	forward = anglesToForward( self getPlayerAngles() );
	to_facee = facee.origin - self.origin;

	forward = vectorNormalize( ( forward[ 0 ], forward[ 1 ], 0 ) );
	to_facee = vectorNormalize( ( to_facee[ 0 ], to_facee[ 1 ], 0 ) );

	return vectorDot( forward, to_facee ) > 0.9;
}

// T5 :833 + _zombiemode.gsc:2025 player_revive_monitor. A coin passes self
// as the reviver, while a power-up may omit the reviver.
revive_success( reviver, used_token, used_rampage_token )
{
	if ( !self player_is_in_laststand() )
		return;
	if ( is_true( self.zm_token_pending ) && ( !isDefined( reviver ) || reviver != self ) )
		return;
	self.zm_token_pending = false;
	self.zm_bled_out = false;
	self.is_drinking = false;
	self enableWeaponSwitch();
	self.laststand = false;
	self.ignoreme = false;
	self setDontTarget( false );

	// See the header: clears the engine's last stand.
	self laststandrevive();

	self.health = self.maxhealth;
	if ( isDefined( used_token ) && used_token )
		self thread revive_token_feedback( used_rampage_token );

	self maps\mp\gametypes\_zombiemode_movement::allow_sprint( true );
	self allowAds( true );
	self maps\mp\gametypes\_zombiemode_movement::set_move_speed_scale( 1 );
	self setStance( "stand" );
	self enableOffhandWeapons();

	self laststand_enable_player_weapons();
	if ( isDefined( used_token ) && used_token && isDefined( used_rampage_token ) && used_rampage_token )
		self maps\mp\gametypes\_zombiemode_weapons::refill_inventory_ammo();

	if ( isDefined( self.revivetrigger ) )
	{
		self.revivetrigger delete();
		self.revivetrigger = undefined;
	}

	if ( isDefined( reviver ) && reviver != self )
	{
		// player_revive_monitor: the reviver gets back what the downed player
		// lost going down.
		points = 0;
		if ( isDefined( self.score_lost_when_downed ) )
			points = self.score_lost_when_downed;
		reviver maps\mp\gametypes\_zombiemode_score::player_add_points( "reviver", points );
		self.score_lost_when_downed = 0;

		if ( !isDefined( reviver.revives ) )
			reviver.revives = 0;
		reviver.revives++;

		codolprintln( "CoDOL zm laststand: " + reviver.name + " revived " + self.name + " (+" + points + ", " + reviver.revives + " revives)" );
	}
	else
	{
		codolprintln( "CoDOL zm laststand: " + self.name + " back up" );
	}

	// The health regen thread ends on "player_downed"; a revived player
	// regenerates again, as in T5.
	self.zmLastDamageTime = getTime();
	self notify( "zm_regen_restart" );
	self thread maps\mp\gametypes\_zombiemode::zm_player_health_regen();

	// "laststand_over" first: the solo self revive runs inside the bleed-out
	// thread, which "player_revived" ends.
	self notify( "laststand_over" );
	self notify( "player_revived", reviver );
}

revive_token_feedback( rampage )
{
	self notify( "zm_token_feedback_replaced" );
	self endon( "zm_token_feedback_replaced" );
	self endon( "disconnect" );
	self revive_token_feedback_destroy();
	duration = REVIVE_TOKEN_PROTECTION_MSEC;
	self.zm_token_rampage = isDefined( rampage ) && rampage;
	if ( self.zm_token_rampage )
		duration = RAMPAGE_TOKEN_PROTECTION_MSEC;
	self.zm_token_protect_until = getTime() + duration;

	self.zm_token_title = self revive_text_create( 74, &"SPLASHES_CYBORG_TOKEN_SELF_REVIVE" );
	self.zm_token_title.vertAlign = "top";
	self.zm_token_title.fontScale = 1.1;
	self.zm_token_title.color = ( 0.2, 0.65, 1 );
	if ( self.zm_token_rampage )
	{
		self.zm_token_title setText( &"MPUI_RAMPAGE_TOKEN" );
		self.zm_token_title.color = ( 1, 0.75, 0.1 );
	}
	self.zm_token_description = self revive_text_create( 100, &"SPLASHES_CYBORG_TOKEN_SELF_REVIVE_DESC" );
	self.zm_token_description.vertAlign = "top";
	self.zm_token_description.fontScale = 0.65;

	self.zm_token_timer = self revive_text_create( 108, "" );
	self.zm_token_timer setTimer( duration / 1000 );
	self.zm_token_icon = newClientHudElem( self );
	self.zm_token_icon.horzAlign = "center_adjustable";
	self.zm_token_icon.vertAlign = "middle";
	self.zm_token_icon.alignX = "center";
	self.zm_token_icon.alignY = "middle";
	self.zm_token_icon.x = 0;
	self.zm_token_icon.y = 168;
	self.zm_token_icon.alpha = 1;
	self.zm_token_icon.foreground = true;
	self.zm_token_icon.hidewheninmenu = true;
	self.zm_token_icon setShader( "damage_feedback_endgame", 24, 48 );
	if ( self.zm_token_rampage )
		self.zm_token_icon.color = ( 1, 0.75, 0.1 );

	while ( getTime() < self.zm_token_protect_until && isAlive( self ) &&
		!self.laststand && !level.gameEnded )
		wait 0.05;
	self revive_token_feedback_destroy();
}

// Original MPUI_RAMPAGE_TOKEN_DESC: full ammunition, 15s immunity and double damage.
// Only living zombie targets and the owning, active player receive this modifier.
rampage_damage( attacker, amount )
{
	if ( amount > 0 && is_true( self.is_zombie ) && is_player_valid( attacker ) &&
		is_true( attacker.zm_token_rampage ) && isDefined( attacker.zm_token_protect_until ) &&
		getTime() < attacker.zm_token_protect_until )
		return amount * 2;
	return amount;
}

revive_token_feedback_destroy()
{
	self.zm_token_protect_until = undefined;
	self.zm_token_rampage = false;
	if ( isDefined( self.zm_token_title ) )
		self.zm_token_title destroy();
	if ( isDefined( self.zm_token_description ) )
		self.zm_token_description destroy();
	if ( isDefined( self.zm_token_timer ) )
		self.zm_token_timer destroy();
	if ( isDefined( self.zm_token_icon ) )
		self.zm_token_icon destroy();
	self.zm_token_title = undefined;
	self.zm_token_description = undefined;
	self.zm_token_timer = undefined;
	self.zm_token_icon = undefined;
}

// T5 _zombiemode.gsc:1567 checkForAllDead, called from the kill callback and
// from player_laststand.
checkForAllDead()
{
	if ( level.gameEnded )
		return;
	players = getPlayers();
	if ( players.size < 1 )
		return;

	for ( i = 0; i < players.size; i++ )
	{
		if ( !is_true( players[ i ].zm_escaped ) && !is_true( players[ i ].zm_pending_join ) &&
			!is_true( players[ i ].zm_bled_out ) &&
			( isAlive( players[ i ] ) || players[ i ] player_is_in_laststand() ) )
			return;
	}

	// The final living player may already be in the portal jump. Its bounded
	// traversal must finish before this death/disconnect path opens the summary.
	if ( maps\mp\gametypes\_zombiemode_endgame::has_extraction_animation() )
		return;
	codolprintln( "CoDOL zm laststand: no living or downed player; game over" );
	if ( level.zm_final_configured && level.zm_escaped_count >= level.zm_required_escapes )
		maps\mp\gametypes\_zombiemode_endgame::finish( "success", "extraction_requirement_met" );
	else
		maps\mp\gametypes\_zombiemode_endgame::finish( "failed", "all_players_bled_out" );
}

// --------------------------------------------------------------------------
// The revive prompt.  One level thread: every player who can revive someone
// gets &"SCRIPT_COOP_REVIVE" forced on, and loses it the moment he cannot.
// --------------------------------------------------------------------------

revive_hint_think()
{
	level endon( "end_game" );

	for ( ;; )
	{
		wait( 0.05 );

		players = getPlayers();
		if ( players.size < 2 )
			continue;

		downed = [];
		for ( i = 0; i < players.size; i++ )
		{
			if ( players[ i ] player_is_in_laststand() && isDefined( players[ i ].revivetrigger ) )
				downed[ downed.size ] = players[ i ];
		}

		for ( i = 0; i < players.size; i++ )
		{
			player = players[ i ];
			target = undefined;
			if ( !isDefined( player.zm_reviving ) )
			{
				for ( j = 0; j < downed.size; j++ )
				{
					if ( player can_revive( downed[ j ] ) )
					{
						target = downed[ j ];
						break;
					}
				}
			}
			player revive_hint_set( target );
		}
	}
}

// self = a player; target is the downed player he is prompted to revive, or
// undefined for no prompt.
revive_hint_set( target )
{
	if ( isDefined( target ) )
	{
		if ( isDefined( self.zm_revive_hint_target ) && self.zm_revive_hint_target == target )
			return;
		self forceUseHintOn( &"SCRIPT_COOP_REVIVE" );
		self.zm_revive_hint_target = target;
		self.zm_revive_hint_on = true;
		return;
	}

	if ( !is_true( self.zm_revive_hint_on ) && !isDefined( self.zm_revive_hint_target ) )
		return;
	self forceUseHintOff();
	self.zm_revive_hint_target = undefined;
	self.zm_revive_hint_on = undefined;
}

// --------------------------------------------------------------------------
// HUD.  C1's own progress bar shape (maps/mp/gametypes/_hud.gsc:105-111,
// _hud_util.gsc createBar): progress_bar_bg behind progress_bar_fill, 120 x 9
// at -61 from centre, its text at -75.  Built directly on newClientHudElem
// because the multiplayer _hud_util chain is kept out of a zm compile.
// --------------------------------------------------------------------------

revive_bar_create( y )
{
	bg = newClientHudElem( self );
	bg.alignX = "center";
	bg.alignY = "middle";
	bg.horzAlign = "center_adjustable";
	bg.vertAlign = "middle";
	bg.x = 0;
	bg.y = y;
	bg.sort = -3;
	bg.color = ( 0, 0, 0 );
	bg.alpha = 0.5;
	bg.foreground = true;
	bg.hidewheninmenu = true;
	bg setShader( "progress_bar_bg", REVIVE_BAR_WIDTH + 4, REVIVE_BAR_HEIGHT + 4 );

	fill = newClientHudElem( self );
	fill.alignX = "left";
	fill.alignY = "middle";
	fill.horzAlign = "center_adjustable";
	fill.vertAlign = "middle";
	fill.x = 0 - int( REVIVE_BAR_WIDTH / 2 );
	fill.y = y;
	fill.sort = -2;
	fill.color = ( 1, 1, 1 );
	fill.alpha = 1;
	fill.foreground = true;
	fill.hidewheninmenu = true;
	bg.bar = fill;

	return bg;
}

// self = the bar.  Fills (or drains) from one fraction to another over time.
revive_bar_fill( from, to, time )
{
	if ( !isDefined( self ) || !isDefined( self.bar ) )
		return;

	start = int( REVIVE_BAR_WIDTH * from + 0.5 );
	if ( start < 1 )
		start = 1;
	end = int( REVIVE_BAR_WIDTH * to + 0.5 );
	if ( end < 1 )
		end = 1;

	self.bar setShader( "progress_bar_fill", start, REVIVE_BAR_HEIGHT );
	if ( time > 0 && start != end )
		self.bar scaleOverTime( time, end, REVIVE_BAR_HEIGHT );
}

revive_bar_destroy()
{
	if ( !isDefined( self ) )
		return;
	if ( isDefined( self.bar ) )
		self.bar destroy();
	self destroy();
}

revive_text_create( y, text )
{
	elem = newClientHudElem( self );
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.horzAlign = "center_adjustable";
	elem.vertAlign = "middle";
	elem.x = 0;
	elem.y = y;
	elem.sort = -1;
	elem.font = "hudbig";
	elem.fontScale = 0.6;
	elem.color = ( 1, 1, 1 );
	elem.alpha = 1;
	elem.foreground = true;
	elem.hidewheninmenu = true;
	elem setText( text );
	return elem;
}

// self = the downed player.  "Bleeding Out" (or the solo "Reviving") and a
// bar that runs over the remaining time.  fill = true counts up (the solo
// self revive), false drains (the bleed-out).
laststand_self_hud( text, time, fill )
{
	self laststand_self_hud_destroy();

	if ( !fill )
	{
		// Reference layout: a yellow integer countdown above the crosshair.
		self.zm_laststand_countdown = true;
		self.zm_laststand_text = self revive_text_create( -145, "" );
		self.zm_laststand_text.hidewheninmenu = false;
		self.zm_laststand_text.label = &"MPUI_BLEEDING_OUT";
		self.zm_laststand_text.color = ( 1, 1, 0 );
		self.zm_laststand_text setValue( time );
		return;
	}
	self.zm_laststand_text = self revive_text_create( 56, text );
	self.zm_laststand_text.color = ( 1, 0.25, 0.25 );
	self.zm_laststand_bar = self revive_bar_create( 70 );
	self.zm_laststand_bar.bar.color = ( 1, 0.25, 0.25 );
	if ( fill )
		self.zm_laststand_bar revive_bar_fill( 0, 1, time );
	else
		self.zm_laststand_bar revive_bar_fill( 1, 0, time );
}

laststand_self_hud_destroy()
{
	self.zm_laststand_countdown = undefined;
	if ( isDefined( self.zm_laststand_text ) )
		self.zm_laststand_text destroy();
	self.zm_laststand_text = undefined;
	if ( isDefined( self.zm_laststand_bar ) )
		self.zm_laststand_bar revive_bar_destroy();
	self.zm_laststand_bar = undefined;
}

// self = the downed player, while someone holds the revive.
laststand_being_revived_hud( time )
{
	self laststand_being_revived_hud_destroy();

	self.zm_revived_bar = self revive_bar_create( -61 );
	self.zm_revived_bar revive_bar_fill( 0, 1, time );
	self.zm_revived_text = self revive_text_create( -75, &"MPUI_BEING_REVIVED" );
}

laststand_being_revived_hud_destroy()
{
	if ( isDefined( self.zm_revived_text ) )
		self.zm_revived_text destroy();
	self.zm_revived_text = undefined;
	if ( isDefined( self.zm_revived_bar ) )
		self.zm_revived_bar revive_bar_destroy();
	self.zm_revived_bar = undefined;
}

// PVE waiting marker: the original localized rescue shield. The medical
// icon is reserved for an active teammate revive; cancellation restores the
// shield at the current bleed-out urgency. Distance uses waypoint bit4.
laststand_partner_hud()
{
	self endon( "laststand_over" );

	self.zm_revive_icons = [];
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( player == self )
			continue;

		icon = newClientHudElem( player );
		icon setShader( "waypoint_last_stand_localized", 8, 8 );
		icon setWaypoint( true, true, true );
		icon setTargetEnt( self );
		icon.color = ( 1, 1, 0 );
		icon.alpha = 1;
		icon.hidewheninmenu = true;
		self.zm_revive_icons[ self.zm_revive_icons.size ] = icon;

		if ( player player_is_in_laststand() )
			continue;

		notice = player revive_text_create( 100, &"SCRIPT_COOP_BLEEDING_OUT_PARTNER" );
		notice fadeOverTime( 3 );
		notice.alpha = 0;
		player thread revive_notice_expire( notice, 3 );
	}

	self laststand_partner_icons_update();
	for ( ;; )
	{
		wait( 1 );
		self laststand_partner_icons_update();
	}
}

// Shared PVE presentation rule: remaining thirds are yellow, orange, red.
// The Chinese label is part of the original material, not a text overlay.
revive_partner_color( remaining, total )
{
	if ( total <= 0 || remaining <= total / 3 )
		return ( 1, 0, 0 );
	if ( remaining <= total * 2 / 3 )
		return ( 1, 0.64, 0 );
	return ( 1, 1, 0 );
}

revive_partner_shader( being_revived )
{
	if ( being_revived )
		return "waypoint_revive";
	return "waypoint_last_stand_localized";
}

laststand_partner_icons_update()
{
	if ( !isDefined( self.zm_revive_icons ) )
		return;
	being_revived = isDefined( self.revivetrigger ) && is_true( self.revivetrigger.beingRevived );
	shader = revive_partner_shader( being_revived );
	color = ( 1, 1, 0 );
	if ( isDefined( self.bleedout_time ) )
		color = revive_partner_color( self.bleedout_time, level.zombie_vars[ "zombie_bleedout_time" ] );
	for ( i = 0; i < self.zm_revive_icons.size; i++ )
	{
		if ( !isDefined( self.zm_revive_icons[ i ] ) )
			continue;
		icon = self.zm_revive_icons[ i ];
		icon setShader( shader, 8, 8 );
		// setShader changes type; restore waypoint and its distance flag.
		icon setWaypoint( true, true, true );
		icon.color = color;
	}
}

revive_notice_expire( notice, time )
{
	wait( time );
	if ( isDefined( notice ) )
		notice destroy();
}

laststand_hud_destroy()
{
	self.zm_token_pending = false;
	self.zm_token_use_ready = false;
	self.zm_rampage_use_ready = false;
	self revive_token_panel_destroy();
	self laststand_solo_warning_destroy();
	self laststand_self_hud_destroy();
	self laststand_being_revived_hud_destroy();

	if ( isDefined( self.zm_revive_icons ) )
	{
		for ( i = 0; i < self.zm_revive_icons.size; i++ )
		{
			if ( isDefined( self.zm_revive_icons[ i ] ) )
				self.zm_revive_icons[ i ] destroy();
		}
	}
	self.zm_revive_icons = undefined;
}

// T5 _zombiemode.gsc:2042 has the reviver speak; C1 ships each character's
// line for exactly that, <code>_whilerevivingteammate.
revive_vox()
{
	code = self revive_vox_code();
	if ( !isDefined( code ) )
		return;
	if ( isDefined( self.zm_revive_vox_time ) && getTime() - self.zm_revive_vox_time < 10000 )
		return;
	self.zm_revive_vox_time = getTime();
	self playSound( code + "_whilerevivingteammate" );
}

// The character code (column 1 of the roster, lb / danby / hh / lg) of this
// player's zm character, which _zombiemode_equipment keys by column 0.
revive_vox_code()
{
	if ( !isDefined( self.zombie_character ) )
		return undefined;

	for ( row = 0; row < 16; row++ )
	{
		key = maps\mp\gametypes\_zombiemode_equipment::trim( tableLookupByRow( ROSTER_TABLE, row, 0 ) );
		if ( key == "" )
			break;
		if ( key != self.zombie_character )
			continue;
		code = maps\mp\gametypes\_zombiemode_equipment::trim( tableLookupByRow( ROSTER_TABLE, row, 1 ) );
		if ( code == "" )
			return undefined;
		return code;
	}
	return undefined;
}
