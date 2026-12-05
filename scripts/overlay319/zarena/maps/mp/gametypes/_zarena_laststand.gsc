// Zarena downs, bleedout and revive -- the Zombie Siege (僵尸围城) mechanism.
//
// This is a port of zm's maps/mp/gametypes/_zombiemode_laststand.gsc, reduced
// to what a zarena match can drive. The engine owns the down itself: the
// lethal-hit path consults C1 ability bit 23 (modPistolDeath), which
// apply_category_ability_floor (codol_perk_runtime.c) now publishes for the
// zarena category the same way it always has for zm, so a lethal bite gives
// the real ps.pm_type 7 crawl, the 500 ms damage grace window and the correct
// wire state, and the engine raises Callback_PlayerLastStand ->
// player_laststand() here. The earlier zarena attempt granted the
// specialty_pistoldeath PERK to reach the same gate, which the client painted
// as the multiplayer Last Stand pistol icon in its perk strip ("老版本的技能
// 图标") -- going down is the mode, not a perk, so the perk grant is gone.
//
// What is ported from zm, by behaviour:
//   player_is_in_laststand        :45
//   player_laststand              the down: prone crawl, offhand and ads
//                                 locked, only the last-stand pistol in hand,
//                                 the yellow "Bleeding Out" countdown, the
//                                 revive trigger, the teammate marker icons,
//                                 the 45 s bleedout, "player_downed".
//   revive trigger + 3 s hold     the reviver holds use in radius 75 for
//                                 zombie_revive_time seconds with C1's own
//                                 progress bar and the forced use prompt.
//   revive_success                laststandrevive(), weapons and offhand back,
//                                 stand, "player_revived".
//   laststand_bleedout/_die       the countdown hits zero -> laststandrevive()
//                                 + suicide, so the death is a real death and
//                                 the respawn watcher fires.
//   revive hint                   forceUseHintOn "Hold F to revive" while a
//                                 teammate is in range, exactly like zm.
//
// What is deliberately NOT ported, and why:
//   _zombiemode_score penalties/points  no zm score in the arena; kills and
//                                 revives are tracked by the wave module.
//   _zombiemode_movement sprint   PM_LASTSTAND already prevents jumping and
//                                 the crawl is the native 0.2 speed scale; the
//                                 zm sprint wrapper has no arena counterpart.
//   Downed players rely on teammate rescue or bleed out. True death and
//   the optional revive coin are handled by _zarena.gsc.

#include maps\mp\gametypes\_zombiemode_utility;

REVIVE_BAR_WIDTH = 120;
REVIVE_BAR_HEIGHT = 9;
/* Zombie Siege's revive-coin protection windows
 * (_zombiemode_laststand.gsc:84-85): the ordinary coin buys 5 s of immunity,
 * the rampage coin 15 s (plus the ammo refill and double damage it ships). */
REVIVE_TOKEN_PROTECTION_MSEC = 5000;
RAMPAGE_TOKEN_PROTECTION_MSEC = 15000;

init()
{
	set_zombie_var( "zombie_bleedout_time", 45 );
	set_zombie_var( "zombie_revive_time", 3 );
	set_zombie_var( "zombie_revive_trigger_radius", 75 );

	precacheString( &"MPUI_BLEEDING_OUT" );
	precacheString( &"SCRIPT_COOP_REVIVE" );
	precacheString( &"SCRIPT_COOP_REVIVING" );
	precacheString( &"SCRIPT_COOP_BLEEDING_OUT" );
	precacheString( &"SCRIPT_COOP_BLEEDING_OUT_PARTNER" );
	precacheString( &"MPUI_BEING_REVIVED" );
	precacheString( &"SPLASHES_CYBORG_TOKEN_SELF_REVIVE" );
	precacheString( &"SPLASHES_CYBORG_TOKEN_SELF_REVIVE_DESC" );
	precacheString( &"MPUI_RAMPAGE_TOKEN" );
	precacheShader( "damage_feedback_endgame" );
	precacheShader( "white" );
	precacheShader( "waypoint_last_stand_localized" );
	precacheShader( "waypoint_revive" );
	precacheShader( "progress_bar_bg" );
	precacheShader( "progress_bar_fill" );

	// Prepare the retail M9 recipe before the first wait/gamestate. The
	// downed grant keeps the equipped secondary unless it is a second primary.
	level.laststandpistol = codol_getActorWeaponRecipe( "m9_mp" );
	if ( isDefined( level.laststandpistol ) && level.laststandpistol != "none" &&
	     level.laststandpistol != "m9_mp" && level.laststandpistol != "defaultweapon_mp" )
		precacheItem( level.laststandpistol );
	else
		level.laststandpistol = undefined;

	level thread revive_hint_think();
}

