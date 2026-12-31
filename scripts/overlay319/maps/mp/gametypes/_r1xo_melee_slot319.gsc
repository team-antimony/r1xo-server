// SPDX-License-Identifier: AGPL-3.0-or-later
// Extra melee slot (the class's sword / axe / bat).
//
//   Hold Melee            : normal knife first, then the melee weapon comes straight out
//   Next weapon (1)       : your primary
//   Previous weapon (2)   : your secondary
//
// The melee weapon is only in the inventory while it is out, so the switch keys never land on it.

init()
{
	if ( isDefined( level.meleeSlotStarted ) )
		return;
	level.meleeSlotStarted = true;

	// ---- settings ----
	level.meleeSlotHold = 350;		// how long to hold Melee, in milliseconds
	level.meleeSlotHide = 100;		// the gun is hidden this long after that, so it is not seen being put away

	level thread watchPlayers();
}

watchPlayers()
{
	for ( ;; )
	{
		wait 0.05;
		if ( !isDefined( level.players ) )
			continue;
		players = level.players;
		for ( i = 0; i < players.size; i++ )
		{
			if ( isDefined( players[i] ) && !( players[i] isBot() ) )
				players[i] checkPlayer();
		}
	}
}

checkPlayer()
{
	if ( !isDefined( self.mslotListening ) )
	{
		self.mslotListening = true;
		self notifyOnPlayerCommand( "mslot_next", "weapnext" );
		self notifyOnPlayerCommand( "mslot_prev", "weapprev" );
		self thread listenKey( "mslot_next" );
		self thread listenKey( "mslot_prev" );
		self thread listenSwitch();
		self thread listenLoadout();
	}

	if ( !isAlive( self ) || ( isDefined( level.gameEnded ) && level.gameEnded ) )
	{
		self.mslotOut = undefined;
		self.mslotHeldSince = undefined;
		return;
	}

	if ( isDefined( self.mslotOut ) )
	{
		self weaponOut();
		return;
	}

	self stowWeapon();
	self checkHold();
}

// Remembers which switch key was pressed last.
listenKey( name )
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( name );
		self.mslotKey = name;
		self.mslotKeyTime = getTime();
	}
}

// The game picks a gun by itself when a switch key is pressed. This runs as the melee weapon starts going down, so
// the right gun is chosen before the wrong one is seen.
listenSwitch()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "weapon_switch_started", picked );
		if ( isDefined( self.mslotOut ) && isDefined( self.mslotWeapon ) && !isDefined( self.mslotTarget ) && isAlive( self ) && self getCurrentWeapon() == self.mslotWeapon )
			self chooseGun( picked );
	}
}

// Next weapon always gives the primary and previous weapon the secondary, whichever was held before.
chooseGun( picked )
{
	if ( !isDefined( picked ) )
		return;
	gun = self gunOf( picked );
	if ( !isDefined( gun ) )
		return;		// a killstreak, a bomb or empty hands

	key = self pressedKey( gun );
	secondary = self secondaryGun();
	target = secondary;
	if ( key == "mslot_next" )
		target = self otherGun( secondary );
	if ( !isDefined( target ) )
		target = gun;
	if ( target == gun )
		target = picked;	// already right, and an alternate fire mode stays on

	self.mslotTarget = target;
	if ( target != picked )
		self switchToWeapon( target );
}

// The key the game reported, or else worked out from the pick: next weapon goes to the gun after the melee weapon in
// the inventory and previous weapon to the one before it. That order changes with the class and the match.
pressedKey( gun )
{
	if ( isDefined( self.mslotKey ) && getTime() <= self.mslotKeyTime + 300 )
		return self.mslotKey;
	all = self getWeaponsListAll();
	first = undefined;
	after = undefined;
	passed = false;
	for ( i = 0; i < all.size; i++ )
	{
		if ( all[i] == self.mslotWeapon )
		{
			passed = true;
			continue;
		}
		if ( !( self isGun( all[i] ) ) )
			continue;
		if ( !isDefined( first ) )
			first = all[i];
		if ( passed && !isDefined( after ) )
			after = all[i];
	}
	if ( !isDefined( after ) )
		after = first;
	if ( isDefined( after ) && after == gun )
		return "mslot_next";
	return "mslot_prev";
}

// The player's gun with this name, also when it is the name of its alternate fire mode (altfirescar_mp is scar_mp).
gunOf( weapon )
{
	if ( self isGun( weapon ) )
		return weapon;
	if ( !isSubStr( weapon, "altfire" ) && !isSubStr( weapon, "gl_" ) )
		return undefined;
	guns = self getWeaponsListPrimaries();
	for ( i = 0; i < guns.size; i++ )
	{
		if ( guns[i] == self.mslotWeapon )
			continue;
		if ( weapon == "altfire" + guns[i] || weapon == "gl_" + guns[i] )
			return guns[i];
	}
	return undefined;
}

// the primary, or after a pick-up the gun that is not the secondary
otherGun( secondary )
{
	if ( isDefined( self.primaryWeapon ) && self.primaryWeapon != "none" && self isGun( self.primaryWeapon ) )
		return self.primaryWeapon;
	guns = self getWeaponsListPrimaries();
	for ( i = 0; i < guns.size; i++ )
	{
		if ( guns[i] != self.mslotWeapon && ( !isDefined( secondary ) || guns[i] != secondary ) )
			return guns[i];
	}
	return undefined;
}

isGun( weapon )
{
	if ( weapon == self.mslotWeapon )
		return false;
	guns = self getWeaponsListPrimaries();
	for ( i = 0; i < guns.size; i++ )
	{
		if ( guns[i] == weapon )
			return true;
	}
	return false;
}

