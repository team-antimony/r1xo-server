// Modified for r1xo-server (2026-12-28): toggle retail legacy-menu cursor/input dvar "2711" around Survival kiosk menus.
// Modified for r1xo-server (2026-12-31): sync Body Armor HUD when armor is purchased at the kiosk.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.survival_kiosk_locker = "kiosk_survival_money_locker";
	level.survival_kiosk_support = "kiosk_survival_money_killstreak";
	precacheMenu( level.survival_kiosk_locker );
	precacheMenu( level.survival_kiosk_support );
	precacheString( &"KIOSKS_USE_LOCKER" );
	precacheString( &"KIOSKS_USE_KILLSTREAK" );
	precacheString( &"KIOSKS_ARMORY_OWNED" );
	precacheShader( "kiosk_ammo" );
	precacheShader( "kiosk_ammo_minimap" );
	precacheShader( "kiosk_support" );
	precacheShader( "kiosk_support_minimap" );
	level.survival_kiosk_terminals = [];
	support = getEntArray( "kiosk_killstreak", "targetname" );
	level.survival_radar_slots = 32 - level.survival_lockers.size - support.size;
	if ( isDefined( level.coop_survival_plus ) && level.coop_survival_plus )
		initPlus();
	foreach ( upgraded in getEntArray( "kiosk_upgraded", "targetname" ) )
	{
		upgraded hide();
		upgraded setContents( 0 );
	}
	foreach ( terminal in level.survival_lockers )
		terminal setupTerminal( level.survival_kiosk_locker, &"KIOSKS_USE_LOCKER", "kiosk_ammo" );
	foreach ( terminal in support )
		terminal setupTerminal( level.survival_kiosk_support, &"KIOSKS_USE_KILLSTREAK", "kiosk_support" );
	if ( isDefined( level.survival_key_terminals ) )
	{
		foreach ( terminal in level.survival_key_terminals )
			terminal setupTerminal( undefined, &"KIOSKS_USE_KEY", "kiosk_reinforcements" );
		level thread watchKeyReceipt();
	}
	level thread clearMarkers();
	level.survival_kiosk_price = [];
	level.survival_kiosk_support_title = [];
	for ( index = 90; index <= 99; index++ )
		level.survival_kiosk_price[index] = int( tableLookup( "mp/kiosks.csv", 0, "" + index, 3 ) );
	for ( index = 96; index <= 99; index++ )
		precacheSupportTitle( index );
	if ( isDefined( level.survival_key_terminals ) )
	{
		for ( index = 300; index <= 303; index++ )
			level.survival_kiosk_price[index] = int( tableLookup( "mp/kiosks.csv", 0, "" + index, 3 ) );
		for ( index = 302; index <= 303; index++ )
			precacheSupportTitle( index );
	}
	// Passives available from the Survival ammo locker.
	level.survival_kiosk_perks = strTok(
		"specialty_blindeye specialty_flakjacket specialty_hardline specialty_lightweight specialty_medic " +
		"specialty_fasthands specialty_paint specialty_scavenger specialty_toughness " +
		"specialty_awareness specialty_dexterity specialty_heartbreaker specialty_marathon specialty_tactical_mask", " " );
}

precacheSupportTitle( index )
{
	title = tableLookupIString( "mp/kiosks.csv", 0, "" + index, 4 );
	precacheString( title );
	level.survival_kiosk_support_title[index] = title;
}

initPlus()
{
	level.survival_key_terminals = getEntArray( "kiosk_mtx", "targetname" );
	level.survival_radar_slots -= level.survival_key_terminals.size;
	level.survival_key_input = ::useKey;
	level.survival_kiosk_black_locker = "kiosk_survival_black_market_locker";
	level.survival_kiosk_black_support = "kiosk_survival_black_market_killstreak";
	precacheMenu( level.survival_kiosk_black_locker );
	precacheMenu( level.survival_kiosk_black_support );
	precacheItem( "killstreak_consumable_mp" );
	precacheString( &"KIOSKS_USE_KEY" );
	precacheString( &"KIOSKS_USE_KEY_NEAR_MTX_KIOSK" );
	precacheString( &"KIOSKS_USE_BLACKMARKET" );
	precacheString( &"KIOSKS_HACKED" );
	foreach ( marker in strTok( "kiosk_reinforcements kiosk_ammo_upgraded kiosk_support_upgraded " +
		"kiosk_ammo_disabled kiosk_support_disabled kiosk_ammo_upgraded_disabled kiosk_support_upgraded_disabled", " " ) )
	{
		precacheShader( marker );
		precacheShader( marker + "_minimap" );
	}
	maps\mp\gametypes\_survival_plus_airdrop::init();
}

