// Clean-room Javelin launcher lock-on & ADS loop.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
}

JavelinUsageLoop()
{
	self endon( "death" );
	self endon( "disconnect" );

	for ( ;; )
	{
		wait( 0.25 );
		if ( !isAlive( self ) )
			continue;

		weap = self getCurrentWeapon();
		if ( !isDefined( weap ) || !isSubStr( weap, "javelin" ) )
		{
			self weaponLockFree();
			continue;
		}
	}
}

PlayerJavelinAds()
{
	return self playerAds() > 0.9;
}
