// Modified for r1xo-server (2026-12): guard level.gameEnded before init in companion().
// SPDX-License-Identifier: AGPL-3.0-or-later
// Companion seats skip public admission, account menus and human roster events.
spawnEscort( owner, point, support )
{
	level.pveCombatTime = undefined;
	self.pveOwner = owner;
	self.survival_bleedout = undefined;
	self.survival_token_pending = undefined;
	self.survival_downed_weapon = undefined;
	self.pveProtectedUntil = 0;
	self.zarena_laststand_resolved = false;
	self.pveTransit = undefined;
	self resetOrder();
	self.pveReturn = undefined;
	self.connected = true;
	self.sessionteam = owner.sessionteam;
	self.sessionstate = "playing";
	self.laststand = false;
	// ClientSpawn seeds health from the session. These seats skip the human
	// connect callbacks and deactivateEscort() deliberately leaves zero health.
	self.statusicon = "";
	self.maxhealth = owner.maxhealth;
	self.health = self.maxhealth;
	self spawn( point, owner getPlayerAngles() );
	if ( self.sessionstate != "playing" || !isAlive( self ) )
	{
		return self spawnFailed( "player state" );
	}
	self takeAllWeapons();
	kit = self codol_pveWeapons();
	if ( !isDefined( kit ) || kit.size != 3 )
	{
		return self spawnFailed( "Gaia resolution" );
	}
	self.pvePrimary = kit[0];
	self.primaryWeapon = kit[0];
	self.secondaryWeapon = kit[1];
	self.currentWeaponAtSpawn = kit[0];
	// codol_pveWeapons already grants the blade and publishes its model.
	// Use the same secondary-first order as the human survival backpack.
	for ( side = 1; side >= 0; side-- )
	{
		item = kit[side];
		self giveWeapon( item );
		if ( !self hasWeapon( item ) )
			return self spawnFailed( "inventory " + item );
		self giveStartAmmo( item );
		if ( isSubStr( item, "akimbo" ) )
			self setWeaponAmmoClip( item, weaponClipSize( item ), "left" );
	}
	if ( !self hasWeapon( kit[2] ) )
		return self spawnFailed( "blade" );
	self.codolSwordItem = "katanass_mp";
	self.codolMeleeWeapon = kit[2];
	// Roll once per pairing. A respawn restores the same support kit.
	if ( !isDefined( self.pvePerks ) )
	{
		self.pvePerks = [];
		self.pvePerks[0] = pickPerk( support );
		self.pvePerks[1] = pickPerk( "specialty_flakjacket specialty_tactical_mask" );
		self.pvePerks[2] = pickPerk( "specialty_lightweight specialty_marathon specialty_dexterity" );
		self.pveSlots = [];
		self.pveSlots[0] = pickEquipment( "concussion_betty_mp claymore_mp bouncingbetty_mp" );
		self.pveSlots[1] = pickEquipment( "smoke_grenade_mp" );
		self.pveSlots[2] = pickEquipment( "concussion_grenade_mp flash_grenade_mp trophy_mp" );
	}
	foreach ( perk in self.pvePerks )
		if ( perk != "specialty_null" && !self hasPerk( perk ) )
			self codol_setAdditionalPerk( perk );
	for ( slot = 0; slot < 3; slot++ )
	{
		item = self.pveSlots[slot];
		if ( item == "none" )
			continue;
		self giveWeapon( item );
		if ( !self hasWeapon( item ) )
		{
			self.pveSlots[slot] = "none";
			continue;
		}
		self setWeaponAmmoStock( item, 0 );
		self setWeaponAmmoClip( item, 1 );
	}
	self setOffhandEquipment( self.pveSlots[0], self.pveSlots[1], self.pveSlots[2] );
	self.pveNewLife = true;
	self.pveKitDelay = undefined;
	self.pveFailure = undefined;
	self.pveAmmoAt = getTime() + 1000;
	self.pveRemainder = [];
	self setSpawnWeapon( kit[0] );
	self switchToWeapon( kit[0] );
	if ( !isDefined( self.pveSupply ) )
	{
		self.pveSupply = -1;
		self.zombieenergy = 0;
		self.num_perks = 0;
		self.is_drinking = false;
		self.score = 0;
		self.score_total = 0;
		self.kills = 0;
		self.deaths = 0;
		self.revives = 0;
		self.downs = 0;
		classes = codol_botClassCount();
		if ( classes < 1 )
			classes = 20;
		self.pveOutfit = randomInt( classes );
		self.pveGaiaBase = 0;
		card = self codol_rollBotCard();
		if ( isDefined( card ) && card.size >= 5 )
		{
			self setCardIcon( card[0] );
			self setCardTitle( card[1] );
			self setCardNameplate( card[2] );
			self setCardBackground( card[3] );
			self codol_botSetCardFrame( card[4] );
		}
	}
	self.pvePieces = kit.size;
	base = self codol_pveOutfit( self.pveOutfit, self.pveGaiaBase );
	if ( isDefined( base ) && base > 0 )
	{
		self.pveGaiaBase = base;
		self.pvePieces += 2;
	}
	else
	{
		// A missing cosmetic must not evict a human's teammate.
		self codol_applyBotCharacter( self.pveOutfit, "tf", kit[0] );
		codolPrintLn( "CoDOL PVE companion: Gaia outfit unavailable seat=" + self getEntityNumber() );
	}
	self.ignoreme = false;
	self setDontTarget( false );
	self allowSprint( true );
	self allowAds( true );
	self enableWeapons();
	self enableOffhandWeapons();
	self freezeControls( false );
	self show();
	if ( isDefined( self.pveSpawnProtection ) )
	{
		self.pveProtectedUntil = getTime() + self.pveSpawnProtection;
		self.pveSpawnProtection = undefined;
	}
	if ( isDefined( self.pveSavedKit ) )
	{
		// A paid chapter return restores ammunition only for retained items.
		foreach ( entry in self.pveSavedKit.inventory )
		{
			if ( !self hasWeapon( entry.name ) )
				continue;
			self setWeaponAmmoStock( entry.name, entry.stock );
			self setWeaponAmmoClip( entry.name, entry.clip );
			if ( isDefined( entry.clip_left ) )
				self setWeaponAmmoClip( entry.name, entry.clip_left, "left" );
		}
		held = self.pveSavedKit.active_weapon;
		if ( isDefined( held ) && held != "none" && self hasWeapon( held ) )
		{
			self setSpawnWeapon( held );
			self switchToWeapon( held );
		}
		self.pveSavedKit = undefined;
	}
	self enableCombatBot( true );
	codolPrintLn( "CoDOL PVE companion: spawned owner=" + owner getEntityNumber() + " seat=" + self getEntityNumber() + " pieces=" + self.pvePieces );
	return true;
}