setupTerminal( menu, hint, marker )
{
	self.survival_kiosk_menu = menu;
	self.survival_kiosk_hint = hint;
	self.survival_kiosk_icon = marker;
	self.survival_kiosk_use_point = self codol_setupSurvivalKioskCollision();
	self.survival_kiosk_world_marker = newHudElem();
	self.survival_kiosk_world_marker.x = self.survival_kiosk_use_point[0];
	self.survival_kiosk_world_marker.y = self.survival_kiosk_use_point[1];
	self.survival_kiosk_world_marker.z = self.survival_kiosk_use_point[2] + 24;
	self.survival_kiosk_world_marker.archived = false;
	self.survival_kiosk_world_marker.hidewheninmenu = true;
	self.survival_kiosk_world_marker setShader( marker, 16, 16 );
	self.survival_kiosk_world_marker setWaypoint( true, true, false );
	// Keep kiosk objectives at the end of the bank, after enemy radar contacts.
	self.survival_kiosk_objective = level.survival_radar_slots + level.survival_kiosk_terminals.size;
	objective_add( self.survival_kiosk_objective, "active", self.origin );
	objective_icon( self.survival_kiosk_objective, marker + "_minimap" );
	level.survival_kiosk_terminals[level.survival_kiosk_terminals.size] = self;
}

clearMarkers()
{
	level waittill( "game_ended" );
	foreach ( station in level.survival_kiosk_terminals )
	{
		if ( isDefined( station.survival_kiosk_world_marker ) )
		{
			station.survival_kiosk_world_marker destroy();
			objective_delete( station.survival_kiosk_objective );
		}
	}
}

inRange( station )
{
	if ( !isDefined( station ) )
		return false;
	eye = self getEye();
	point = station.survival_kiosk_use_point;
	if ( distanceSquared( eye, point ) > 128 * 128 )
		return false;
	trace = bulletTrace( eye, point, false, self );
	return trace["fraction"] == 1;
}

lookingAt( station )
{
	delta = station.survival_kiosk_use_point - self getEye();
	forward = anglesToForward( self getPlayerAngles() );
	if ( vectorDot( forward, vectorNormalize( delta ) ) >= 0.65 )
		return true;

	// At the crate edge its lid is steeply below standing eye height.
	// Accept a level aim into the crate while in immediate reach.
	flat = ( delta[0], delta[1], 0 );
	return distanceSquared( ( 0, 0, 0 ), flat ) <= 48 * 48 &&
		vectorDot( forward, vectorNormalize( flat ) ) >= 0.65;
}

available()
{
	return !level.gameEnded && self maps\mp\gametypes\_survival_laststand::standing() &&
		!isDefined( self.codolRewardUseWeapon ) && !isDefined( self.usingRemote ) &&
		!isDefined( self maps\mp\gametypes\_survival_laststand::nearby() );
}

isSupportMenu( menu )
{
	return isDefined( menu ) && ( menu == level.survival_kiosk_support ||
		( isDefined( level.survival_kiosk_black_support ) && menu == level.survival_kiosk_black_support ) );
}

updateMarker()
{
	if ( !isDefined( self.survival_kiosk_world_marker ) )
		return;
	marker = self.survival_kiosk_icon;
	if ( isDefined( self.survival_kiosk_hacks ) && self.survival_kiosk_hacks > 0 )
		marker += "_disabled";
	self.survival_kiosk_world_marker setShader( marker, 16, 16 );
	self.survival_kiosk_world_marker setWaypoint( true, true, false );
	objective_icon( self.survival_kiosk_objective, marker + "_minimap" );
}

setHacked( hacked )
{
	if ( !isDefined( self ) || !isDefined( hacked ) ||
		!isDefined( self.survival_kiosk_menu ) || !isDefined( self.survival_kiosk_world_marker ) )
		return;
	if ( !isDefined( self.survival_kiosk_hacks ) )
		self.survival_kiosk_hacks = 0;
	if ( hacked )
		self.survival_kiosk_hacks = int( self.survival_kiosk_hacks ) + 1;
	else
		self.survival_kiosk_hacks = max( 0, int( self.survival_kiosk_hacks ) - 1 );
	self updateMarker();
}

isHacked()
{
	return isDefined( self.survival_kiosk_hacks ) && self.survival_kiosk_hacks > 0;
}

