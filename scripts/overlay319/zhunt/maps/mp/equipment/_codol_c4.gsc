// SPDX-License-Identifier: AGPL-3.0-or-later

precache()
{
	foreach ( weapon in strTok( "c4_mp c4_zm", " " ) )
		if ( codol_isWeaponMounted( weapon ) )
			precacheItem( weapon );
}

waitForDoubleUse()
{
	for ( ;; )
	{
		while ( !self useButtonPressed() ) wait 0.05;
		pressedAt = getTime();
		while ( self useButtonPressed() ) wait 0.05;
		if ( getTime() - pressedAt >= 500 ) continue;

		releasedAt = getTime();
		while ( !self useButtonPressed() && getTime() - releasedAt < 500 ) wait 0.05;
		if ( getTime() - releasedAt >= 500 ) continue;

		pressedAt = getTime();
		while ( self useButtonPressed() ) wait 0.05;
		if ( getTime() - pressedAt < 500 ) return;
	}
}

// Survival and Zombies have their own equipment watchers. Keep their charges
// with the thrower and use the same native missile detonation as Multiplayer.
watchDoubleUse()
{
	self endon( "disconnect" );
	self endon( "codol_coop_c4_empty" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waitForDoubleUse();
		if ( isAlive( self ) )
			self detonateCharges( undefined );
	}
}

detonateCharges( weapon )
{
	charges = self.codol_coop_c4;
	self.codol_coop_c4 = [];
	foreach ( charge in charges )
	{
		if ( !isDefined( charge ) )
			continue;
		if ( !isDefined( weapon ) || charge.codol_coop_c4_weapon == weapon )
			charge detonate( self );
		else
			self.codol_coop_c4[self.codol_coop_c4.size] = charge;
	}
	if ( !self.codol_coop_c4.size )
		self notify( "codol_coop_c4_empty" );
}

cleanupOnDisconnect()
{
	level endon( "game_ended" );
	self waittill( "disconnect" );
	foreach ( charge in self.codol_coop_c4 )
		if ( isDefined( charge ) )
			charge delete();
}
