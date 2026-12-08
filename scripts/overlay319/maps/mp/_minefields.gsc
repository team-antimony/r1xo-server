// Clean-room multiplayer minefield trigger handler.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	minefields();
}

minefields()
{
	triggers = getEntArray( "minefield", "targetname" );
	if ( !triggers.size )
		return;

	level._effect[ "mine_explosion" ] = loadFx( "explosions/grenadeExp_dirt" );

	for ( i = 0; i < triggers.size; i++ )
		triggers[ i ] thread minefield_think();
}

minefield_think()
{
	for ( ;; )
	{
		self waittill( "trigger", other );
		if ( !isPlayer( other ) || !isAlive( other ) )
			continue;
		if ( isDefined( other.minefield ) )
			continue;

		other thread minefield_kill( self );
	}
}

minefield_kill( trigger )
{
	self endon( "death" );
	self endon( "disconnect" );

	self.minefield = true;
	self playSound( "minefield_click" );

	wait( 0.5 );

	if ( self isTouching( trigger ) )
	{
		origin = self getOrigin();
		playFx( level._effect[ "mine_explosion" ], origin );
		self playSound( "explo_mine" );
		radiusDamage( origin, 100, 1000, 1000 );
	}

	self.minefield = undefined;
}