useKey( hasReward )
{
	if ( isDefined( level.survival_plus_key_period ) || !self available() )
		return false;
	foreach ( station in level.survival_key_terminals )
		if ( self inRange( station ) )
		{
			if ( !maps\mp\gametypes\_survival_plus_airdrop::canDeliver() )
				self iPrintLn( &"SURVIVAL_EVENTS_KEY_AIRDROP_UNAVAILABLE" );
			else if ( !isDefined( level.survival_key_pending ) )
			{
				level.survival_key_pending = self;
				level thread activateKey( self );
			}
			return true;
		}
	if ( !hasReward )
		self iPrintLn( &"KIOSKS_USE_KEY_NEAR_MTX_KIOSK" );
	return !hasReward;
}

watchKeyHud()
{
	self endon( "disconnect" );
	if ( self.isbot || !level.survival_key_terminals.size )
		return;
	key = self codolAvailableSurvivalKey();
	while ( key < 0 && !level.gameEnded && !isDefined( level.survival_plus_key_period ) )
	{
		wait 0.25;
		key = self codolAvailableSurvivalKey();
	}
	if ( key <= 0 || level.gameEnded || isDefined( level.survival_plus_key_period ) )
		return;

	frame = self keyHudElem( -27, -262, 0 );
	frame setShader( "specialty_bg_1", 30, 30 );
	icon = self keyHudElem( -27, -262, 1 );
	icon setShader( maps\mp\gametypes\_survival_plus_airdrop::keyShader( key ), 25, 25 );
	bind = self keyHudElem( -17, -253, 2 );
	bind.font = "objective";
	bind.color = ( 1, 0.54, 0.19 );
	bind setText( "[{+actionslot 5}]" );
	while ( !level.gameEnded && !isDefined( level.survival_plus_key_period ) )
		wait 0.1;
	bind destroy();
	icon destroy();
	frame destroy();
}

keyHudElem( x, y, sort )
{
	elem = newClientHudElem( self );
	elem.archived = false;
	elem.horzAlign = "right_adjustable";
	elem.vertAlign = "bottom";
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.x = x;
	elem.y = y;
	elem.sort = sort;
	elem.hidewhendead = true;
	elem.hidewheninmenu = true;
	return elem;
}

activateKey( user )
{
	key = -1;
	while ( !level.gameEnded && isDefined( user ) && key < 0 )
	{
		key = user codolUseSurvivalKey();
		if ( key < 0 )
			wait 0.05;
	}
	level.survival_key_pending = undefined;
	if ( key > 0 && !level.gameEnded )
		applyKey( key, user );
	else if ( key == 0 && !level.gameEnded && isDefined( user ) )
		user iPrintLn( &"SURVIVAL_EVENTS_KEY_AIRDROP_UNAVAILABLE" );
}

watchKeyReceipt()
{
	level endon( "game_ended" );
	while ( !isDefined( level.survival_plus_key_period ) && !level.gameEnded )
	{
		// The authoritative debit can finish after its original owner quits.
		key = codolGetSurvivalKey();
		if ( key > 0 )
		{
			user = undefined;
			if ( isDefined( level.survival_key_pending ) )
				user = level.survival_key_pending;
			applyKey( key, user );
		}
		wait 0.1;
	}
}

applyKey( key, user )
{
	if ( isDefined( level.survival_plus_key_period ) )
		return;
	if ( isDefined( user ) )
		user codolPlaySurvivalKeyAnimation();
	upgradeStations();
	keySplash = "consumable_silverKeyUsed";
	upgradeSplash = "kiosk_silver_key_upgrade";
	if ( key == 2 )
	{
		keySplash = "consumable_goldKeyUsed";
		upgradeSplash = "kiosk_gold_key_upgrade";
	}
	foreach ( player in level.players )
		if ( isDefined( player.survival_cash ) )
		{
			if ( isDefined( user ) && player == user )
				player ShowHudSplash( keySplash, 0 );
			player ShowHudSplash( upgradeSplash, 1 );
		}
	maps\mp\gametypes\_survival_plus_airdrop::activate( key );
}