spawnFailed( stage )
{
	if ( !isDefined( self.pveFailure ) || self.pveFailure != stage )
		codolPrintLn( "CoDOL PVE companion: failed seat=" + self getEntityNumber() + " stage=" + stage + " state=" + self.sessionstate + " hp=" + self.health );
	self.pveFailure = stage;
	self deactivateEscort();
	return false;
}

pickPerk( names )
{
	choices = [];
	foreach ( perk in strTok( names, " " ) )
		if ( tableLookupRowNum( "mp/coPerkStatsTable.csv", 1, perk ) >= 0 )
			choices[choices.size] = perk;
	if ( !choices.size )
		return "specialty_null";
	return choices[randomInt( choices.size )];
}

pickEquipment( names )
{
	choices = [];
	foreach ( item in strTok( names, " " ) )
		if ( codol_isWeaponMounted( item ) && codol_weaponInventoryType( item ) == "offhand" )
			choices[choices.size] = item;
	if ( !choices.size )
		return "none";
	return choices[randomInt( choices.size )];
}

// Survival and Siege both return four percent of the held magazine per
// second starting at three set pieces. Keep fractions per weapon, off HUD.
gaiaReserve()
{
	if ( getTime() < self.pveAmmoAt )
		return;
	self.pveAmmoAt = getTime() + 1000;
	weapon = self getCurrentWeapon();
	if ( weapon != self.primaryWeapon && weapon != self.secondaryWeapon )
		return;
	stock = self getWeaponAmmoStock( weapon );
	capacity = self codol_getWeaponMaxAmmo( weapon );
	if ( !isDefined( stock ) || !isDefined( capacity ) || stock >= capacity )
		return;
	if ( !isDefined( self.pveRemainder[weapon] ) )
		self.pveRemainder[weapon] = 0;
	accrued = self.pveRemainder[weapon] + weaponClipSize( weapon ) * 4;
	amount = int( accrued / 100 );
	self.pveRemainder[weapon] = accrued - amount * 100;
	if ( amount > 0 )
		self setWeaponAmmoStock( weapon, int( min( capacity, stock + amount ) ) );
}

// Share only scheduling. Mode scripts still rank their own actors and
// the native brain checks visibility on every combat command. Keep a
// visible incumbent within 10% of the best weighted distance (0.9 squared)
// until a higher priority threat or a downed owner requires a switch.
scanDue( down )
{
	now = getTime();
	// Don't enumerate the whole wave while a live focus is visible.
	// An occlusion or cancelled order makes the mode scan again immediately.
	if ( !down && isDefined( self.pveFocus ) && self.pveFocus.health > 0 &&
	     bulletTracePassed( self getEye(), self.pveFocus.origin + ( 0, 0, self.pveOrder.focusHeight ), false, self ) )
	{
		self.pveTarget = self.pveFocus;
		self.pveHadTarget = true;
		self.pveScanAt = undefined;
		return false;
	}
	// Refresh on both edges of a down. The mode still checks the rescue
	// trigger, coin state and line of sight on every tick, independently.
	if ( isDefined( self.pveScanAt ) && now < self.pveScanAt && self.pveScanDown == down &&
	     ( !self.pveHadTarget || ( isDefined( self.pveTarget ) && self.pveTarget.health > 0 ) ) )
		return false;
	self.pveScanDown = down;
	phase = ( int( now / 100 ) + self getEntityNumber() ) % 2;
	self.pveScanAt = now + 200 - phase * 100;
	return true;
}

resupply()
{
	self giveMaxAmmo( self.pvePrimary );
	smoke = self.pveSlots[1];
	if ( smoke != "none" && self hasWeapon( smoke ) && self getWeaponAmmoClip( smoke ) == 0 )
		self setWeaponAmmoClip( smoke, 1 );
}

deactivateEscort()
{
	if ( isDefined( self.pveRecovery ) && self.laststand )
		self notify( "laststand_over" );
	self.pveRecovery = undefined;
	self.pveTokenBusy = false;
	if ( isDefined( self.revivetrigger ) )
	{
		self.revivetrigger delete();
		self.revivetrigger = undefined;
	}
	level.pveCombatTime = undefined;
	if ( isDefined( self.pveOwner ) && isDefined( self.pveOwner.pveCompanion ) && self.pveOwner.pveCompanion == self )
		self.pveOwner stopOrders();
	else
		self resetOrder();
	self notify( "death" );
	self.pveTransit = undefined;
	self enableCombatBot( false );
	self hide();
	self setDontTarget( true );
	self.ignoreme = true;
	self.laststand = false;
	self laststandrevive();
	self takeAllWeapons();
	self.health = 0;
	if ( self.sessionstate != "spectator" )
		self.sessionstate = "spectator";
	self.sessionteam = "spectator";
	self.pveAwaitingSkill = undefined;
	self notify( "pve_recovery_stop" );
}

