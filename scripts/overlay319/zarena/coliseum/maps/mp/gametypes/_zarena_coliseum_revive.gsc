// Zombie Arena - Coliseum (za_coliseum) downed, coop revive, revive coin, and
// team-wipe coordinator. Self-contained and island-free.
// SPDX-License-Identifier: AGPL-3.0-or-later

is_in_laststand( player )
{
	return isDefined( player ) && isDefined( player.laststand ) && player.laststand;
}

waiting_for_revive()
{
	return isDefined( self.zarena_respawn_requested ) && self.zarena_respawn_requested &&
	       !isAlive( self ) && self.sessionstate != "playing";
}

coin_key_rampage_held()
{
	if ( self fragButtonPressed() )
		return true;
	if ( self actionSlotTwoButtonPressed() )
		return true;
	if ( self secondaryOffhandButtonPressed() )
		return true;
	return false;
}

begin_coin_panel()
{
	self close_revive_panel();
	if ( !isDefined( self.zarena_coin_generation ) )
		self.zarena_coin_generation = 0;
	self.zarena_coin_generation++;
	self.zarena_coin_pending = undefined;
	self.zarena_purchase_pending = undefined;
	self.zarena_purchase_deadline = undefined;
	self.zarena_coin_panel_count = undefined;
	self.zarena_coin_panel_rampage_count = undefined;
	self.zarena_rampage_coin_count = undefined;
	return self.zarena_coin_generation;
}

close_revive_panel()
{
	if ( isDefined( self.zarena_coin_checkout ) )
		self reviveTokenUi( 0 );
	self.zarena_coin_checkout = undefined;
	if ( isDefined( self.zarena_coin_panel_open ) && self.zarena_coin_panel_open )
		self closeMenu( "respawnpopupmenurevive" );
	self.zarena_coin_panel_open = false;
	self.zarena_coin_menu_requested = 0;
	self.zarena_coin_force = false;
	self setClientDvar( "ui_tok_info", "0,0,0,0,0,0,0" );
	self setClientDvar( "ui_allow_ingamepurchase", "0" );
}

coin_offer_current( coin )
{
	eligible = is_in_laststand( self ) || self waiting_for_revive();
	return !level.gameEnded && eligible &&
	       isDefined( self.zarena_coin_generation ) && self.zarena_coin_generation == coin &&
	       isDefined( self.zarena_coin_panel_open ) && self.zarena_coin_panel_open;
}

coin_selection_allowed()
{
	return !isDefined( self.zarena_coin_checkout ) && !isDefined( self.zarena_purchase_pending ) &&
	       !isDefined( self.zarena_coin_pending ) &&
	       ( !isDefined( self.zarena_coins_spent ) || self.zarena_coins_spent < level.zarena_revive_token_limit ) &&
	       ( !isDefined( level.zarena_wipe_deadline ) || getTime() < level.zarena_wipe_deadline );
}

refresh_revive_panel( count, offer_id )
{
	if ( isDefined( self.zarena_coin_checkout ) || isDefined( self.zarena_purchase_pending ) )
		return;
	rampage_count = self codol_zmReviveToken( 3, offer_id );
	force = isDefined( self.zarena_coin_force ) && self.zarena_coin_force;
	if ( rampage_count >= 0 )
		self.zarena_rampage_coin_count = rampage_count;
	if ( count < 0 )
	{
		if ( !force )
			return;
		count = 0;
	}
	if ( rampage_count < 0 )
		rampage_count = 0;
	if ( isDefined( self.zarena_coin_panel_open ) && self.zarena_coin_panel_open &&
	     isDefined( self.zarena_coin_panel_count ) && self.zarena_coin_panel_count == count &&
	     isDefined( self.zarena_coin_panel_rampage_count ) && self.zarena_coin_panel_rampage_count == rampage_count )
		return;
	if ( isDefined( self.zarena_coin_panel_open ) && self.zarena_coin_panel_open )
	{
		self closeMenu( "respawnpopupmenurevive" );
		self.zarena_coin_panel_open = false;
	}
	self.zarena_coin_panel_count = count;
	self.zarena_coin_panel_rampage_count = rampage_count;
	self.zarena_rampage_coin_count = rampage_count;
	spent = 0;
	if ( isDefined( self.zarena_coins_spent ) )
		spent = self.zarena_coins_spent;
	limit = level.zarena_revive_token_limit;
	can_buy = int( spent < limit );
	self setClientDvar( "ui_tok_info", spent + "," + count + "," + rampage_count + "," +
		limit + "," + can_buy + "," + can_buy + ",1" );
	self setClientDvar( "ui_allow_ingamepurchase", "1" );
	if ( self openMenuNoMouse( "respawnpopupmenurevive" ) != 1 )
		return;
	self.zarena_coin_panel_open = true;
	codolprintln( "CoDOL zarena coliseum: revive panel opened, coins=" + count + " rampage=" + rampage_count );
}

