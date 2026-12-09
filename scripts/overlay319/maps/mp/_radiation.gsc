// Clean-room multiplayer radiation trigger handler.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	radiation();
}

radiation()
{
	triggers = getEntArray( "radiation", "targetname" );
	if ( !triggers.size )
		return;

	precacheShellShock( "radiation_low" );
	precacheShellShock( "radiation_med" );
	precacheShellShock( "radiation_high" );

	for ( i = 0; i < triggers.size; i++ )
		triggers[ i ] thread radiation_think();
}

radiation_think()
{
	for ( ;; )
	{
		self waittill( "trigger", other );
		if ( !isPlayer( other ) || !isAlive( other ) )
			continue;
		if ( isDefined( other.inRadiation ) )
			continue;

		other thread radiation_apply( self );
	}
}

radiation_apply( trigger )
{
	self endon( "death" );
	self endon( "disconnect" );

	self.inRadiation = true;
	elapsed = 0.0;

	while ( isAlive( self ) && self isTouching( trigger ) )
	{
		if ( elapsed >= 4.0 )
		{
			self shellShock( "radiation_high", 1.5 );
			radiusDamage( self.origin, 16, 40, 40 );
		}
		else if ( elapsed >= 2.0 )
		{
			self shellShock( "radiation_med", 1.5 );
		}
		else
		{
			self shellShock( "radiation_low", 1.5 );
		}
		wait( 1.0 );
		elapsed += 1.0;
	}

	self.inRadiation = undefined;
}