// Each mode supplies its own down, bleed-out and re-entry rules. Only the
// ordinary coin request is shared. A receipt belongs to exactly one fall.
fall( dead, holdMs, limit, duration, restore, assist, returnRule )
{
	if ( level.gameEnded || isDefined( self.pveRecovery ) || !isDefined( self.pveOwner ) )
		return;
	owner = self.pveOwner;
	if ( !self codol_pveCompanionSeat( owner ) )
		return;
	owner stopOrders();
	self enableCombatBot( false );
	self setDontTarget( true );
	self.ignoreme = true;
	if ( !isDefined( level.pveFallSerial ) )
		level.pveFallSerial = 0;
	level.pveFallSerial++;
	serial = level.pveFallSerial;
	self.pveRecovery = serial;
	if ( !isDefined( level.pveRedeploySerial ) )
		level.pveRedeploySerial = 0;
	self.pveDeathWave = level.pveRedeploySerial;
	self.pveTokenBusy = true;
	level.pveCombatTime = undefined;
	if ( !isDefined( self.pveCoins ) )
		self.pveCoins = 0;
	if ( dead )
	{
		self.pveDeathOrigin = self.origin;
		self.health = 0;
		self.sessionstate = "dead";
		self.deaths++;
	}
	else
	{
		self.health = 1;
		self.laststand = true;
	}
	self thread recover( serial, dead, holdMs, limit, duration, restore, assist, returnRule );
}

ownerCoinsSpent( owner )
{
	spent = 0;
	if ( isDefined( owner.survival_tokens_spent ) && owner.survival_tokens_spent > spent )
		spent = owner.survival_tokens_spent;
	if ( isDefined( owner.zm_tokens_spent ) && owner.zm_tokens_spent > spent )
		spent = owner.zm_tokens_spent;
	if ( isDefined( owner.zarena_coins_spent ) && owner.zarena_coins_spent > spent )
		spent = owner.zarena_coins_spent;
	if ( isDefined( owner.tdTokensSpent ) && owner.tdTokensSpent > spent )
		spent = owner.tdTokensSpent;
	if ( isDefined( owner.zhunt ) && isDefined( owner.zhunt.tokens_used ) && owner.zhunt.tokens_used > spent )
		spent = owner.zhunt.tokens_used;
	return spent;
}

escortCoinAllowed( owner, limit )
{
	if ( limit <= 0 )
		return true;
	return limit > 1 && self.pveCoins < limit && self.pveCoins + ownerCoinsSpent( owner ) < limit - 1;
}

recover( serial, dead, holdMs, limit, duration, restore, assist, returnRule )
{
	self endon( "disconnect" );
	self endon( "pve_recovery_stop" );
	level endon( "game_ended" );
	owner = self.pveOwner;
	start = getTime();
	deadline = start + duration;
	if ( duration > 0 )
	{
		waitMs = holdMs;
		if ( !dead && duration >= 5000 && waitMs < 1500 )
			waitMs = 1500;
		wait( waitMs / 1000.0 );
	}
	if ( !self currentFall( serial, owner ) )
		return;
	if ( !dead && !self.laststand && self.health > 0 )
	{
		self resumeEscort();
		return;
	}
	result = -1;
	// A free return may have opened during the hold. Never start a
	// debit after that boundary, but always finish an outstanding receipt.
	if ( ( !dead || self.pveDeathWave == level.pveRedeploySerial ) &&
	     self escortCoinAllowed( owner, limit ) && getTime() < deadline &&
	     !( isDefined( level.zhunt_travelling ) && level.zhunt_travelling ) &&
	     !( isDefined( level.zhunt_stage_finished ) && level.zhunt_stage_finished ) &&
	     !( isDefined( level.zhunt_cinematic ) && level.zhunt_cinematic ) &&
	     !( isDefined( level.zarena_transitioning ) && level.zarena_transitioning ) &&
	     !( isDefined( level.tdGlobalWipeActive ) && level.tdGlobalWipeActive ) &&
	     owner.sessionstate == "playing" && isAlive( owner ) && owner.health > 0 &&
	     !isDefined( owner.survival_bleedout ) && !( isDefined( owner.laststand ) && owner.laststand ) )
	{
		// Reserve an allocation-unique receipt before the only spend attempt.
		ticket = self codol_pveRevive( owner, serial, 2 );
		result = -2;
		if ( ticket > 0 )
			result = self codol_pveRevive( owner, ticket, 1 );
		while ( result == 0 )
		{
			wait( 0.05 );
			if ( !self currentFall( serial, owner ) )
				return;
			result = self codol_pveRevive( owner, ticket, 0 );
		}
	}
	self.pveTokenBusy = false;
	if ( result == 1 )
	{
		self.pveCoins++;
		owner iPrintLn( codol_legacyHudText( "已消耗普通复活币 1 枚，随从正在复活" ) );
		if ( !dead )
		{
			self [[ restore ]]();
			if ( !self.laststand && self.health > 0 )
				self resumeEscort();
			else
				self deactivateEscort();
			return;
		}
		self.pveSpawnProtection = self.pveReturnProtection;
	}
	else
	{
		if ( dead && self.pveDeathWave != level.pveRedeploySerial && result == -1 )
			owner iPrintLn( codol_legacyHudText( "随从将在本波免费重返" ) );
		else if ( result == -2 )
			owner iPrintLn( codol_legacyHudText( "随从复活请求未获确认，等待救援或重生" ) );
		else
			owner iPrintLn( codol_legacyHudText( "随从未使用复活币，按本模式规则等待救援或重生" ) );
		if ( !dead )
		{
			if ( isDefined( self.tdDownId ) )
			{
				// TD freezes bleed-out during token checkout.
				deadline = getTime() + duration;
				self.tdBleedoutAt = deadline;
			}
			if ( isDefined( assist ) )
				self [[ assist ]]();
			while ( self currentFall( serial, owner ) && self.laststand )
			{
				// TD pauses the clock during aid. Siege and Island allow
				// the ongoing revive to finish at the bleed-out boundary.
				if ( isDefined( self.tdRescuer ) && isDefined( self.pveCheckRescuer ) )
				{
					checkRescuer = self.pveCheckRescuer;
					self [[ checkRescuer ]]();
					if ( isDefined( self.tdRescuer ) )
					{
						deadline += 100;
						self.tdBleedoutAt = deadline;
					}
				}
				if ( isDefined( self.colHumanReviving ) && self.colHumanReviving )
					deadline += 100;
				if ( isDefined( self.bleedout_time ) )
					self.bleedout_time = int( max( 0, int( ( deadline - getTime() + 999 ) / 1000 ) ) );
				if ( getTime() >= deadline &&
				     !( isDefined( self.revivetrigger ) && self.revivetrigger.beingRevived ) &&
				     !( isDefined( self.colHumanReviving ) && self.colHumanReviving ) )
					break;
				wait( 0.1 );
			}
			if ( !self currentFall( serial, owner ) )
				return;
			if ( !self.laststand )
			{
				self resumeEscort();
				return;
			}
			// A bleed-out starts the death timer here, not at the down.
			start = getTime();
			self.pveDeathOrigin = self.origin;
			self.pveDeathWave = level.pveRedeploySerial;
			self notify( "bled_out" );
			self.laststand = false;
			if ( !isDefined( self.tdDownId ) && !isDefined( self.pveKeepStandUntilDeath ) )
				self laststandrevive();
			self notify( "laststand_over" );
			// Keep pveRecovery set through the native killed callback.
			self suicide();
			self.deaths++;
			self.health = 0;
			self.sessionstate = "dead";
		}
		self [[ returnRule ]]( start );
	}
	if ( !self currentFall( serial, owner ) )
		return;
	self.pveRecovery = undefined;
	self.pveReturn = getTime();
	self deactivateEscort();
}