upgradeStations()
{
	foreach ( player in level.players )
		if ( isDefined( player.survival_kiosk_station ) )
			player close();
	upgradedModels = getEntArray( "kiosk_upgraded", "targetname" );
	foreach ( station in level.survival_kiosk_terminals )
	{
		if ( !isDefined( station.survival_kiosk_menu ) )
		{
			station.survival_kiosk_world_marker destroy();
			station.survival_kiosk_world_marker = undefined;
			objective_delete( station.survival_kiosk_objective );
			continue;
		}
		if ( station.survival_kiosk_menu == level.survival_kiosk_support )
		{
			station.survival_kiosk_menu = level.survival_kiosk_black_support;
			station.survival_kiosk_icon = "kiosk_support_upgraded";
			modelName = "coop_evac_case_support_upgrade";
		}
		else
		{
			station.survival_kiosk_menu = level.survival_kiosk_black_locker;
			station.survival_kiosk_icon = "kiosk_ammo_upgraded";
			modelName = "coop_evac_case_ammo_upgrade";
		}
		// Some signed maps have only the base box. Swap it only when its replacement exists.
		replacement = undefined;
		closest = 48 * 48;
		foreach ( upgraded in upgradedModels )
		{
			dist = distanceSquared( station.origin, upgraded.origin );
			if ( upgraded.model == modelName && dist < closest )
			{
				replacement = upgraded;
				closest = dist;
			}
		}
		if ( isDefined( replacement ) )
		{
			replacement show();
			station hide();
		}
		station.survival_kiosk_hint = &"KIOSKS_USE_BLACKMARKET";
		station updateMarker();
	}
}

aimedTerminal()
{
	foreach ( station in level.survival_kiosk_terminals )
		if ( isDefined( station.survival_kiosk_world_marker ) && self inRange( station ) &&
			( !isDefined( station.survival_kiosk_menu ) || self lookingAt( station ) ) )
			return station;
	return undefined;
}

watch()
{
	self endon( "disconnect" );
	self thread responses();
	hinted = undefined;
	lastHint = undefined;
	pending = undefined;
	openUntil = 0;
	pressed = self kioskUseDown();
	while ( !level.gameEnded )
	{
		available = self available();
		down = self kioskUseDown();
		station = undefined;
		if ( isDefined( self.survival_kiosk_station ) )
		{
			if ( !available || !self inRange( self.survival_kiosk_station ) || self.survival_kiosk_station isHacked() )
				self close();
			else if ( isDefined( self.survival_kiosk_change ) && down && !pressed )
			{
				self close();
				station = self.survival_kiosk_return_station;
			}
			else
			{
				self syncWallet();
				if ( isSupportMenu( self.survival_kiosk_station.survival_kiosk_menu ) )
					self syncSupportStatus( self.survival_kiosk_station.survival_kiosk_menu );
				// The stock popup hides the world HUD. Keep its use hint published
				// so local dismissal can reveal it without waiting for a reply.
				if ( !isDefined( self.survival_kiosk_change ) )
					station = self.survival_kiosk_station;
			}
		}
		else
		{
			self restoreWallet();
			if ( !available || !self inRange( self.survival_kiosk_return_station ) )
				self.survival_kiosk_return_station = undefined;
			if ( available && !isDefined( self.survival_plus_crate ) &&
				!isDefined( self.survival_plus_event_use ) )
			{
				station = self aimedTerminal();
				if ( !isDefined( station ) )
					station = self.survival_kiosk_return_station;
			}
		}

		if ( isDefined( station ) && down && !pressed )
		{
			pending = station;
			openUntil = getTime() + 1000;
		}
		// Wallet publication can wait behind the client's reliable commands.
		// Keep this F press pending while the same terminal is still usable.
		if ( isDefined( pending ) &&
			( !isDefined( station ) || station != pending || getTime() >= openUntil ||
			  !isDefined( station.survival_kiosk_menu ) || station isHacked() || self open( station ) ) )
			pending = undefined;
		if ( isDefined( station ) )
		{
			hint = station.survival_kiosk_hint;
			if ( station isHacked() )
				hint = &"KIOSKS_HACKED";
			if ( !isDefined( hinted ) || hinted != station || lastHint != hint )
				self forceUseHintOn( hint );
			lastHint = hint;
		}
		else if ( isDefined( hinted ) && !isDefined( self.survival_plus_crate ) )
			self forceUseHintOff();
		hinted = station;
		pressed = down;
		wait 0.05;
	}
	if ( isDefined( hinted ) )
		self forceUseHintOff();
	self close();
}

kioskUseDown()
{
	return self useButtonPressed() && !isDefined( self.survival_plus_crate );
}

