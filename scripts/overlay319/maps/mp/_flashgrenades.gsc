// Clean-room multiplayer flashbang effect handler.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	precacheShellShock( "flashbang_mp" );
}

isFlashbanged()
{
	return isDefined( self.flashEndTime ) && gettime() < self.flashEndTime;
}

monitorFlash()
{
	self endon( "disconnect" );
	self.flashEndTime = 0;

	for ( ;; )
	{
		self waittill( "flashbang", origin, amount_distance, amount_angle, attacker );

		if ( !isAlive( self ) )
			continue;

		hurtattacker = false;
		hurtvictim = true;

		if ( amount_angle < 0.5 )
			amount_angle = 0.5;
		else if ( amount_angle > 0.8 )
			amount_angle = 1.0;

		duration = amount_distance * amount_angle * 6.0;
		if ( duration < 0.25 )
			continue;

		rumbleduration = undefined;
		if ( duration > 2.0 )
			rumbleduration = 0.75;
		else
			rumbleduration = 0.25;

		if ( level.teamBased && isDefined( attacker ) && isDefined( attacker.pers[ "team" ] ) && attacker.pers[ "team" ] == self.pers[ "team" ] && attacker != self )
		{
			if ( level.friendlyfire == 0 )
				continue;
			else if ( level.friendlyfire == 1 )
				hurtvictim = true;
			else if ( level.friendlyfire == 2 )
			{
				hurtvictim = false;
				hurtattacker = true;
			}
			else if ( level.friendlyfire == 3 )
			{
				hurtvictim = true;
				hurtattacker = true;
			}
		}

		if ( hurtvictim )
			self thread applyFlash( duration, rumbleduration );
		if ( hurtattacker && isDefined( attacker ) )
			attacker thread applyFlash( duration, rumbleduration );
	}
}

applyFlash( duration, rumbleduration )
{
	protectionScale = self getSelectedPerkModifierValue( "modFlashProtectionScale" );
	if ( isDefined( protectionScale ) )
	{
		duration *= protectionScale;
		if ( duration <= 0.05 )
			return;
		if ( isDefined( rumbleduration ) )
			rumbleduration *= protectionScale;
	}

	if ( !isDefined( self.flashDuration ) || duration > self.flashDuration )
		self.flashDuration = duration;
	if ( !isDefined( self.flashRumbleDuration ) || rumbleduration > self.flashRumbleDuration )
		self.flashRumbleDuration = rumbleduration;

	self thread playFlashSound( duration );

	wait( 0.05 );

	if ( isDefined( self.flashDuration ) )
	{
		self shellShock( "flashbang_mp", self.flashDuration );
		self.flashEndTime = gettime() + int( self.flashDuration * 1000 );
	}

	self.flashDuration = undefined;
	self.flashRumbleDuration = undefined;
}

playFlashSound( duration )
{
	self endon( "death" );
	self endon( "disconnect" );

	if ( duration <= 0.5 )
		return;

	self playLocalSound( "flashbang_ring_loop" );
	wait( duration );
	self stopLocalSound( "flashbang_ring_loop" );
}

monitorRCBombFlash()
{
	self endon( "death" );
	self endon( "detonate" );

	for ( ;; )
	{
		self waittill( "flashbang", origin, amount_distance, amount_angle, attacker );
		if ( isDefined( self.owner ) )
			self.owner notify( "rcbomb_flashed", amount_distance, amount_angle, attacker );
	}
}