currentFall( serial, owner )
{
	return !level.gameEnded && isDefined( self.pveRecovery ) && self.pveRecovery == serial &&
	       isDefined( owner ) && isDefined( owner.pveCompanion ) && owner.pveCompanion == self &&
	       self codol_pveCompanionSeat( owner ) && getDvarInt( "sv_pveCompanions" ) != 0;
}

resumeEscort()
{
	self.pveRecovery = undefined;
	self.pveTokenBusy = false;
	self.laststand = false;
	self.ignoreme = false;
	self setDontTarget( false );
	self enableCombatBot( true );
	level.pveCombatTime = undefined;
}

// Only rescue scans may see downed companions. Keep the human roster and
// getPlayers() unchanged for difficulty, team wipe, rewards and travel.
rescueTargets( includeFallen, humans )
{
	if ( !isDefined( humans ) )
		humans = getPlayers();
	if ( !isDefined( level.pveFallSerial ) || getDvarInt( "sv_pveCompanions" ) == 0 )
		return humans;
	targets = undefined;
	foreach ( human in humans )
	{
		bot = human.pveCompanion;
		if ( !isDefined( bot ) || !isDefined( bot.pveRecovery ) || bot.pveTokenBusy ||
		     !bot codol_pveCompanionSeat( human ) || !isDefined( bot.pveOwner ) || bot.pveOwner != human )
			continue;
		if ( ( bot.laststand && bot.sessionstate == "playing" ) ||
		     ( isDefined( includeFallen ) && includeFallen && isDefined( bot.pveAwaitingSkill ) && bot.sessionstate == "dead" ) )
		{
			if ( !isDefined( targets ) )
			{
				targets = [];
				foreach ( teammate in humans )
					targets[targets.size] = teammate;
			}
			targets[targets.size] = bot;
		}
	}
	if ( !isDefined( targets ) )
		return humans;
	return targets;
}

// A down must not summon a replacement or change the human roster.
liveEscort()
{
	bot = self.pveCompanion;
	return isDefined( bot ) && getDvarInt( "sv_pveCompanions" ) != 0 && self ownsLiveEscort( bot );
}

ownsLiveEscort( bot )
{
	return isDefined( bot.pveOwner ) && bot.pveOwner == self && !isDefined( bot.pveRecovery ) &&
	       !isDefined( bot.pveTransit ) && bot codol_pveCompanionSeat( self ) && bot.sessionstate == "playing" &&
	       bot.sessionteam == self.sessionteam && isAlive( bot );
}

// Resolve money only. Never replace the actor in a combat or account event.
walletOwner()
{
	if ( !isDefined( self.pveOwner ) )
	{
		if ( self codol_pveCompanionSeat() )
			return undefined;
		return self;
	}
	owner = self.pveOwner;
	if ( !isDefined( owner.pveCompanion ) || owner.pveCompanion != self ||
	     !self codol_pveCompanionSeat( owner ) || self.sessionteam != owner.sessionteam )
		return undefined;
	return owner;
}

// Only authored stage transfers relocate an existing escort. Preserve its
// inventory, damage history and skill timers while clearing pending orders.
beginTransfer()
{
	if ( !isDefined( self.pveCompanion ) || isDefined( self.pveCompanion.pveTransit ) || !self liveEscort() )
		return;
	bot = self.pveCompanion;
	self stopOrders();
	bot.pveTransit = getTime();
	bot setDontTarget( true );
	bot.ignoreme = true;
	bot freezeControls( true );
	bot setVelocity( ( 0, 0, 0 ) );
	bot enableCombatBot( false );
	bot hide();
}

finishTransfer( owner )
{
	if ( getTime() < self.pveTransit )
		return false;
	point = owner codol_pveSpawnPoint();
	if ( !isDefined( point ) )
	{
		// No legal standing hull yet. Retry only after the owner has landed.
		self.pveTransit = getTime() + 250;
		return false;
	}
	self setOrigin( point );
	self setPlayerAngles( owner getPlayerAngles() );
	self setVelocity( ( 0, 0, 0 ) );
	self.pveTransit = undefined;
	level.pveCombatTime = undefined;
	self show();
	self.ignoreme = false;
	self setDontTarget( false );
	self freezeControls( false );
	self enableCombatBot( true );
	return true;
}