// T5 :45.
player_is_in_laststand()
{
	return is_true( self.laststand );
}

// T5 :80 PlayerLastStand + _zombiemode.gsc:2140 player_laststand.  The ENGINE
// already set gclient->lastStand, health 0->1 semantics and the crawl before
// calling this; the script state below mirrors what zm keeps.
player_laststand()
{
	if ( self player_is_in_laststand() )
		return;

	if ( !isDefined( self.downs ) )
		self.downs = 0;
	self.downs++;

	self.laststand = true;
	self.health = 1;

	players = getPlayers();
	solo = players.size == 1;

	self disableOffhandWeapons();
	self allowAds( false );
	self setStance( "prone" );

	// T5 :149 -- the AI stops caring about a downed player. dontTarget IS
	// honoured by the native acquisition pass (codol_sentient.cpp).
	self.ignoreme = true;
	self setDontTarget( true );

	self laststand_disable_player_weapons();
	self laststand_give_pistol();

	// Anything that ends this down (revive, bleed-out, death, disconnect)
	// raises "laststand_over"; the HUD and the prompts are torn down there.
	self thread laststand_end_relay( "death", self.downs );
	self thread laststand_end_relay( "disconnect", self.downs );
	self thread laststand_end_cleanup( self.downs );

	if ( !solo )
	{
		self revive_trigger_spawn();
		self thread laststand_partner_hud();
	}

	time = level.zombie_vars[ "zombie_bleedout_time" ];

	/* THE COIN PANEL OPENS FIRST. It used to be started after the bleed-out HUD
	 * and the announcer lines; if any of those throws (a missing HUD asset), the
	 * panel never opened and only the death path offered a coin, which is the
	 * "只有倒地倒计时结束才显示复活币面板" report. */
	codolprintln( "CoDOL zarena laststand: enter down #" + self.downs + " time " + time );
	self thread maps\mp\gametypes\_zarena::zarena_offer_down_revive_coin();

	self laststand_self_hud( &"SCRIPT_COOP_BLEEDING_OUT", time, false );
	self thread laststand_bleedout( time );

	/* Announcer: the player-down call, then the teammate-down call for the
	 * others. Both are the island's own ZA_M1_ lines. */
	maps\mp\gametypes\_zarena_announcer::gladiator_down( self );
	level.zarena_team_downs = level.zarena_team_downs + 1;
	maps\mp\gametypes\_zarena_announcer::team_downed( level.zarena_team_downs );

	codolprintln( "CoDOL zarena laststand: " + self.name + " down #" + self.downs + " (players " + players.size + ")" );

	// Everything waiting on the down state.
	self notify( "player_downed" );
}

laststand_end_relay( msg, down )
{
	self endon( "laststand_over" );
	self waittill( msg );
	if ( self.downs != down )
		return;
	self notify( "laststand_over" );
}

laststand_end_cleanup( down )
{
	self waittill( "laststand_over" );
	if ( self.downs != down )
		return;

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
laststand_disable_player_weapons()
{
	self.laststand_weapons = [];
	self.laststand_weapon_ammo = [];
	self.laststand_weapon_current = self getCurrentWeapon();

	weapons = self getWeaponsListPrimaries();
	for ( i = 0; i < weapons.size; i++ )
	{
		self.laststand_weapons[ self.laststand_weapons.size ] = weapons[ i ];
		self laststand_save_weapon_ammo( weapons[ i ] );
		alternate = weaponAltWeaponName( weapons[ i ] );
		if ( alternate != "none" && alternate != weapons[ i ] )
			self laststand_save_weapon_ammo( alternate );
	}
	// Capture every pool before taking any weapon: carried guns may share stock.
	for ( i = 0; i < weapons.size; i++ )
		self takeWeapon( weapons[ i ] );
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
		for ( i = 0; i < self.laststand_weapons.size; i++ )
		{
			weapon = self.laststand_weapons[ i ];
			self laststand_restore_weapon_ammo( weapon );
			alternate = weaponAltWeaponName( weapon );
			if ( alternate != "none" && alternate != weapon )
				self laststand_restore_weapon_ammo( alternate );
		}
	}

	if ( isDefined( self.laststand_weapon_current ) && self.laststand_weapon_current != "none" &&
		self hasWeapon( self.laststand_weapon_current ) )
	{
		self switchToWeapon( self.laststand_weapon_current );
	}

	self.laststand_weapons = undefined;
	self.laststand_weapon_ammo = undefined;
	self.laststand_weapon_current = undefined;
	self.laststand_pistol = undefined;
}