open( station )
{
	if ( !self available() || !self inRange( station ) || !isDefined( station.survival_kiosk_menu ) ||
		station isHacked() || !self syncWallet( true ) )
		return false;
	menu = station.survival_kiosk_menu;
	if ( isSupportMenu( menu ) )
		self syncSupportStatus( menu );
	// Clear the popup stack before closing the local in-game backpack.
	reset = self closepopupMenu();
	if ( reset == 1 )
	{
		self closeMenu( menu );
		self closeInGameMenu();
	}
	// Retail 3.19 routes legacy .menu cursor draw (0x604600), mouse hover (0x60B630),
	// and click dispatch (0x60B400) only when dvar "2711" is 1.
	self setClientDvar( "2711", "1" );
	// Acquire UI input, then activate the kiosk through the retail popup path
	// so the client locks player POV and renders the mouse cursor.
	opened = reset == 1 && self openMenu( menu ) == 1;
	if ( !opened || self openpopupMenu( menu ) != 1 )
	{
		if ( opened )
			self closeMenu( menu );
		self setClientDvar( "2711", "0" );
		self clearSupportStatus();
		self restoreWallet();
		return false;
	}
	self.survival_kiosk_station = station;
	self.survival_kiosk_return_station = undefined;
	return true;
}

close()
{
	if ( isDefined( self.survival_kiosk_station ) )
	{
		self.survival_kiosk_return_station = self.survival_kiosk_station;
		if ( isDefined( self.survival_kiosk_change ) )
		{
			self closepopupMenu();
			self closeMenu( "changeclass_marines" );
			self closeInGameMenu();
		}
		else
		{
			self closepopupMenu( self.survival_kiosk_station.survival_kiosk_menu );
			self closeMenu( self.survival_kiosk_station.survival_kiosk_menu );
		}
		self.survival_kiosk_station = undefined;
		self.survival_kiosk_change = undefined;
	}
	self setClientDvar( "2711", "0" );
	self clearSupportStatus();
	self restoreWallet();
}

syncSupportStatus( menu )
{
	mask = 0;
	bit = 1;
	for ( index = 96; index <= 99; index++ )
	{
		if ( self maps\mp\gametypes\_survival_support::owns( index ) )
			mask += bit;
		bit *= 2;
	}
	if ( isDefined( level.survival_kiosk_black_support ) && menu == level.survival_kiosk_black_support )
		for ( index = 302; index <= 303; index++ )
		{
			if ( self maps\mp\gametypes\_survival_support::owns( index ) )
				mask += bit;
			bit *= 2;
		}
	if ( isDefined( self.survival_kiosk_owned_mask ) && self.survival_kiosk_owned_mask == mask )
		return;
	self setClientDvar( "codol_survival_kiosk_owned", mask );
	self.survival_kiosk_owned_mask = mask;
	self syncSupportLabels( mask );
}

syncSupportLabels( mask )
{
	self clearSupportLabels();
	if ( !mask )
		return;
	available = self codolAvailableCurrentHudSlots( 0 );
	if ( !available )
		return;
	self.survival_kiosk_support_labels = [];
	owners = [];
	bit = 1;
	for ( slot = 0; slot < 6; slot++ )
	{
		if ( int( mask / bit ) % 2 )
			owners[owners.size] = slot;
		bit *= 2;
	}
	for ( row = 0; row < owners.size; row++ )
	{
		slot = owners[row];
		// Match each held item's signed title in the support menu's row order.
		label = newClientHudElem( self );
		label.archived = false;
		label.foreground = true;
		label.hidewheninmenu = false;
		label.hidewhendead = true;
		label.alignx = "right";
		label.horzalign = "right";
		label.vertalign = "top";
		label.x = -20;
		label.y = 28 + slot * 18;
		label.fontScale = 1;
		label.color = ( 1, 1, 0 );
		self.survival_kiosk_support_labels[slot] = label;
		if ( row + 1 == available && row + 1 < owners.size )
		{
			setCombinedSupportLabel( label, owners, row );
			return;
		}
		label setText( supportTitle( slot ), "  ", &"KIOSKS_ARMORY_OWNED" );
	}
}

supportTitle( slot )
{
	index = 96 + slot;
	if ( slot >= 4 )
		index = 298 + slot;
	return level.survival_kiosk_support_title[index];
}

setCombinedSupportLabel( label, owners, start )
{
	// The Plus HUD can have only five free current slots with six items held.
	// Use the last slot for the remaining titles in their original order.
	titles = [];
	separators = [];
	for ( i = 0; i < 6; i++ )
	{
		titles[i] = "";
		separators[i] = "";
		if ( start + i < owners.size )
		{
			titles[i] = supportTitle( owners[start + i] );
			separators[i] = " / ";
		}
	}
	label setText( &"KIOSKS_ARMORY_OWNED", "  ", titles[0], separators[1], titles[1],
		separators[2], titles[2], separators[3], titles[3], separators[4], titles[4], separators[5], titles[5] );
}