// The human owns the handle. Native seats survive a respawn, but a
// disconnect drops both clients and the next map resolves its own pair.
companion( ready, down, support )
{
	bot = self.pveCompanion;
	if ( isDefined( bot ) && ( !bot codol_pveCompanionSeat( self ) ||
	     ( isDefined( bot.pveOwner ) && bot.pveOwner != self ) ) )
	{
		self stopOrders();
		self.pveCompanion = undefined;
		bot = undefined;
	}
	disabled = getDvarInt( "sv_pveCompanions" ) == 0;
	if ( isDefined( bot ) && isDefined( bot.pveRecovery ) )
	{
		if ( disabled || level.gameEnded )
			bot deactivateEscort();
		return undefined;
	}
	if ( disabled || !ready || self.sessionstate != "playing" || !isAlive( self ) )
	{
		if ( isDefined( self.pvePhase ) )
			self stopOrders();
		if ( isDefined( bot ) && ( bot.sessionstate != "spectator" || bot.health > 0 ) )
			bot deactivateEscort();
		// The launcher fixes this for the lifetime of the local platform.
		// A live server toggle still works. Return to the caller for a
		// fresh ready/down snapshot instead of acting on pre-wait state.
		while ( disabled && ( !isDefined( level.gameEnded ) || !level.gameEnded ) )
		{
			wait( 1 );
			disabled = getDvarInt( "sv_pveCompanions" ) == 0;
		}
		return undefined;
	}
	if ( !isDefined( bot ) )
	{
		if ( down || self.maxhealth < 1 || ( isDefined( self.pveSeatRetry ) && getTime() < self.pveSeatRetry ) )
			return undefined;
		bot = self codol_pveCompanion();
		if ( !isDefined( bot ) )
		{
			self.pveSeatRetry = getTime() + 500;
			return undefined;
		}
		self.pveSeatRetry = undefined;
		if ( !isDefined( self.pveListening ) )
		{
			self.pveListening = true;
			self thread listen( self.pveOffers, self.pveHandler );
		}
		self.pveCompanion = bot;
		codolPrintLn( "CoDOL PVE companion: connected owner=" + self getEntityNumber() + " seat=" + bot getEntityNumber() );
	}
	if ( isDefined( bot.pveOwner ) && ( bot.sessionstate == "dead" ||
	     ( bot.sessionstate == "playing" && !isAlive( bot ) ) ) )
	{
		onFall = self.pveFallHandler;
		bot [[ onFall ]]( true );
		return undefined;
	}
	if ( isDefined( bot.pveOwner ) && bot.sessionstate == "playing" )
	{
		bot.pveNewLife = false;
		if ( isDefined( bot.pveTransit ) && !bot finishTransfer( self ) )
			return undefined;
		if ( bot.sessionteam != self.sessionteam )
			bot.sessionteam = self.sessionteam;
		if ( !down && bot.maxhealth != self.maxhealth )
		{
			bot.maxhealth = self.maxhealth;
			bot.health = int( min( bot.health, bot.maxhealth ) );
		}
		return bot;
	}
	if ( down || self.maxhealth < 1 || ( isDefined( bot.pveReturn ) && getTime() < bot.pveReturn ) )
		return undefined;
	// Resolve moving checkpoints and map starts on each landing attempt.
	if ( isDefined( bot.pveReturnSelector ) )
	{
		selectPoint = bot.pveReturnSelector;
		bot.pveRespawnPoint = bot [[ selectPoint ]]();
	}
	point = self codol_pveSpawnPoint( bot.pveRespawnPoint );
	if ( !isDefined( point ) )
	{
		if ( !isDefined( bot.pveWaitingForFloor ) )
		{
			codolPrintLn( "CoDOL PVE companion: waiting for landing or free space seat=" + bot getEntityNumber() );
			bot.pveWaitingForFloor = true;
		}
		bot.pveReturn = getTime() + 500;
		return undefined;
	}
	bot.pveWaitingForFloor = undefined;
	if ( !bot spawnEscort( self, point, support ) )
	{
		if ( !isDefined( bot.pveKitDelay ) )
		{
			bot.pveKitDelay = 5000;
		}
		else
			bot.pveKitDelay = int( min( 20000, bot.pveKitDelay * 2 ) );
		bot.pveReturn = getTime() + bot.pveKitDelay;
		return undefined;
	}
	bot.pveRespawnPoint = undefined;
	bot.pveReturnSelector = undefined;
	bot.pveDeathOrigin = undefined;
	return bot;
}

// The Build164 marker-slot pair is sent ahead of the spy-only UI branch.
// The offline foreground key and the native binding share one hold latch.
listen( offers, commit )
{
	self endon( "disconnect" );
	self.pveCommit = commit;
	self.pveMarkerHeld = false;
	self.pveTyping = false;
	self thread markerEdge( "+markerslot 1", "pve_marker_down", true );
	self thread markerEdge( "-markerslot 1", "pve_marker_up", false );
	self notifyOnPlayerCommand( "pve_text", "chatmodepublic" );
	self notifyOnPlayerCommand( "pve_text", "chatmodeteam" );
	self notifyOnPlayerCommand( "pve_text_done", "togglemenu" );
	self thread wheelSuspend( "pve_text", true );
	self thread wheelSuspend( "pve_text_done", false );
	held = false;
	while ( !level.gameEnded )
	{
		wait( 0.05 );
		bot = self.pveCompanion;
		if ( level.gameEnded || self.pveTyping || !isDefined( self.pvePhase ) ||
		     !self.pveOrderReady || !isDefined( bot ) || !self ownsLiveEscort( bot ) )
		{
			if ( isDefined( self.pveWindow ) )
				self closePrompt();
			held = true;
			self.pveMarkerHeld = false;
			continue;
		}
		key = bot codol_pveWheel();
		if ( key < 0 )
		{
			self closePrompt();
			held = true;
			self.pveMarkerHeld = false;
			continue;
		}
		// Native marker bindings can differ from the physical M key.
		pressed = key == 2 || self.pveMarkerHeld;
		if ( pressed && !held && !isDefined( self.pveWindow ) )
			self openWheel( bot, offers );
		held = pressed;
		menu = self.pveWindow;
		if ( !isDefined( menu ) || isDefined( menu.code ) )
			continue;
		if ( !isDefined( menu.bot ) || menu.bot != bot || menu.phase != self.pvePhase ||
		     getTime() >= menu.expires || distanceSquared( self.origin, menu.start ) > 160 * 160 )
		{
			self closePrompt();
			continue;
		}
		self selectSector( menu );
		if ( pressed )
			continue;
		if ( menu.selected < 0 )
		{
			self closePrompt();
			continue;
		}
		if ( getTime() - menu.openedAt <= 1500 && distanceSquared( self.origin, menu.start ) <= 24 * 24 )
			self setPlayerAngles( menu.angles );
		menu.code = menu.codes[menu.selected];
	}
	self closePrompt();
}