// Preserve the equipped secondary; empty and Overkill bags use the M9.
// Grant through the same recipe and character path as the normal spawn.
laststand_give_pistol()
{
	pistol = maps\mp\gametypes\_zarena::zarena_bag_pistol();
	if ( !isDefined( pistol ) )
		pistol = level.laststandpistol;
	self.laststand_pistol = pistol;
	if ( !isDefined( pistol ) )
	{
		codolprintln( "CoDOL zarena laststand: no secondary or M9 recipe resolved; downed player stays unarmed" );
		return;
	}

	self giveWeapon( pistol );
	self giveStartAmmo( pistol );
	self codol_applyProfileCharacter( "zm", pistol );
	self switchToWeapon( pistol );
	codolprintln( "CoDOL zarena laststand: pistol " + pistol + " current " + self getCurrentWeapon() );
}

// T5 :366.
laststand_bleedout( delay )
{
	self endon( "laststand_over" );
	self endon( "disconnect" );
	if ( delay <= 0 )
		wait( 0.05 );

	self.bleedout_time = delay;

	while ( self.bleedout_time > 0 )
	{
		wait( 1 );
		self.bleedout_time -= 1;
		if ( is_true( self.zm_laststand_countdown ) && isDefined( self.zm_laststand_text ) )
			self.zm_laststand_text setValue( self.bleedout_time );
	}

	// Do not invalidate a debit or checkout identity at the bleed-out edge.
	// A successful in-place revive ends this thread via laststand_over.
	while ( ( isDefined( self.revivetrigger ) && is_true( self.revivetrigger.beingRevived ) ) ||
	        ( isDefined( self.zarena_coin_pending ) && self.zarena_coin_pending ) ||
	        ( isDefined( self.zarena_purchase_pending ) && self.zarena_purchase_pending &&
	          isDefined( self.zarena_purchase_deadline ) && getTime() < self.zarena_purchase_deadline ) )
		wait( 0.1 );

	self notify( "bled_out" );
	self laststand_die();
}

laststand_die()
{
	codolprintln( "CoDOL zarena laststand: " + self.name + " bled out" );

	// Keep the native downed flag until the engine accepts the death.
	self suicide();
}

/* ------------------------------------------------------- revive machinery */

// T5 :431.  The trigger is the revive volume (can_revive's isTouching); its
// hint is never drawn natively for a trigger_radius, so the prompt is forced
// through forceUseHintOn below -- the same finding the zm module records.
revive_trigger_spawn()
{
	radius = level.zombie_vars[ "zombie_revive_trigger_radius" ];

	self.revivetrigger = spawn( "trigger_radius", self.origin, 0, radius, radius );
	self.revivetrigger enableLinkTo();
	self.revivetrigger linkTo( self );
	self.revivetrigger.beingRevived = 0;
	self.revivetrigger.createtime = getTime();

	self thread revive_trigger_think( self.downs );
}

// T5 :452.  self is the downed player. Do not end on the completion
// notifications this thread can emit itself; the down identity guards waits.
revive_trigger_think( down )
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "bled_out" );
	level endon( "zarena_end_game" );

	for ( ;; )
	{
		wait( 0.05 );

		if ( !self player_is_in_laststand() || self.downs != down || !isDefined( self.revivetrigger ) || self.bleedout_time <= 0 )
			return;

		instant = self find_instant_reviver();
		if ( isDefined( instant ) )
		{
			self revive_success( instant );
			return;
		}

		players = getPlayers();
		for ( i = 0; i < players.size; i++ )
		{
			reviver = players[ i ];
			if ( !reviver is_reviving( self ) )
				continue;
			if ( isDefined( reviver.zm_reviving ) )
				continue;

			revived = self revive_attempt( reviver, down );
			if ( !self player_is_in_laststand() || self.downs != down )
				return;
			if ( revived )
			{
				self revive_success( reviver );
				return;
			}
		}
	}
}