coin_purchase_sku( response )
{
	if ( response.size < 13 || response.size > 21 ||
	     getSubStr( response, 0, 12 ) != "purchaseSku_" || getSubStr( response, 12, 13 ) == "0" )
		return 0;
	for ( i = 12; i < response.size; i++ )
	{
		if ( !isSubStr( "0123456789", getSubStr( response, i, i + 1 ) ) )
			return 0;
	}
	sku = int( getSubStr( response, 12, response.size ) );
	if ( sku >= 65535 )
		return 0;
	return sku;
}

coin_open_checkout( selected, coin )
{
	if ( !self coin_offer_current( coin ) || !self coin_selection_allowed() )
		return;
	self.zarena_coin_checkout = selected;
	if ( !self reviveTokenUi( 2 + int( selected == 2 ) ) )
	{
		self.zarena_coin_checkout = undefined;
		self iPrintLnBold( "Revive coin shop is unavailable." );
	}
}

coin_purchase( response, coin )
{
	if ( !self coin_offer_current( coin ) || !isDefined( self.zarena_coin_checkout ) ||
	     isDefined( self.zarena_purchase_pending ) )
		return;
	sku = coin_purchase_sku( response );
	rampage = sku == 48 || sku == 49 || sku == 24231;
	result = -1;
	if ( sku > 0 && rampage == ( self.zarena_coin_checkout == 2 ) &&
	     ( !isDefined( level.zarena_wipe_deadline ) || getTime() < level.zarena_wipe_deadline ) )
	{
		self.zarena_purchase_pending = true;
		self.zarena_purchase_deadline = getTime() + 10000;
		result = self codol_zmReviveToken( 6, coin, sku );
		while ( result == 0 && self coin_offer_current( coin ) )
		{
			wait( 0.05 );
			if ( self coin_offer_current( coin ) )
				result = self codol_zmReviveToken( 7, coin, sku );
		}
	}
	if ( !self coin_offer_current( coin ) )
		return;
	self.zarena_coin_checkout = undefined;
	self.zarena_purchase_pending = undefined;
	self.zarena_purchase_deadline = undefined;
	self.zarena_coin_menu_requested = 0;
	if ( result == 1 )
	{
		if ( isDefined( level.zarena_wipe_deadline ) )
			level.zarena_wipe_deadline = max( level.zarena_wipe_deadline, getTime() + 5000 );
		count = self codol_zmReviveToken( 0, coin );
		self refresh_revive_panel( count, coin );
		codolprintln( "CoDOL zarena coliseum: purchased revive coin offer=" + coin + " sku=" + sku );
	}
	self reviveTokenUi( int( result == 1 ) );
	if ( result < 0 )
		self iPrintLnBold( "Revive coin purchase could not be confirmed." );
}

menu_response( menu, response )
{
	if ( !isDefined( self.zarena_coin_panel_open ) || !self.zarena_coin_panel_open )
		return false;
	coin = self.zarena_coin_generation;
	if ( !self coin_offer_current( coin ) )
		return false;
	purchase = response.size >= 12 && getSubStr( response, 0, 12 ) == "purchaseSku_";
	if ( isDefined( self.zarena_coin_checkout ) )
	{
		if ( response == "cancelPurchase" && !isDefined( self.zarena_purchase_pending ) )
			self.zarena_coin_checkout = undefined;
		else if ( purchase && !isDefined( self.zarena_purchase_pending ) )
			self coin_purchase( response, coin );
		return purchase || response == "cancelPurchase" || response == "use_token" || response == "use_rampage_token";
	}
	if ( purchase || response == "cancelPurchase" )
		return true;
	if ( response == "use_token" || response == "use_rampage_token" )
	{
		if ( self coin_selection_allowed() )
		{
			self.zarena_coin_menu_requested = 1;
			if ( response == "use_rampage_token" )
				self.zarena_coin_menu_requested = 2;
		}
		return true;
	}
	return menu == "respawnpopupmenurevive";
}