// a new class or a respawn: forget the old melee weapon
listenLoadout()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "giveLoadout" );
		self.mslotWeapon = undefined;
		self.mslotOut = undefined;
	}
}

// Takes the class melee weapon out of the normal weapon cycle and remembers it.
stowWeapon()
{
	melees = self getWeaponsListMelees();
	if ( !melees.size || !isDefined( self.class_num ) )
		return;
	class = self codol_getLoadoutItem( self.class_num, "swordWpn" );
	if ( !isDefined( class ) || class == "" || class == "none" )
		return;
	if ( !isSubStr( class, "_mp" ) )
		class = class + "_mp";

	for ( i = 0; i < melees.size; i++ )
	{
		// a class with no guns keeps it as its normal weapon
		if ( melees[i] != class || !isDefined( self firstGun( class ) ) )
			continue;
		current = self getCurrentWeapon();
		if ( current == class )
		{
			self switchToWeapon( self firstGun( class ) );
			return;		// taken once the gun is up
		}
		self.mslotWeapon = class;
		self takeWeapon( class );
		return;
	}
}

firstGun( melee )
{
	guns = self getWeaponsListPrimaries();
	for ( i = 0; i < guns.size; i++ )
	{
		if ( guns[i] != melee )
			return guns[i];
	}
	return undefined;
}

checkHold()
{
	if ( !isDefined( self.mslotWeapon ) || !( self meleeButtonPressed() ) )
	{
		self.mslotHeldSince = undefined;
		self.mslotIgnore = undefined;
		return;
	}
	if ( !isDefined( self.mslotHeldSince ) )
	{
		self.mslotHeldSince = getTime();
		return;
	}
	if ( isDefined( self.mslotIgnore ) || getTime() < self.mslotHeldSince + level.meleeSlotHold )
		return;
	self.mslotIgnore = true;	// once per hold

	// only from one of the player's own guns, never from a killstreak, a bomb or empty hands
	current = self getCurrentPrimaryWeapon();
	if ( !isDefined( self gunOf( current ) ) || self getCurrentWeapon() == "none" || ( isDefined( level.killstreakWeapons ) && isDefined( level.killstreakWeapons[current] ) ) )
		return;

	self.mslotBefore = current;
	self.mslotTarget = undefined;
	self.mslotKey = undefined;
	self.mslotReached = undefined;
	self.mslotHidden = undefined;
	self.mslotCut = undefined;
	self.mslotOut = getTime();
	self.mslotRetry = getTime() + 1000;
	self giveWeapon( self.mslotWeapon );
	self switchToWeapon( self.mslotWeapon );	// the game finishes the knife swing before it switches
}

weaponOut()
{
	if ( !( self hasWeapon( self.mslotWeapon ) ) )
	{
		self.mslotOut = undefined;
		return;
	}

	// Empty the hands while the knife is still swinging: the melee weapon then comes straight out, without the gun
	// being raised and holstered first. The gun itself stays in the inventory with its ammo.
	if ( !isDefined( self.mslotHidden ) && getTime() >= self.mslotOut + level.meleeSlotHide )
	{
		self.mslotHidden = true;
		if ( self getCurrentPrimaryWeapon() == self.mslotBefore )
		{
			self setSpawnWeapon( self.mslotWeapon );
			self takeWeapon( self.mslotWeapon );
			self giveWeapon( self.mslotWeapon );
			self switchToWeapon( self.mslotWeapon );
			self.mslotCut = true;
			return;
		}
	}

	current = self getCurrentWeapon();
	if ( current == self.mslotWeapon )
	{
		self.mslotReached = true;
		return;
	}
	if ( current == "none" )
	{
		// never leave the player with empty hands
		if ( !isDefined( self.mslotReached ) && getTime() > self.mslotOut + 3000 )
		{
			self.mslotOut = undefined;
			self takeWeapon( self.mslotWeapon );
			back = self.mslotBefore;
			if ( !( self hasWeapon( back ) ) )
				back = self firstGun( self.mslotWeapon );
			if ( isDefined( back ) )
				self switchToWeapon( back );
		}
		return;
	}

	// still finishing the knife swing or putting the gun away
	if ( !isDefined( self.mslotReached ) && !isDefined( self.mslotCut ) && getTime() < self.mslotOut + 3000 )
	{
		if ( getTime() > self.mslotRetry )
		{
			self.mslotRetry = getTime() + 1000;
			self switchToWeapon( self.mslotWeapon );
		}
		return;
	}

	// another weapon is up: put the melee weapon back in its slot
	if ( isDefined( self.mslotReached ) && !isDefined( self.mslotTarget ) )
		self chooseGun( current );
	else if ( isDefined( self.mslotTarget ) && current != self.mslotTarget && self hasWeapon( self.mslotTarget ) && !( isDefined( level.killstreakWeapons ) && isDefined( level.killstreakWeapons[current] ) ) )
		self switchToWeapon( self.mslotTarget );
	self.mslotOut = undefined;
	self takeWeapon( self.mslotWeapon );
}

secondaryGun()
{
	if ( isDefined( self.secondaryWeapon ) && self.secondaryWeapon != "none" && self hasWeapon( self.secondaryWeapon ) )
		return self.secondaryWeapon;
	guns = self getWeaponsListPrimaries();
	for ( i = 0; i < guns.size; i++ )
	{
		if ( guns[i] != self.mslotWeapon && ( !isDefined( self.primaryWeapon ) || guns[i] != self.primaryWeapon ) )
			return guns[i];
	}
	return undefined;
}
