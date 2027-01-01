// SPDX-License-Identifier: AGPL-3.0-or-later
// Bounce pads on Dwarf (mp_dwarf_sh): touching a "jumping_up" bounce pad
// automatically launches the player upward and forward, and pressing Jump or
// Sprint just above a pad also triggers a launch. Heights and push are tuned
// for 3.19 movement.

init()
{
	if ( getDvar( "mapname" ) != "mp_dwarf_sh" || isDefined( level.padsStarted ) )
		return;
	level.padsStarted = true;

	// ---- settings ----
	level.padHeight = 250;		// how high a pad throws you, in game units (a normal jump is 39)
	level.padForward = 400;		// how hard it pushes you the way you face (running is about 200); 0 = straight up
	level.padAbove = 80;		// how far above a pad Jump/Sprint still works, in game units (a normal jump is 39)

	level.padTriggers = [];

	// no fall damage from a pad launch
	level.padOldDamage = level.callbackPlayerDamage;
	level.callbackPlayerDamage = ::padDamage;

	level thread findPads();
	level thread watchPlayers();
}

padDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( sMeansOfDeath == "MOD_FALLING" && isDefined( self.padFlying ) )
		return;
	if ( isDefined( level.padOldDamage ) )
		self [[ level.padOldDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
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
	if ( !isDefined( self.padListening ) )
	{
		self.padListening = true;
		self notifyOnPlayerCommand( "pad_sprint", "+breath_sprint" );
		self notifyOnPlayerCommand( "pad_sprint", "+sprint" );
		self notifyOnPlayerCommand( "pad_sprint", "+gostand" );
		self thread listenSprint();
	}

	pressed = isDefined( self.padSprintPressed );
	self.padSprintPressed = undefined;
	held = self sprintButtonPressed() || self jumpButtonPressed();
	if ( held && !isDefined( self.padSprintHeld ) )
		pressed = true;
	self.padSprintHeld = undefined;
	if ( held )
		self.padSprintHeld = true;

	if ( !isAlive( self ) )
	{
		self.padFlying = undefined;
		return;
	}

	// Automatic launch on touching any "jumping_up" bounce pad trigger.
	if ( !( self justLaunched() ) && self touchingPad() )
	{
		self padLaunch();
		return;
	}

	if ( !( self isOnGround() ) )
	{
		self.padLandTime = undefined;
		// a press a moment too high still counts while falling onto the pad
		if ( pressed )
			self.padAirPress = getTime();
		if ( isDefined( self.padAirPress ) && getTime() <= self.padAirPress + 300 && !( self justLaunched() ) && self onPad() )
			self padLaunch();
		return;
	}
	if ( isDefined( self.padAirPress ) )
	{
		if ( getTime() <= self.padAirPress + 300 )
			pressed = true;		// touched down right after the press
		self.padAirPress = undefined;
	}

	// the engine reports the landing a moment around touchdown, so protection ends slightly later
	if ( isDefined( self.padFlying ) && getTime() > self.padFlying + 300 )
	{
		if ( !isDefined( self.padLandTime ) )
			self.padLandTime = getTime();
		else if ( getTime() > self.padLandTime + 250 )
			self.padFlying = undefined;
	}

	if ( pressed && !( self justLaunched() ) && self onPad() )
		self padLaunch();
}

listenSprint()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "pad_sprint" );
		self.padSprintPressed = true;
	}
}

padLaunch()
{
	velocity = self getVelocity();
	if ( level.padForward > 0 )
	{
		// level direction only, so looking up or down does not change the push
		angles = self getPlayerAngles();
		velocity = anglesToForward( ( 0, angles[1], 0 ) ) * level.padForward;
	}
	up = sqrt( 2 * getDvarFloat( "g_gravity" ) * level.padHeight );
	if ( up < 100 )
		up = sqrt( 1600 * level.padHeight );
	self.padFlying = getTime();
	self.padLaunchTime = getTime();
	self.padAirPress = undefined;
	self.padLandTime = undefined;
	self setVelocity( ( velocity[0], velocity[1], up ) );
}

// one touch/press gives one launch, not another on the way up
justLaunched()
{
	return isDefined( self.padLaunchTime ) && getTime() < self.padLaunchTime + 500;
}

touchingPad()
{
	for ( i = 0; i < level.padTriggers.size; i++ )
	{
		if ( isDefined( level.padTriggers[i] ) && self isTouching( level.padTriggers[i] ) )
			return true;
	}
	return false;
}

onPad()
{
	for ( i = 0; i < level.padTriggers.size; i++ )
	{
		if ( isDefined( level.padTriggers[i] ) && ( self isTouching( level.padTriggers[i] ) || self isAbove( level.padTriggers[i] ) ) )
			return true;
	}
	return false;
}

isAbove( pad )
{
	low = pad getAbsMins();
	high = pad getAbsMaxs();
	pos = self.origin;
	// 16 is half the player's width
	if ( pos[0] < low[0] - 16 || pos[0] > high[0] + 16 || pos[1] < low[1] - 16 || pos[1] > high[1] + 16 )
		return false;
	return pos[2] >= low[2] && pos[2] <= high[2] + level.padAbove;
}

findPads()
{
	waittillframeend;
	level.padTriggers = getEntArray( "jumping_up", "targetname" );
	if ( level.padTriggers.size <= 0 )
	{
		wait 1;
		level.padTriggers = getEntArray( "jumping_up", "targetname" );
	}
	codolPrintLn( "CoDOL dwarf pads: found " + level.padTriggers.size + " jumping_up triggers" );
}