bleedDurationMs()
{
	bleed_ms = 45000;
	if ( isDefined( level.zombie_vars ) && isDefined( level.zombie_vars[ "zombie_bleedout_time" ] ) )
		bleed_ms = level.zombie_vars[ "zombie_bleedout_time" ] * 1000;
	if ( getPlayers().size <= 1 && bleed_ms > 20000 )
		bleed_ms = 20000;

	return bleed_ms;
}

on_player_laststand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	if ( is_in_laststand( self ) || level.gameEnded )
		return;
	if ( !isDefined( self.downs ) )
		self.downs = 0;
	self.downs++;
	self.laststand = true;
	self.colHumanReviving = false;
	self.zarena_laststand_resolved = false;
	self.health = 1;
	self disableOffhandWeapons();
	self allowAds( false );
	self setStance( "prone" );
	self.ignoreme = true;
	self setDontTarget( true );

	self save_laststand_weapons();
	if ( isDefined( level.laststandpistol ) )
	{
		self giveWeapon( level.laststandpistol );
		self giveMaxAmmo( level.laststandpistol );
		self switchToWeapon( level.laststandpistol );
	}

	codolprintln( "CoDOL zarena coliseum: player " + self getEntityNumber() + " downed #" + self.downs );
	if ( isDefined( self.pveOwner ) )
	{
		self common_scripts\_pve_companion::fall( false, 650, level.zarena_revive_token_limit, bleedDurationMs(),
			maps\mp\gametypes\_callbacksetup::escortRevive, maps\mp\gametypes\_callbacksetup::escortAssist,
			maps\mp\gametypes\_callbacksetup::escortReturn );
		return;
	}
	self thread bleedout_watch( self.downs );
	self thread offer_down_revive_coin( self.downs );
	if ( getPlayers().size > 1 )
		self thread coop_revive_watch( self.downs );
}

save_laststand_weapons()
{
	self.laststand_weapons = [];
	self.laststand_weapon_ammo = [];
	self.laststand_weapon_current = self getCurrentWeapon();
	weapons = self getWeaponsListPrimaries();
	for ( i = 0; i < weapons.size; i++ )
	{
		w = weapons[ i ];
		self.laststand_weapons[ self.laststand_weapons.size ] = w;
		snap = spawnStruct();
		snap.clip = self getweaponammoclip( w );
		snap.stock = self getweaponammostock( w );
		self.laststand_weapon_ammo[ w ] = snap;
		alt = weaponAltWeaponName( w );
		if ( isDefined( alt ) && alt != "none" && alt != w && self hasWeapon( alt ) )
		{
			asnap = spawnStruct();
			asnap.clip = self getweaponammoclip( alt );
			asnap.stock = self getweaponammostock( alt );
			self.laststand_weapon_ammo[ alt ] = asnap;
		}
	}
	for ( i = 0; i < weapons.size; i++ )
		self takeWeapon( weapons[ i ] );
}

restore_weapon_ammo_snapshot( weapon )
{
	if ( isDefined( self.laststand_weapon_ammo ) && isDefined( self.laststand_weapon_ammo[ weapon ] ) )
	{
		snap = self.laststand_weapon_ammo[ weapon ];
		self setweaponammoclip( weapon, snap.clip );
		self setweaponammostock( weapon, snap.stock );
		return true;
	}
	return false;
}