markerEdge( command, event, held )
{
	self endon( "disconnect" );
	self notifyOnPlayerCommand( event, command );
	for ( ;; )
	{
		self waittill( event );
		self.pveMarkerHeld = held;
	}
}

wheelSuspend( event, typing )
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( event );
		self.pveTyping = typing;
		self.pveMarkerHeld = false;
		self closePrompt();
	}
}

openWheel( bot, offers )
{
	menu = spawnStruct();
	menu.bot = bot;
	menu.owner = self;
	menu.phase = self.pvePhase;
	menu.start = self.origin;
	menu.openedAt = getTime();
	menu.expires = menu.openedAt + 10000;
	menu.eye = self getEye();
	menu.angles = self getPlayerAngles();
	menu.focusHeight = 24;
	end = menu.eye + anglesToForward( menu.angles ) * 8192;
	// Keep the world hit separate from actors and the chosen approach point.
	world = bulletTrace( menu.eye, end, false, self );
	actorTrace = bulletTrace( menu.eye, end, true, self );
	menu.hit = actorTrace["entity"];
	menu.floorHit = false;
	if ( world["fraction"] < 1 && isDefined( world["position"] ) &&
	     ( !isDefined( world["surfacetype"] ) || world["surfacetype"] != "sky" ) )
	{
		menu.point = world["position"];
		menu.floorHit = isDefined( world["normal"] ) && world["normal"][2] >= 0.7;
		if ( menu.floorHit && distanceSquared( menu.start, menu.point ) <= 900 * 900 )
			menu.post = menu.point;
	}
	if ( isDefined( menu.point ) || isDefined( menu.hit ) )
		self [[ offers ]]( menu );
	if ( !isDefined( menu.point ) )
	{
		menu.interact = undefined;
		menu.buy = undefined;
	}
	menu.codes = [];
	menu.names = [];
	addSector( menu, 11, "跟随" );
	addSector( menu, 12, "驻守" );
	addSector( menu, 13, "集火" );
	addSector( menu, 21, "交互" );
	addSector( menu, 22, "购买或建造" );
	addSector( menu, 100, "取消召回" );
	menu.selected = -1;
	menu.items = [];
	self.pveWindow = menu;
	self drawWheel( menu );
}

addSector( menu, code, name )
{
	i = menu.codes.size;
	menu.codes[i] = code;
	menu.names[i] = name;
}

wheelHud( x, y, sort )
{
	h = newClientHudElem( self );
	h.archived = false;
	h.hideWhenInMenu = true;
	h.horzAlign = "center";
	h.vertAlign = "middle";
	h.alignX = "center";
	h.alignY = "middle";
	h.x = x;
	h.y = y;
	h.sort = sort;
	h.fontScale = 1.3;
	h.alpha = 1;
	return h;
}

drawWheel( menu )
{
	count = menu.codes.size;
	free = self codolAvailableCurrentHudSlots( 0 );
	if ( free < 1 )
	{
		self closePrompt();
		self iPrintLn( codol_legacyHudText( "界面繁忙，请稍后再下令" ) );
		return;
	}
	menu.center = self wheelHud( 0, 0, 92 );
	menu.center setText( codol_legacyHudText( "松开取消" ) );
	menu.dirs = [];
	for ( i = 0; i < count; i++ )
	{
		angle = i * 360.0 / count;
		dir = ( sin( angle ), 0 - cos( angle ), 0 );
		menu.dirs[i] = dir;
		if ( free < count + 1 )
			continue;
		h = self wheelHud( dir[0] * 104, dir[1] * 72, 91 );
		h setText( codol_legacyHudText( menu.names[i] ) );
		h.color = ( 0.8, 0.88, 1 );
		menu.items[i] = h;
	}
	if ( free >= count + 2 )
	{
		menu.cursor = self wheelHud( 0, 12, 93 );
		menu.cursor.color = ( 0.1, 0.85, 1 );
		menu.cursor setShader( "white", 4, 4 );
	}
	if ( isDefined( menu.interact ) )
		self iPrintLn( codol_legacyHudText( "交互  " + menu.interact.title ) );
	if ( isDefined( menu.buy ) )
		self iPrintLn( codol_legacyHudText( "购买或建造  " + menu.buy.title ) );
}

selectSector( menu )
{
	angles = self getPlayerAngles();
	delta = ( angleClamp180( menu.angles[1] - angles[1] ), angleClamp180( angles[0] - menu.angles[0] ), 0 );
	selected = -1;
	if ( vectorDot( delta, delta ) >= 4 )
	{
		best = 0;
		for ( i = 0; i < menu.dirs.size; i++ )
		{
			score = vectorDot( menu.dirs[i], delta );
			if ( score > best )
			{
				selected = i;
				best = score;
			}
		}
	}
	if ( selected == menu.selected )
		return;
	if ( menu.selected >= 0 && menu.items.size )
		menu.items[menu.selected].color = ( 0.8, 0.88, 1 );
	menu.selected = selected;
	name = "松开取消";
	offset = ( 0, 12, 0 );
	if ( selected >= 0 )
	{
		name = menu.names[selected];
		if ( menu.items.size )
			menu.items[selected].color = ( 0.15, 1, 0.85 );
		offset = menu.dirs[selected] * 40;
	}
	menu.center setText( codol_legacyHudText( name ) );
	if ( isDefined( menu.cursor ) )
	{
		menu.cursor.x = offset[0];
		menu.cursor.y = offset[1];
	}
}

closePrompt()
{
	menu = self.pveWindow;
	if ( !isDefined( menu ) )
		return;
	self.pveWindow = undefined;
	foreach ( h in menu.items )
		h destroy();
	if ( isDefined( menu.center ) )
		menu.center destroy();
	if ( isDefined( menu.cursor ) )
		menu.cursor destroy();
}