// SUPPORT 106 uses the existing range, sight and use-button eligibility.
find_instant_reviver()
{
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		reviver = players[ i ];
		if ( !isDefined( reviver.zm_reviving ) && reviver is_reviving( self ) &&
		     reviver maps\mp\gametypes\_zarena_team_skills::instant_revive() )
			return reviver;
	}
	return undefined;
}

// One hold. Either another skill or the timed holder may finish this down.
revive_attempt( reviver, down )
{
	revive_time = level.zombie_vars[ "zombie_revive_time" ];

	reviver.zm_reviving = self;
	self.zm_revive_result = false;
	self.revivetrigger.beingRevived = 1;

	codolprintln( "CoDOL zarena laststand: " + reviver.name + " reviving " + self.name + " (" + revive_time + " s)" );

	self laststand_partner_icons_update();
	self laststand_being_revived_hud( revive_time );
	reviver thread revive_do_revive( self, revive_time, down );

	interrupted = false;
	while ( isDefined( reviver ) && isDefined( reviver.zm_reviving ) && reviver.zm_reviving == self )
	{
		wait( 0.05 );
		if ( !self player_is_in_laststand() || self.downs != down )
		{
			if ( isDefined( reviver ) && isDefined( reviver.zm_reviving ) && reviver.zm_reviving == self )
				reviver.zm_reviving = undefined;
			self.zm_revive_result = false;
			interrupted = true;
			break;
		}
		instant = self find_instant_reviver();
		if ( isDefined( instant ) )
		{
			self revive_success( instant );
			if ( isDefined( reviver ) && isDefined( reviver.zm_reviving ) && reviver.zm_reviving == self )
				reviver.zm_reviving = undefined;
			interrupted = true;
			break;
		}
	}

	if ( isDefined( self ) && self.downs == down )
	{
		self laststand_being_revived_hud_destroy();
		if ( isDefined( self.revivetrigger ) )
			self.revivetrigger.beingRevived = 0;
		self laststand_partner_icons_update();
	}

	if ( interrupted )
		return false;
	if ( !self.zm_revive_result )
		codolprintln( "CoDOL zarena laststand: revive of " + self.name + " cancelled" );

	return self.zm_revive_result;
}

// T5 :643.  self is the reviver.
revive_do_revive( revivee, revive_time, down )
{
	self endon( "disconnect" );

	self revive_hint_set( undefined );
	self disableWeapons();

	bar = self revive_bar_create( -61 );
	bar revive_bar_fill( 0, 1, revive_time );
	text = self revive_text_create( -75, &"SCRIPT_COOP_REVIVING" );

	timer = 0;
	revived = false;
	for ( ;; )
	{
		wait( 0.05 );
		if ( !isDefined( revivee ) || !revivee player_is_in_laststand() || revivee.downs != down )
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

	// A competing team revive can finish while this hold is running. Never
	// write its result into a later down or enable a downed reviver's guns.
	if ( isAlive( self ) && !self player_is_in_laststand() )
		self enableWeapons();

	if ( isDefined( revivee ) && revivee player_is_in_laststand() && revivee.downs == down )
		revivee.zm_revive_result = revived;
	self.zm_reviving = undefined;
}

// Non-yielding entry for SUPPORT 107. Truly dead players use the surface
// respawn path instead; cancel any ordinary hold on this down before the
// guarded native revive completes, so full-team revive does not skip a down.
revive_from_skill( reviver )
{
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		holder = players[ i ];
		if ( !isDefined( holder ) || !isDefined( holder.zm_reviving ) || holder.zm_reviving != self )
			continue;
		holder.zm_reviving = undefined;
	}
	self.zm_revive_result = false;
	return self revive_success( reviver );
}