bleedout_watch( down )
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "laststand_over" );
	level endon( "zarena_end_game" );

	bleed_ms = bleedDurationMs();
	deadline = getTime() + bleed_ms;
	zero_coin_since = -1;

	while ( is_in_laststand( self ) && self.downs == down && getTime() < deadline )
	{
		// Only fast-bleedout a solo 0-coin player when in-game coin purchase is
		// exhausted (spent >= limit); otherwise preserve the full 20s decision
		// window so the player has time to open the revive-coin checkout.
		spent = 0;
		if ( isDefined( self.zarena_coins_spent ) )
			spent = self.zarena_coins_spent;
		purchase_exhausted = ( spent >= level.zarena_revive_token_limit );
		if ( getPlayers().size <= 1 && purchase_exhausted && !self common_scripts\_pve_companion::liveEscort() &&
		     !isDefined( self.zarena_coin_pending ) && !isDefined( self.zarena_coin_checkout ) &&
		     !isDefined( self.zarena_purchase_pending ) &&
		     isDefined( self.zarena_coin_panel_count ) && self.zarena_coin_panel_count == 0 &&
		     isDefined( self.zarena_coin_panel_rampage_count ) && self.zarena_coin_panel_rampage_count == 0 )
		{
			if ( zero_coin_since < 0 )
				zero_coin_since = getTime();
			else if ( getTime() - zero_coin_since >= 4000 )
				break;
		}
		else
		{
			zero_coin_since = -1;
		}
		wait( 0.25 );
	}
	if ( !is_in_laststand( self ) || self.downs != down )
		return;
	// Bounded grace window (at most 6s) for an already-started coin debit or
	// checkout purchase so a live transaction is never cut off mid-flight.
	grace_deadline = getTime() + 6000;
	while ( is_in_laststand( self ) && self.downs == down && getTime() < grace_deadline &&
	        ( ( isDefined( self.zarena_coin_pending ) && self.zarena_coin_pending ) ||
	          ( isDefined( self.zarena_purchase_pending ) && self.zarena_purchase_pending &&
	            isDefined( self.zarena_purchase_deadline ) && getTime() < self.zarena_purchase_deadline ) ) )
		wait( 0.1 );
	if ( !is_in_laststand( self ) || self.downs != down )
		return;
	if ( isDefined( self.zarena_laststand_resolved ) && self.zarena_laststand_resolved )
		return;
	self.zarena_laststand_resolved = true;
	self close_revive_panel();
	self laststandrevive();
	self.laststand = false;
	self suicide();
}

// Do NOT register endon("laststand_over") here: this thread calls revive_in_place()
// synchronously on coin commit, and revive_in_place() emits "laststand_over".
// All loops and waits are guarded by is_in_laststand(self) && self.downs == down.
offer_down_revive_coin( down )
{
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "zarena_end_game" );

	wait( 0.05 );
	if ( !is_in_laststand( self ) || self.downs != down )
		return;
	armed = false;
	rampage_armed = false;
	held_since = -1;
	rampage_held_since = -1;
	coin = self begin_coin_panel();
	started = getTime();

	while ( is_in_laststand( self ) && self.downs == down &&
	        ( !isDefined( self.zarena_coin_pending ) || !self.zarena_coin_pending ) )
	{
		count = self codol_zmReviveToken( 0, coin );
		if ( getTime() - started > 2500 )
			self.zarena_coin_force = true;
		self refresh_revive_panel( count, coin );
		rampage_count = self.zarena_rampage_coin_count;
		if ( !isDefined( rampage_count ) || rampage_count < 0 )
			rampage_count = 0;

		if ( !self coin_selection_allowed() )
		{
			armed = false;
			rampage_armed = false;
			held_since = -1;
			rampage_held_since = -1;
			self.zarena_coin_menu_requested = 0;
			wait( 0.05 );
			continue;
		}

		use_pressed = self useButtonPressed();
		frag_pressed = self coin_key_rampage_held();
		if ( !use_pressed )
		{
			armed = true;
			held_since = -1;
		}
		else if ( armed && held_since < 0 )
			held_since = getTime();
		if ( !frag_pressed )
		{
			rampage_armed = true;
			rampage_held_since = -1;
		}
		else if ( rampage_armed && rampage_held_since < 0 )
			rampage_held_since = getTime();

		selected = 0;
		if ( isDefined( self.zarena_coin_menu_requested ) && self.zarena_coin_menu_requested )
			selected = self.zarena_coin_menu_requested;
		else if ( held_since >= 0 && getTime() - held_since >= 650 )
			selected = 1;
		else if ( rampage_held_since >= 0 && getTime() - rampage_held_since >= 650 )
			selected = 2;

		if ( selected )
		{
			self.zarena_coin_menu_requested = 0;
			armed = false;
			rampage_armed = false;
			held_since = -1;
			rampage_held_since = -1;
			rampage = ( selected == 2 );
			owned = count;
			if ( rampage )
				owned = rampage_count;
			if ( owned <= 0 )
			{
				self coin_open_checkout( selected, coin );
			}
			else if ( owned > 0 && is_in_laststand( self ) && self.downs == down &&
			          ( !isDefined( self.zarena_laststand_resolved ) || !self.zarena_laststand_resolved ) )
			{
				self.zarena_coin_pending = true;
				op = 1 + 3 * int( rampage );
				result = self codol_zmReviveToken( op, coin );
				self wait_for_down_coin( down, result, rampage, coin );
			}
		}
		wait( 0.05 );
	}
}