clearSupportLabels()
{
	if ( isDefined( self.survival_kiosk_support_labels ) )
	{
		foreach ( label in self.survival_kiosk_support_labels )
			label destroy();
		self.survival_kiosk_support_labels = undefined;
	}
}

clearSupportStatus()
{
	self clearSupportLabels();
	if ( !isDefined( self.survival_kiosk_owned_mask ) )
		return;
	if ( self.survival_kiosk_owned_mask != 0 )
		self setClientDvar( "codol_survival_kiosk_owned", 0 );
	self.survival_kiosk_owned_mask = undefined;
}

availablePerks()
{
	choices = [];
	if ( isDefined( self.survival_kiosk_perks_full ) && self.survival_kiosk_perks_full )
		return choices;
	foreach ( perk in level.survival_kiosk_perks )
		if ( !self hasPerk( perk ) )
			choices[choices.size] = perk;
	return choices;
}

syncWallet( opening )
{
	choices = self availablePerks();
	if ( !isDefined( opening ) && isDefined( self.survival_kiosk_wallet_cash ) &&
		self.survival_kiosk_wallet_cash == self.survival_cash &&
		self.survival_kiosk_wallet_perks == choices.size )
		return true;
	if ( !self codol_publishSurvivalWallet( self.survival_cash, choices.size ) )
		return false;
	self.survival_kiosk_wallet_cash = self.survival_cash;
	self.survival_kiosk_wallet_perks = choices.size;
	return true;
}

restoreWallet()
{
	if ( isDefined( self.survival_kiosk_wallet_cash ) && self codol_publishSurvivalWallet() )
	{
		self.survival_kiosk_wallet_cash = undefined;
		self.survival_kiosk_wallet_perks = undefined;
	}
}

canBuy( index )
{
	return self available() && self inRange( self.survival_kiosk_station ) &&
		!( self.survival_kiosk_station isHacked() ) &&
		isDefined( level.survival_kiosk_price[index] ) && level.survival_kiosk_price[index] > 0 &&
		self.survival_cash >= level.survival_kiosk_price[index];
}

debit( index )
{
	price = level.survival_kiosk_price[index];
	self.survival_cash -= price;
	self codol_publishSurvivalWallet( self.survival_cash, self availablePerks().size );
	self maps\mp\gametypes\_survival::updateCornerCash();
	self.survival_kiosk_wallet_cash = self.survival_cash;
	if ( isDefined( level.coop_survival_plus ) && level.coop_survival_plus )
		self maps\mp\gametypes\_survival_match::recordChallengeProgress( "ch_survival_spend_cash", price );
	codolPrintLn( "CoDOL Survival kiosk: purchase_" + index + " cash=" + self.survival_cash );
}

refill()
{
	filled = false;
	// Pickups can replace a loadout slot without changing the saved backpack.
	foreach ( weapon in self getWeaponsListPrimaries() )
	{
		if ( weapon == "none" || !self hasWeapon( weapon ) )
			continue;
		stock = self getWeaponAmmoStock( weapon );
		self giveMaxAmmo( weapon );
		if ( self getWeaponAmmoStock( weapon ) > stock )
			filled = true;
	}
	// Refill lethal, special, and tactical offhands up to their loadout ammo count (e.g. 2 with Tactician).
	for ( slot = 0; slot <= 2; slot++ )
	{
		weapon = self getOffhandEquipment( slot );
		if ( !isDefined( weapon ) || weapon == "none" || !self hasWeapon( weapon ) )
			continue;
		targetAmmo = 1;
		if ( isDefined( self.codolEquipmentAmmo ) && isDefined( self.codolEquipmentAmmo[weapon] ) &&
			self.codolEquipmentAmmo[weapon] > 1 )
			targetAmmo = self.codolEquipmentAmmo[weapon];
		current = self getAmmoCount( weapon );
		if ( current >= targetAmmo )
			continue;
		self setWeaponAmmoClip( weapon, targetAmmo );
		if ( self getAmmoCount( weapon ) > current )
			filled = true;
	}
	return filled;
}