// T5 :556.  revivee is the downed player.
can_revive( revivee )
{
	if ( !isDefined( revivee ) || !isDefined( revivee.revivetrigger ) )
		return false;

	if ( self == revivee || self.sessionteam != revivee.sessionteam ||
	     ( isDefined( level.zarena_transitioning ) && level.zarena_transitioning ) )
		return false;

	if ( !is_player_valid( self ) )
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

// T5 :833, reduced: no score, no zm regen. used_token/used_rampage say the
// stand-up came from a revive coin; only then does the protection window start.
revive_success( reviver, used_token, used_rampage )
{
	if ( ( isDefined( level.gameEnded ) && level.gameEnded ) ||
	     !isAlive( self ) || self.sessionstate != "playing" || !self player_is_in_laststand() )
		return false;

	self.laststand = false;
	self.ignoreme = false;
	self setDontTarget( false );

	/* The coin panel was raised by this down; stand-up closes it here because
	 * the offer thread ends on "laststand_over" below. */
	self maps\mp\gametypes\_zarena::zarena_close_revive_panel();

	// Clears the engine's last stand (gclient->lastStand / pm_type 7).
	self laststandrevive();

	self.health = self.maxhealth;
	self maps\mp\gametypes\_zarena_team_skills::ensure_life();
	self allowAds( true );
	self setStance( "stand" );
	self enableOffhandWeapons();

	self laststand_enable_player_weapons();
	if ( isDefined( reviver ) && reviver maps\mp\gametypes\_zarena_skills::has( 106 ) )
		self maps\mp\gametypes\_zarena_skill_fx::proc( 106, self.origin );

	/* ZOMBIE SIEGE'S COIN PROTECTION, zm:838-839. A coin stands the player up
	 * immune for 5 s (ordinary) or 15 s (rampage) and paints the countdown. */
	if ( isDefined( used_token ) && used_token )
		self thread revive_token_feedback( used_rampage );

	if ( isDefined( self.revivetrigger ) )
	{
		self.revivetrigger delete();
		self.revivetrigger = undefined;
	}

	if ( isDefined( reviver ) && reviver != self )
	{
		if ( !isDefined( reviver.revives ) )
			reviver.revives = 0;
		reviver.revives++;

		codolprintln( "CoDOL zarena laststand: " + reviver.name + " revived " + self.name + " (" + reviver.revives + " revives)" );
	}
	else
	{
		codolprintln( "CoDOL zarena laststand: " + self.name + " back up" );
	}

	// "laststand_over" first: the bleed-out thread ends on "player_revived".
	self notify( "laststand_over" );
	self notify( "player_revived", reviver );

	// The regen thread ended on "player_downed"; a revived player regenerates
	// again, as in zm.
	self notify( "zarena_regen_restart" );
	self thread maps\mp\gametypes\_zarena::zarena_health_regen();
	return true;
}

/* ------------------------------------------------------- revive protection */

/* Zombie Siege's coin protection (_zombiemode_laststand.gsc:890-935): the title,
 * the description, the countdown timer and the icon, held for the whole window.
 * The immunity itself is Callback_PlayerDamage dropping every hit while
 * zarena_token_protect_until runs (_zombiemode.gsc:621 is the zm twin). */
revive_token_feedback( rampage )
{
	self notify( "zarena_token_feedback_replaced" );
	self endon( "zarena_token_feedback_replaced" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	self revive_token_feedback_destroy();

	duration = REVIVE_TOKEN_PROTECTION_MSEC;
	self.zarena_token_rampage = isDefined( rampage ) && rampage;
	if ( self.zarena_token_rampage )
		duration = RAMPAGE_TOKEN_PROTECTION_MSEC;
	self.zarena_token_protect_until = getTime() + duration;

	self.zarena_token_title = self revive_text_create( 74, &"SPLASHES_CYBORG_TOKEN_SELF_REVIVE" );
	self.zarena_token_title.vertAlign = "top";
	self.zarena_token_title.fontScale = 1.1;
	self.zarena_token_title.color = ( 0.2, 0.65, 1 );
	if ( self.zarena_token_rampage )
	{
		self.zarena_token_title setText( &"MPUI_RAMPAGE_TOKEN" );
		self.zarena_token_title.color = ( 1, 0.75, 0.1 );
	}
	self.zarena_token_description = self revive_text_create( 100, &"SPLASHES_CYBORG_TOKEN_SELF_REVIVE_DESC" );
	self.zarena_token_description.vertAlign = "top";
	self.zarena_token_description.fontScale = 0.65;
	self.zarena_token_timer = self revive_text_create( 108, "" );
	self.zarena_token_timer setTimer( duration / 1000 );

	/* THE ICON, COPIED FROM ZOMBIE SIEGE VERBATIM
	 * (_zombiemode_laststand.gsc:917-929): one small sprite, no screen-wide
	 * element at all. Every screen filter I invented here -- a fullscreen quad, a
	 * centred quad, four edge bars -- froze the client for the whole protection
	 * window, and zm's version has none, which is why it never stutters. */
	self.zarena_token_icon = newClientHudElem( self );
	self.zarena_token_icon.horzAlign = "center_adjustable";
	self.zarena_token_icon.vertAlign = "middle";
	self.zarena_token_icon.alignX = "center";
	self.zarena_token_icon.alignY = "middle";
	self.zarena_token_icon.x = 0;
	self.zarena_token_icon.y = 168;
	self.zarena_token_icon.alpha = 1;
	self.zarena_token_icon.foreground = true;
	self.zarena_token_icon.hidewheninmenu = true;
	self.zarena_token_icon setShader( "damage_feedback_endgame", 24, 48 );
	if ( self.zarena_token_rampage )
		self.zarena_token_icon.color = ( 1, 0.75, 0.1 );

	while ( getTime() < self.zarena_token_protect_until && isAlive( self ) &&
		!self.laststand && !level.gameEnded )
		wait 0.05;
	self revive_token_feedback_destroy();
}

revive_token_feedback_destroy()
{
	self.zarena_token_protect_until = undefined;
	self.zarena_token_rampage = false;
	if ( isDefined( self.zarena_token_title ) )
		self.zarena_token_title destroy();
	if ( isDefined( self.zarena_token_description ) )
		self.zarena_token_description destroy();
	if ( isDefined( self.zarena_token_timer ) )
		self.zarena_token_timer destroy();
	if ( isDefined( self.zarena_token_icon ) )
		self.zarena_token_icon destroy();
	self.zarena_token_title = undefined;
	self.zarena_token_description = undefined;
	self.zarena_token_timer = undefined;
	self.zarena_token_icon = undefined;
}

/* ------------------------------------------------------------ use prompts */

// The revive prompt.  One level thread: every player who can revive someone
// gets &"SCRIPT_COOP_REVIVE" forced on, and loses it the moment he cannot.
revive_hint_think()
{
	level endon( "zarena_end_game" );

	for ( ;; )
	{
		wait( 0.05 );

		players = getPlayers();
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

/* -------------------------------------------------------------------- HUD */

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

// PVE waiting marker: the rescue shield over the downed player, seen by every
// teammate. Distance uses waypoint bit4. The medical icon takes over while
// the revive hold is active.
laststand_partner_hud()
{
	self endon( "laststand_over" );
	self endon( "disconnect" );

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
		if ( !isAlive( self ) )
			return;
		self laststand_partner_icons_update();
	}
}

// Shared PVE presentation rule: remaining thirds are yellow, orange, red.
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
	self laststand_self_hud_destroy();
	self laststand_being_revived_hud_destroy();

	if ( isDefined( self.zm_revive_icons ) )
	{
		for ( i = 0; i < self.zm_revive_icons.size; i++ )
		{
			if ( isDefined( self.zm_revive_icons[ i ] ) )
				self.zm_revive_icons[ i ] destroy();
		}
		self.zm_revive_icons = undefined;
	}
}

// self = the downed player.  The yellow integer countdown above the crosshair.
laststand_self_hud( text, time, fill )
{
	self laststand_self_hud_destroy();

	// Reference layout: a yellow integer countdown above the crosshair.
	self.zm_laststand_countdown = true;
	self.zm_laststand_text = self revive_text_create( -145, "" );
	self.zm_laststand_text.hidewheninmenu = false;
	self.zm_laststand_text.label = &"MPUI_BLEEDING_OUT";
	self.zm_laststand_text.color = ( 1, 1, 0 );
	self.zm_laststand_text setValue( time );
}

laststand_self_hud_destroy()
{
	self.zm_laststand_countdown = undefined;
	if ( isDefined( self.zm_laststand_text ) )
		self.zm_laststand_text destroy();
	self.zm_laststand_text = undefined;
}

// --------------------------------------------------------------------------
// HUD primitives.  C1's own progress bar shape (maps/mp/gametypes/_hud.gsc,
// _hud_util.gsc createBar): progress_bar_bg behind progress_bar_fill, 120 x 9
// at -61 from centre, its text at -75.  Built directly on newClientHudElem
// because the multiplayer _hud_util chain is not in a zarena compile.
// --------------------------------------------------------------------------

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