clearMarker()
{
	self notify( "pve_clear_marker" );
	if ( isDefined( self.pveMarker ) )
		self.pveMarker destroy();
	self.pveMarker = undefined;
}

markPoint( point )
{
	self endon( "disconnect" );
	self clearMarker();
	self endon( "pve_clear_marker" );
	if ( self codolAvailableCurrentHudSlots( 0 ) < 1 )
		return;
	h = newClientHudElem( self );
	self.pveMarker = h;
	h.archived = false;
	h.hideWhenInMenu = true;
	h.x = point[0];
	h.y = point[1];
	h.z = point[2];
	h.color = ( 0.15, 0.85, 1 );
	h.alpha = 0.95;
	h setShader( "white", 20, 20 );
	h setWaypoint( true, true, false );
	h scaleOverTime( 0.16, 6, 6 );
	wait( 0.16 );
	h scaleOverTime( 0.16, 11, 11 );
	wait( 0.16 );
	h scaleOverTime( 0.2, 6, 6 );
	wait( 0.65 );
	h fadeOverTime( 0.35 );
	h.alpha = 0;
	wait( 0.4 );
	h destroy();
	self.pveMarker = undefined;
}

resetOrder()
{
	self.pveOrder = undefined;
	self.pveGoal = undefined;
	self.pveFocus = undefined;
	self.pveTarget = undefined;
	self.pveHadTarget = false;
	self.pveScanAt = undefined;
	self.pveScanDown = undefined;
}

stopOrders()
{
	level.pveCombatTime = undefined;
	self closePrompt();
	self clearMarker();
	self.pveOrderReady = false;
	self.pvePhase = undefined;
	if ( isDefined( self.pveCompanion ) && isDefined( self.pveCompanion.pveOwner ) &&
	     self.pveCompanion.pveOwner == self )
		self.pveCompanion resetOrder();
}

offer( title, point, radius )
{
	job = spawnStruct();
	job.title = title;
	job.point = point;
	job.radius = radius;
	return job;
}

// A team skill is cast in place, but the original target still has to
// qualify when M is released. Do not silently spend it on someone else.
teamHealOffer( menu, ally )
{
	job = offer( "团队救援", undefined, 0 );
	job.teamHeal = true;
	job.ally = ally;
	job.hitPoint = menu.point;
	job.downId = ally.downs;
	job.fallId = ally.pveRecovery;
	job.wasDown = isDefined( ally.laststand ) && ally.laststand;
	job.wasAlive = isAlive( ally );
	menu.interact = job;
}

teamHealCurrent( job )
{
	ally = job.ally;
	if ( !isDefined( ally ) || ally.sessionteam != self.sessionteam ||
	     job.wasAlive != isAlive( ally ) || job.wasDown != ( isDefined( ally.laststand ) && ally.laststand ) ||
	     ( isDefined( job.downId ) && ( !isDefined( ally.downs ) || ally.downs != job.downId ) ) ||
	     ( isDefined( job.fallId ) && ( !isDefined( ally.pveRecovery ) || ally.pveRecovery != job.fallId ) ) )
		return false;
	if ( isDefined( job.fallId ) && ( !isDefined( ally.pveOwner ) || !ally codol_pveCompanionSeat( ally.pveOwner ) ||
	     !isDefined( ally.pveOwner.pveCompanion ) || ally.pveOwner.pveCompanion != ally ) )
		return false;
	point = ally.origin + ( 0, 0, 22 );
	eye = self getEye();
	return distanceSquared( job.hitPoint, point ) <= 96 * 96 && distanceSquared( eye, point ) <= 680 * 680 &&
	       bulletTracePassed( eye, point, false, self );
}

// The quote radius is a sphere at the original map hit, not a cone along
// the ray. Retain the mode's range and visibility restrictions.
aimCost( menu, point, width )
{
	if ( !isDefined( menu.point ) || distanceSquared( menu.eye, point ) > 680 * 680 )
		return -1;
	cost = distanceSquared( menu.point, point );
	if ( cost > width * width || !bulletTracePassed( menu.eye, point, false, self ) )
		return -1;
	return cost;
}

focusActor( menu, actors )
{
	if ( !isDefined( actors ) )
		return;
	best = 100 * 100;
	foreach ( actor in actors )
	{
		if ( !isDefined( actor ) || actor.health <= 0 || distanceSquared( menu.start, actor.origin ) > 2000 * 2000 )
			continue;
		if ( isDefined( menu.hit ) && actor == menu.hit )
		{
			menu.enemy = actor;
			return;
		}
		if ( !isDefined( menu.point ) )
			continue;
		chest = actor.origin + ( 0, 0, menu.focusHeight );
		d = distanceSquared( menu.point, chest );
		if ( d < best && bulletTracePassed( menu.eye, chest, false, menu.owner ) )
		{
			menu.enemy = actor;
			best = d;
		}
	}
}

issue( menu, code, bot )
{
	if ( isDefined( menu.point ) )
		self thread markPoint( menu.point );
	if ( code == 11 || code == 100 )
	{
		bot resetOrder();
		if ( code == 11 )
			self iPrintLn( codol_legacyHudText( "随从已切换为跟随" ) );
		else
			self iPrintLn( codol_legacyHudText( "已取消指令并召回随从" ) );
		return;
	}
	job = undefined;
	if ( code == 12 && isDefined( menu.post ) )
		job = offer( "驻守", menu.post, 42 );
	else if ( code == 13 && isDefined( menu.enemy ) && menu.enemy.health > 0 )
	{
		job = offer( "集火", undefined, 0 );
		job.enemy = menu.enemy;
		job.focusHeight = menu.focusHeight;
	}
	else if ( code == 21 )
		job = menu.interact;
	else if ( code == 22 )
		job = menu.buy;
	if ( !isDefined( job ) )
	{
		message = "标点附近没有可用的交互目标";
		if ( !isDefined( menu.point ) )
			message = "准星未命中场景，请重新标点";
		else if ( code == 12 )
			message = "请在附近可站立的地面驻守";
		else if ( code == 13 )
			message = "标点附近没有可集火的敌人";
		else if ( code == 22 )
			message = "标点附近没有可购买或建造的目标";
		self iPrintLn( codol_legacyHudText( message ) );
		return;
	}
	bot resetOrder();
	job.phase = menu.phase;
	job.code = code;
	job.until = getTime() + 12000;
	bot.pveOrder = job;
	bot.pveGoal = job.point;
	bot.pveFocus = job.enemy;
	self iPrintLn( codol_legacyHudText( "随从收到指令  " + job.title ) );
}