buyPerks( index )
{
	if ( !self canBuy( index ) )
		return false;
	count = int( tableLookup( "mp/kiosks.csv", 0, "" + index, 7 ) );
	choices = self availablePerks();
	if ( count <= 0 || choices.size < count )
		return false;
	// Grant one or two distinct effects before debiting cash.
	available = choices.size;
	applied = [];
	for ( i = 0; i < count; i++ )
	{
		pick = randomInt( available );
		perk = choices[pick];
		available--;
		choices[pick] = choices[available];
		if ( !self codol_setAdditionalPerk( perk ) )
		{
			foreach ( previous in applied )
				self unsetPerk( previous );
			if ( applied.size == 0 )
			{
				self.survival_kiosk_perks_full = true;
				self syncWallet();
			}
			return false;
		}
		applied[applied.size] = perk;
	}
	if ( !isDefined( self.survival_purchased_perks ) )
		self.survival_purchased_perks = [];
	foreach ( perk in applied )
		self.survival_purchased_perks[perk] = true;
	self debit( index );
	return true;
}

responses()
{
	self endon( "disconnect" );
	while ( !level.gameEnded )
	{
		self waittill( "menuresponse", menu, response );
		self handle( menu, response );
	}
}

handle( menu, response )
{
	if ( !isDefined( self.survival_kiosk_station ) )
		return;
	if ( !self available() || !self inRange( self.survival_kiosk_station ) )
	{
		self close();
		return;
	}
	if ( isDefined( self.survival_kiosk_change ) )
	{
		if ( menu != "changeclass" && menu != "class" && menu != "changeclass_marines" && menu != "changeclass_opfor" )
			return;
		if ( response == "quit" || response == "back" || response == "cancel" )
			self close();
		else if ( self canBuy( 91 ) && self maps\mp\gametypes\_survival_backpack::select( response, true ) )
		{
			self debit( 91 );
			self playLocalSound( "kiosk_locker" );
			self maps\mp\gametypes\_survival_backpack::give();
			self maps\mp\gametypes\_survival_support::refresh();
			self close();
		}
		return;
	}
	// The retail client returns slot -1 when a local menu action has no
	// registered owner name. Only the server's open kiosk can consume it.
	if ( menu == "-1" )
		menu = self.survival_kiosk_station.survival_kiosk_menu;
	else if ( menu != self.survival_kiosk_station.survival_kiosk_menu )
		return;
	if ( response == "quit" || response == "back" || response == "cancel" || response == "close" )
	{
		self close();
		return;
	}
	if ( isSupportMenu( menu ) )
	{
		for ( index = 96; index <= 99; index++ )
			if ( response == "purchase_" + index )
			{
				if ( !self buySupport( index ) )
					self playLocalSound( "kiosk_invalid_purchase" );
				return;
			}
		if ( isDefined( level.survival_kiosk_black_support ) && menu == level.survival_kiosk_black_support )
			for ( index = 302; index <= 303; index++ )
				if ( response == "purchase_" + index )
				{
					if ( !self buySupport( index ) )
						self playLocalSound( "kiosk_invalid_purchase" );
					return;
				}
		return;
	}
	if ( isDefined( level.survival_kiosk_black_locker ) && menu == level.survival_kiosk_black_locker )
	{
		if ( response == "purchase_300" )
		{
			if ( self canBuy( 300 ) && self maps\mp\gametypes\_survival_plus_airdrop::orderArmor() )
			{
				self debit( 300 );
				self playLocalSound( "kiosk_armor" );
				self close();
			}
			else
				self playLocalSound( "kiosk_invalid_purchase" );
			return;
		}
		if ( response == "purchase_301" )
		{
			if ( self canBuy( 301 ) && maps\mp\gametypes\_survival_plus_airdrop::orderExtraMoney() )
			{
				self debit( 301 );
				self playLocalSound( "kiosk_locker" );
				self close();
			}
			else
				self playLocalSound( "kiosk_invalid_purchase" );
			return;
		}
	}
	if ( response == "purchase_90" )
	{
		if ( self canBuy( 90 ) && self refill() )
		{
			self debit( 90 );
			self playLocalSound( "kiosk_ammo" );
			self close();
		}
		else
			self playLocalSound( "kiosk_invalid_purchase" );
	}
	else if ( response == "purchase_91" )
	{
		if ( self canBuy( 91 ) )
		{
			self setClientDvar( "2711", "0" );
			self closepopupMenu();
			self closeMenu( menu );
			self.survival_kiosk_change = true;
			if ( self openpopupMenu( "changeclass_marines" ) != 1 )
				self close();
		}
		else
			self playLocalSound( "kiosk_invalid_purchase" );
	}
	else if ( response == "purchase_92" )
	{
		if ( self canBuy( 92 ) && self.survival_armor < 100 )
		{
			self.survival_armor = 100;
			self maps\mp\gametypes\_r1xo_survival_hud_ext::updateArmorHud();
			self debit( 92 );
			self playLocalSound( "kiosk_armor" );
			self close();
		}
		else
			self playLocalSound( "kiosk_invalid_purchase" );
	}
	else if ( response == "purchase_93" )
	{
		if ( self buyPerks( 93 ) )
		{
			self playLocalSound( "kiosk_perk_1" );
			self close();
		}
		else
			self playLocalSound( "kiosk_invalid_purchase" );
	}
	else if ( response == "purchase_94" )
	{
		if ( self buyPerks( 94 ) )
		{
			self playLocalSound( "kiosk_perk_2" );
			self close();
		}
		else
			self playLocalSound( "kiosk_invalid_purchase" );
	}
	else if ( response == "purchase_95" )
	{
		if ( self canBuy( 95 ) )
		{
			if ( !isDefined( self.survival_self_revives ) )
				self.survival_self_revives = 0;
			self.survival_self_revives++;
			self.survival_self_revive = true;
			self debit( 95 );
			self playLocalSound( "kiosk_perk_1" );
			self close();
		}
		else
			self playLocalSound( "kiosk_invalid_purchase" );
	}
}


