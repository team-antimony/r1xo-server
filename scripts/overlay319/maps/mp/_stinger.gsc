// Clean-room Stinger launcher lock-on loop.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	precacheShader( "hud_fofbox_hostile_vehicle" );
}

StingerUsageLoop()
{
	self endon( "death" );
	self endon( "disconnect" );

	for ( ;; )
	{
		wait( 0.25 );
		if ( !isAlive( self ) )
			continue;

		weap = self getCurrentWeapon();
		if ( !isDefined( weap ) || !isSubStr( weap, "stinger" ) )
		{
			self weaponLockFree();
			continue;
		}
	}
}
