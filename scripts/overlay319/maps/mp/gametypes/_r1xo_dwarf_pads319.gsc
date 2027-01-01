// SPDX-License-Identifier: AGPL-3.0-or-later
// Bounce pads on Dwarf (mp_dwarf_sh): each map "jumping_up" trigger fires on
// engine trigger contact, launching players upward while preserving their
// horizontal movement momentum, playing the jump pad sound, and suppressing
// landing fall damage for the flight window.

init()
{
	if ( getDvar( "mapname" ) != "mp_dwarf_sh" || isDefined( level.padsStarted ) )
		return;
	level.padsStarted = true;

	level.padUpVelocity = 700;
	level.padCooldownMs = 350;
	level.padFallSafeMs = 3500;
	level.padLaunchSound = "sfx_nukeb_jumppad";
	level.padTriggers = [];

	level.padOldDamage = level.callbackPlayerDamage;
	level.callbackPlayerDamage = ::padDamage;

	level thread startPads();
}

padDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( sMeansOfDeath == "MOD_FALLING" && isDefined( self.padFallSafeUntil ) && getTime() <= self.padFallSafeUntil )
		return;
	if ( isDefined( level.padOldDamage ) )
		self [[ level.padOldDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

startPads()
{
	level endon( "game_ended" );
	waittillframeend;

	level.padTriggers = getEntArray( "jumping_up", "targetname" );
	if ( level.padTriggers.size <= 0 )
	{
		wait 1;
		level.padTriggers = getEntArray( "jumping_up", "targetname" );
	}

	hasSound = soundExists( level.padLaunchSound );
	codolPrintLn( "CoDOL dwarf pads: wired " + level.padTriggers.size + " jumping_up triggers (sound=" + hasSound + ")" );

	for ( i = 0; i < level.padTriggers.size; i++ )
	{
		if ( isDefined( level.padTriggers[i] ) )
			level.padTriggers[i] thread watchPad();
	}
}

watchPad()
{
	level endon( "game_ended" );

	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !isAlive( player ) )
			continue;
		if ( player padOnCooldown() )
			continue;

		player padLaunch();
	}
}

padOnCooldown()
{
	return isDefined( self.padNextLaunchTime ) && getTime() < self.padNextLaunchTime;
}

padLaunch()
{
	now = getTime();
	self.padNextLaunchTime = now + level.padCooldownMs;
	self.padFallSafeUntil = now + level.padFallSafeMs;

	velocity = self getVelocity();
	self setVelocity( ( velocity[0], velocity[1], level.padUpVelocity ) );

	if ( soundExists( level.padLaunchSound ) )
		playSoundAtPos( self.origin, level.padLaunchSound );
}