wait_for_down_coin( down, result, rampage, coin )
{
	op = 1 + 3 * int( rampage );
	while ( result == 0 && is_in_laststand( self ) && self.downs == down )
	{
		wait( 0.05 );
		result = self codol_zmReviveToken( op + 1, coin );
	}
	self.zarena_coin_pending = undefined;
	if ( result == 1 && is_in_laststand( self ) && self.downs == down &&
	     ( !isDefined( self.zarena_laststand_resolved ) || !self.zarena_laststand_resolved ) )
	{
		if ( !isDefined( self.zarena_coins_spent ) )
			self.zarena_coins_spent = 0;
		self.zarena_coins_spent++;
		self close_revive_panel();
		codolprintln( "CoDOL zarena coliseum: down revive coin committed down=" + down + " rampage=" + int( rampage ) );
		self revive_in_place( down, true, rampage );
	}
	else
	{
		if ( result < 0 )
			self iPrintLnBold( "Revive coin could not be confirmed." );
		codolprintln( "CoDOL zarena coliseum: down coin failed down=" + down + " result=" + result );
		if ( isDefined( self.zarena_coin_panel_open ) && self.zarena_coin_panel_open )
		{
			self closeMenu( "respawnpopupmenurevive" );
			self.zarena_coin_panel_open = false;
		}
		self.zarena_coin_panel_count = -1;
	}
}

col_revive_hint_set( hint_key, state, label )
{
	if ( isDefined( self.colReviveHintKey ) && self.colReviveHintKey != hint_key )
		return;
	if ( isDefined( self.colReviveHintKey ) && self.colReviveHintKey == hint_key &&
	     isDefined( self.colReviveHintState ) && self.colReviveHintState == state )
		return;
	self.colReviveHintKey = hint_key;
	self.colReviveHintState = state;
	self forceUseHintOn( label );
}

col_revive_hint_clear( hint_key )
{
	if ( !isDefined( self.colReviveHintKey ) || self.colReviveHintKey != hint_key )
		return;
	self.colReviveHintKey = undefined;
	self.colReviveHintState = undefined;
	self forceUseHintOff();
}

col_revive_cleanup_watch( target, down, hint_key, icons )
{
	for ( ;; )
	{
		if ( level.gameEnded || !isDefined( target ) || !isAlive( target ) ||
		     !is_in_laststand( target ) || target.downs != down )
			break;
		wait( 0.1 );
	}
	for ( i = 0; i < icons.size; i++ )
	{
		if ( isDefined( icons[ i ] ) )
			icons[ i ] destroy();
	}
	players = getPlayers();
	if ( isDefined( players ) )
	{
		for ( i = 0; i < players.size; i++ )
		{
			if ( isDefined( players[ i ] ) )
				players[ i ] col_revive_hint_clear( hint_key );
		}
	}
}