buySupport( index )
{
	if ( !self canBuy( index ) || !self maps\mp\gametypes\_survival_support::grant( index ) )
		return false;
	self debit( index );
	self playLocalSound( "kiosk_locker" );
	self close();
	return true;
}

// A single concrete offer per terminal. Never enter a player's popup, spend
// an account key or silently switch items when prices or equipment change.
escortOffer( menu )
{
	if ( !self available() || isDefined( self.survival_kiosk_station ) || !isDefined( level.survival_kiosk_terminals ) )
		return;
	best = -1;
	foreach ( station in level.survival_kiosk_terminals )
	{
		if ( !isDefined( station ) || !isDefined( station.survival_kiosk_world_marker ) ||
		     !isDefined( station.survival_kiosk_menu ) || station isHacked() )
			continue;
		cost = self common_scripts\_pve_companion::aimCost( menu, station.survival_kiosk_use_point, 76 );
		if ( cost < 0 || ( best >= 0 && cost >= best ) )
			continue;
		index = 90;
		title = "补充弹药";
		if ( isSupportMenu( station.survival_kiosk_menu ) )
		{
			index = undefined;
			for ( i = 96; i <= 99; i++ )
			{
				if ( !isDefined( level.survival_support_rewards[i] ) || self maps\mp\gametypes\_survival_support::owns( i ) ||
				     !isDefined( level.survival_kiosk_price[i] ) || level.survival_kiosk_price[i] <= 0 )
					continue;
				if ( !isDefined( index ) || level.survival_kiosk_price[i] < level.survival_kiosk_price[index] )
					index = i;
			}
			if ( !isDefined( index ) )
				continue;
			title = "购买支援 " + level.survival_support_rewards[index];
		}
		else if ( self.survival_armor < 100 )
		{
			index = 92;
			title = "补充护甲";
		}
		price = level.survival_kiosk_price[index];
		if ( !isDefined( price ) || price <= 0 )
			continue;
		point = self common_scripts\_pve_companion::approach( station.survival_kiosk_use_point, 82 );
		if ( !isDefined( point ) )
			continue;
		best = cost;
		job = common_scripts\_pve_companion::offer( title + "  现金 " + price, point, 44 );
		job.station = station;
		job.kind = station.survival_kiosk_menu;
		job.item = index;
		job.price = price;
		menu.buy = job;
	}
}

escortBuy( job, bot )
{
	station = job.station;
	index = job.item;
	if ( !self available() || isDefined( self.survival_kiosk_station ) || !isDefined( station ) ||
	     !isDefined( station.survival_kiosk_world_marker ) || !isDefined( station.survival_kiosk_menu ) ||
	     station.survival_kiosk_menu != job.kind || station isHacked() || !bot inRange( station ) ||
	     !isDefined( level.survival_kiosk_price[index] ) || level.survival_kiosk_price[index] != job.price ||
	     job.price <= 0 || self.survival_cash < job.price )
		return false;
	if ( isSupportMenu( job.kind ) )
	{
		if ( index < 96 || index > 99 || !self maps\mp\gametypes\_survival_support::grant( index ) )
			return false;
	}
	else if ( index == 92 && self.survival_armor < 100 )
	{
		self.survival_armor = 100;
		self maps\mp\gametypes\_r1xo_survival_hud_ext::updateArmorHud();
	}
	else if ( index != 90 || !self refill() )
		return false;
	self debit( index );
	self playLocalSound( "kiosk_locker" );
	return true;
}