// Runs on the existing mode tick. No asynchronous charge, target search or
// retry after submission. A down, transition or replaced pair invalidates it.
orders( bot, down, phase )
{
	if ( down || !isDefined( phase ) || !isDefined( bot.pveOwner ) || bot.pveOwner != self )
	{
		if ( isDefined( self.pvePhase ) )
			self stopOrders();
		return;
	}
	if ( !isDefined( self.pvePhase ) || self.pvePhase != phase )
	{
		self.pvePhase = phase;
		self.pveOrderReady = true;
	}
	if ( !isDefined( self.pveWindow ) && !isDefined( bot.pveOrder ) )
		return;
	menu = self.pveWindow;
	if ( isDefined( menu ) )
	{
		if ( !isDefined( menu.bot ) || menu.bot != bot || menu.phase != phase ||
		     !self ownsLiveEscort( bot ) || getTime() >= menu.expires || self.pveTyping ||
		     distanceSquared( self.origin, menu.start ) > 160 * 160 )
			self closePrompt();
		else if ( isDefined( menu.code ) )
		{
			self closePrompt();
			self issue( menu, menu.code, bot );
		}
	}
	job = bot.pveOrder;
	if ( !isDefined( job ) )
		return;
	// A rescue follows the same down, never a replacement in the same seat.
	// Modes own eligibility; ordinary quotes keep their original world point.
	if ( isDefined( job.rescueCurrent ) )
	{
		current = job.rescueCurrent;
		valid = self [[ current ]]( job );
		if ( !valid )
		{
			bot resetOrder();
			self iPrintLn( codol_legacyHudText( "救援目标已失效，随从已恢复跟随" ) );
			return;
		}
		job.point = job.ally.origin;
		bot.pveGoal = job.point;
	}
	if ( job.phase != phase ||
	     ( isDefined( job.point ) && distanceSquared( self.origin, job.point ) > 900 * 900 ) ||
	     ( job.code == 13 && ( !isDefined( job.enemy ) || job.enemy.health <= 0 ||
	       distanceSquared( self.origin, job.enemy.origin ) > 2000 * 2000 ) ) ||
	     ( job.code >= 21 && getTime() >= job.until ) )
	{
		bot resetOrder();
		self iPrintLn( codol_legacyHudText( "指令结束，随从已恢复跟随" ) );
		return;
	}
	// Give the owner a chance to cancel a pending expense while choosing a new order.
	if ( job.code < 21 )
		return;
	// A team-wide skill is cast in place. Never navigate back to the
	// coordinates at which the owner opened the wheel.
	if ( isDefined( self.pveWindow ) ||
	     ( !isDefined( job.teamHeal ) && distanceSquared( bot.origin, job.point ) > job.radius * job.radius ) )
	{
		job.started = undefined;
		return;
	}
	// Clear before invoking the handler, even if an original mode callback
	// notifies the owner or deletes the selected entity during the action.
	if ( isDefined( job.holdMs ) )
	{
		if ( !isDefined( job.holdTrigger ) )
		{
			bot resetOrder();
			self iPrintLn( codol_legacyHudText( "交互目标已失效，随从已恢复跟随" ) );
			return;
		}
		if ( !bot isTouching( job.holdTrigger ) ||
		     !bulletTracePassed( bot getEye(), job.point + ( 0, 0, 16 ), false, bot ) )
		{
			job.started = undefined;
			return;
		}
		if ( !isDefined( job.started ) )
			job.started = getTime();
		if ( getTime() - job.started < job.holdMs )
			return;
	}
	bot resetOrder();
	commit = self.pveCommit;
	if ( self [[ commit ]]( job, bot ) )
		self iPrintLn( codol_legacyHudText( "随从已完成  " + job.title ) );
	else
		self iPrintLn( codol_legacyHudText( "委托未执行，请检查目标、距离和可用资源" ) );
}

// Stand on the owner's side of a solid service object. A missing floor
// cancels this quote, rather than substituting a different station.
approach( point, offset )
{
	delta = self.origin - point;
	flat = ( delta[0], delta[1], 0 );
	if ( vectorDot( flat, flat ) < 1 )
		return undefined;
	near = point + vectorNormalize( flat ) * offset;
	floorTrace = bulletTrace( near + ( 0, 0, 24 ), near - ( 0, 0, 152 ), false, self );
	if ( floorTrace["fraction"] == 1 || !isDefined( floorTrace["normal"] ) || floorTrace["normal"][2] < 0.7 )
		return undefined;
	return floorTrace["position"];
}

// Only targeting and damage call sites opt in. Spawn budgets, transitions,
// objectives, wipe tests and receipts continue to enumerate real players.
// Build at most once per script frame, even in dense night waves.
combatants()
{
	now = getTime();
	if ( isDefined( level.pveCombatTime ) && now == level.pveCombatTime )
		return level.pveCombatants;
	players = getPlayers();
	if ( getDvarInt( "sv_pveCompanions" ) == 0 )
	{
		level.pveCombatTime = now;
		level.pveCombatants = players;
		return players;
	}
	list = [];
	foreach ( player in players )
	{
		if ( !isDefined( player ) )
			continue;
		list[list.size] = player;
		if ( isDefined( player.pveCompanion ) && player ownsLiveEscort( player.pveCompanion ) )
			list[list.size] = player.pveCompanion;
	}
	level.pveCombatTime = now;
	level.pveCombatants = list;
	return list;
}