// Do NOT register endon("laststand_over") here: this thread calls revive_in_place().
coop_revive_watch( down )
{
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "zarena_end_game" );

	hint_key = self getEntityNumber() * 1000000 + down;
	icons = [];
	foreach ( viewer in getPlayers() )
	{
		if ( !isDefined( viewer ) || viewer == self || viewer codolAvailableCurrentHudSlots( 0 ) < 1 )
			continue;
		icon = newClientHudElem( viewer );
		icon setShader( "waypoint_last_stand_localized", 8, 8 );
		icon setWaypoint( true, true, true );
		icon setTargetEnt( self );
		icon.color = ( 1, 0.85, 0.2 );
		icon.alpha = 1;
		icon.hidewheninmenu = true;
		icons[ icons.size ] = icon;
	}
	level thread col_revive_cleanup_watch( self, down, hint_key, icons );

	hold_ms = 0;
	was_reviving = false;
	for ( ;; )
	{
		wait( 0.1 );
		if ( !is_in_laststand( self ) || self.downs != down )
			return;
		if ( isDefined( self.zarena_coin_pending ) && self.zarena_coin_pending )
		{
			foreach ( ally in getPlayers() )
			{
				if ( isDefined( ally ) && ally != self )
					ally col_revive_hint_clear( hint_key );
			}
			continue;
		}
		reviving = false;
		instant_revive = false;
		foreach ( ally in getPlayers() )
		{
			if ( !isDefined( ally ) || ally == self )
				continue;
			if ( !isAlive( ally ) || ally.sessionstate != "playing" || is_in_laststand( ally ) ||
			     distanceSquared( ally.origin, self.origin ) > 75 * 75 )
			{
				ally col_revive_hint_clear( hint_key );
				continue;
			}
			if ( ally useButtonPressed() )
			{
				reviving = true;
				ally col_revive_hint_set( hint_key, 2, &"SCRIPT_COOP_REVIVING" );
				if ( ally maps\mp\gametypes\_zarena_coliseum_progression::has_skill( 106 ) )
				{
					instant_revive = true;
					break;
				}
			}
			else
			{
				ally col_revive_hint_set( hint_key, 1, &"SCRIPT_COOP_REVIVE" );
			}
		}
		self.colHumanReviving = reviving;
		if ( reviving != was_reviving )
		{
			was_reviving = reviving;
			shader = "waypoint_last_stand_localized";
			color = ( 1, 0.85, 0.2 );
			if ( reviving )
			{
				shader = "waypoint_revive";
				color = ( 0.35, 1, 0.45 );
			}
			for ( i = 0; i < icons.size; i++ )
			{
				if ( isDefined( icons[ i ] ) )
				{
					icons[ i ] setShader( shader, 8, 8 );
					icons[ i ].color = color;
				}
			}
		}
		if ( reviving )
		{
			if ( instant_revive )
				hold_ms = 3000;
			else
				hold_ms = hold_ms + 100;
			if ( hold_ms >= 3000 )
			{
				self revive_in_place( down, false, false );
				return;
			}
		}
		else
		{
			hold_ms = 0;
		}
	}
}

revive_in_place( down, used_coin, rampage )
{
	if ( level.gameEnded || !isAlive( self ) || self.sessionstate != "playing" ||
	     !is_in_laststand( self ) || self.downs != down )
		return;
	if ( isDefined( self.zarena_laststand_resolved ) && self.zarena_laststand_resolved )
		return;
	self.zarena_laststand_resolved = true;

	// Restore ALL authoritative player & engine state BEFORE emitting
	// "laststand_over", so no caller or sibling thread can terminate this
	// stand-up mid-sequence.
	self.laststand = false;
	self.ignoreme = false;
	self setDontTarget( false );
	self close_revive_panel();
	self laststandrevive();
	self.health = self.maxhealth;
	self allowAds( true );
	self setStance( "stand" );
	self enableOffhandWeapons();
	if ( used_coin )
		self.zarena_token_protect_until = getTime() + 4000;
	if ( rampage )
		self codol_zarenaQuad( true );

	if ( isDefined( level.laststandpistol ) && self hasWeapon( level.laststandpistol ) )
		self takeWeapon( level.laststandpistol );
	if ( isDefined( self.laststand_weapons ) )
	{
		for ( i = 0; i < self.laststand_weapons.size; i++ )
		{
			w = self.laststand_weapons[ i ];
			self giveWeapon( w );
			if ( used_coin )
			{
				self giveMaxAmmo( w );
			}
			else if ( !self restore_weapon_ammo_snapshot( w ) )
			{
				self giveStartAmmo( w );
			}
			if ( !used_coin )
			{
				alt = weaponAltWeaponName( w );
				if ( isDefined( alt ) && alt != "none" && alt != w && self hasWeapon( alt ) )
					self restore_weapon_ammo_snapshot( alt );
			}
		}
		if ( isDefined( self.laststand_weapon_current ) && self hasWeapon( self.laststand_weapon_current ) )
			self switchToWeapon( self.laststand_weapon_current );
		else if ( self.laststand_weapons.size > 0 )
			self switchToWeapon( self.laststand_weapons[ 0 ] );
	}
	self.laststand_weapons = undefined;
	self.laststand_weapon_ammo = undefined;
	self.laststand_weapon_current = undefined;

	self.zarenaLastDamageTime = getTime();
	self maps\mp\gametypes\_zarena_coliseum_progression::reapply_move_speed();
	self thread maps\mp\gametypes\_zarena_coliseum::coliseum_health_regen();
	self thread maps\mp\gametypes\_zarena_coliseum::coliseum_ammo_regen();
	codolprintln( "CoDOL zarena coliseum: player " + self getEntityNumber() + " revived in place down=" + down + " coin=" + int( used_coin ) );
	self notify( "laststand_over" );
}

on_player_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	if ( isDefined( self.zarena_respawn_requested ) && self.zarena_respawn_requested )
		return;
	self notify( "laststand_over" );
	self close_revive_panel();
	self.sessionstate = "dead";
	self laststandrevive();
	self.laststand = false;
	self.zarena_laststand_resolved = true;
	self.zarena_respawn_requested = true;
	if ( !isDefined( self.zarena_death_number ) )
		self.zarena_death_number = 0;
	self.zarena_death_number++;
	self.deaths++;
	self codol_zarenaQuad( false );
	codolprintln( "CoDOL zarena coliseum: player " + self getEntityNumber() + " killed #" + self.zarena_death_number );
	self thread offer_death_revive_coin( self.zarena_death_number );
}

offer_death_revive_coin( death )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	wait( 0.1 );
	if ( level.gameEnded || !self waiting_for_revive() || self.zarena_death_number != death )
		return;

	origin = ( 0, -450, 520 );
	focus = ( 0, 0, 268 );
	self.sessionstate = "spectator";
	self spawn( origin, vectorToAngles( focus - origin ) );
	self.health = 0;

	armed = false;
	rampage_armed = false;
	held_since = -1;
	rampage_held_since = -1;
	coin = self begin_coin_panel();
	started = getTime();

	while ( self waiting_for_revive() && self.zarena_death_number == death && !level.gameEnded )
	{
		if ( !isDefined( self.zarena_coin_pending ) )
		{
			count = self codol_zmReviveToken( 0, coin );
			if ( getTime() - started >= 2500 )
				self.zarena_coin_force = true;
			self refresh_revive_panel( count, coin );
			rampage_count = self.zarena_rampage_coin_count;
			if ( !isDefined( rampage_count ) || rampage_count < 0 )
				rampage_count = 0;

			if ( !self coin_selection_allowed() )
			{
				armed = false;
				rampage_armed = false;
				held_since = -1;
				rampage_held_since = -1;
				self.zarena_coin_menu_requested = 0;
				wait( 0.05 );
				continue;
			}
			use_pressed = self useButtonPressed();
			frag_pressed = self coin_key_rampage_held();
			if ( !use_pressed )
			{
				armed = true;
				held_since = -1;
			}
			else if ( armed && held_since < 0 )
				held_since = getTime();
			if ( !frag_pressed )
			{
				rampage_armed = true;
				rampage_held_since = -1;
			}
			else if ( rampage_armed && rampage_held_since < 0 )
				rampage_held_since = getTime();

			selected = 0;
			if ( isDefined( self.zarena_coin_menu_requested ) && self.zarena_coin_menu_requested )
				selected = self.zarena_coin_menu_requested;
			else if ( held_since >= 0 && getTime() - held_since >= 650 )
				selected = 1;
			else if ( rampage_held_since >= 0 && getTime() - rampage_held_since >= 650 )
				selected = 2;

			if ( selected )
			{
				self.zarena_coin_menu_requested = 0;
				armed = false;
				rampage_armed = false;
				held_since = -1;
				rampage_held_since = -1;
				rampage = ( selected == 2 );
				owned = count;
				if ( rampage )
					owned = rampage_count;
				if ( owned <= 0 )
				{
					self coin_open_checkout( selected, coin );
				}
				else if ( owned > 0 )
				{
					self.zarena_coin_pending = true;
					op = 1 + 3 * int( rampage );
					result = self codol_zmReviveToken( op, coin );
					while ( result == 0 && self waiting_for_revive() && self.zarena_death_number == death && !level.gameEnded )
					{
						wait( 0.05 );
						result = self codol_zmReviveToken( op + 1, coin );
					}
					self.zarena_coin_pending = undefined;
					if ( result == 1 && self waiting_for_revive() && self.zarena_death_number == death && !level.gameEnded )
					{
						if ( !isDefined( self.zarena_coins_spent ) )
							self.zarena_coins_spent = 0;
						self.zarena_coins_spent++;
						self close_revive_panel();
						self.zarena_token_protect_until = getTime() + 4000;
						self.zarena_respawn_requested = false;
						codolprintln( "CoDOL zarena coliseum: death revive coin committed death=" + death + " rampage=" + int( rampage ) );
						self thread maps\mp\gametypes\_zarena_coliseum::coliseum_spawn_body();
						if ( rampage )
							self codol_zarenaQuad( true );
						return;
					}
					if ( result < 0 )
						self iPrintLnBold( "Revive coin could not be confirmed." );
				}
			}
		}
		wait( 0.05 );
	}
	self close_revive_panel();
}

has_living_player()
{
	foreach ( player in getPlayers() )
	{
		if ( !isDefined( player ) || player.sessionteam != "allies" )
			continue;
		if ( ( isAlive( player ) && !is_in_laststand( player ) ) ||
		     ( isDefined( player.zarena_spawn_in_progress ) && player.zarena_spawn_in_progress ) )
			return true;
	}
	return false;
}

has_downed_or_pending_player()
{
	foreach ( player in getPlayers() )
	{
		if ( !isDefined( player ) || player.sessionteam != "allies" )
			continue;
		if ( is_in_laststand( player ) )
			return true;
		if ( player waiting_for_revive() &&
		     ( ( isDefined( player.zarena_coin_pending ) && player.zarena_coin_pending ) ||
		       ( isDefined( player.zarena_purchase_pending ) && player.zarena_purchase_pending &&
		         isDefined( player.zarena_purchase_deadline ) && getTime() < player.zarena_purchase_deadline ) ) )
			return true;
	}
	return false;
}

watch_team_wipe()
{
	level endon( "zarena_end_game" );
	level.zarena_wipe_deadline = undefined;

	for ( ;; )
	{
		wait( 0.2 );
		if ( level.gameEnded )
			return;
		players = getPlayers();
		if ( players.size < 1 )
			continue;

		if ( has_living_player() )
		{
			level.zarena_wipe_deadline = undefined;
			continue;
		}
		// While someone is still in laststand (e.g. holding E for revive coin
		// or waiting for bleedout), let bleedout_watch resolve them; once ALL
		// players are dead (none living, none downed), run a bounded 10s window
		// for death-screen revive coin before team wipe.
		if ( has_downed_or_pending_player() )
		{
			// If everyone is downed (0 standing, >0 downed) and NO ONE has a
			// revive coin query/stock > 0 after 6 seconds, bleedout_watch still
			// bounds solo to 20s and coop to 45s.
			continue;
		}
		if ( !isDefined( level.zarena_wipe_deadline ) )
		{
			window_ms = 10000;
			// If all players already have confirmed 0 coins, shorten wipe delay to 4s.
			any_coin = false;
			foreach ( p in players )
			{
				if ( !isDefined( p ) )
					continue;
				c = p.zarena_coin_panel_count;
				rc = p.zarena_coin_panel_rampage_count;
				if ( !isDefined( c ) || c > 0 || ( isDefined( rc ) && rc > 0 ) )
					any_coin = true;
			}
			if ( !any_coin )
				window_ms = 4000;
			level.zarena_wipe_deadline = getTime() + window_ms;
			codolprintln( "CoDOL zarena coliseum: wipe window time=" + getTime() + " deadline=" + level.zarena_wipe_deadline );
			continue;
		}
		if ( getTime() >= level.zarena_wipe_deadline )
		{
			// Re-verify right before final settlement so a concurrent last-ms
			// revive commit cannot race with team wipe.
			if ( has_living_player() || has_downed_or_pending_player() )
			{
				level.zarena_wipe_deadline = undefined;
				continue;
			}
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_finish_match( false, "coliseum_team_wipe" );
			return;
		}
	}
}
