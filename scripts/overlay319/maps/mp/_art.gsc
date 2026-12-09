// Clean-room multiplayer art/DOF helper module.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
}

setDefaultDepthOfField( player )
{
	if ( isDefined( player ) )
		player setDepthOfField( 0, 0, 512, 512, 4, 0 );
	else if ( isPlayer( self ) )
		self setDepthOfField( 0, 0, 512, 512, 4, 0 );
}

javelin_dof()
{
	if ( isPlayer( self ) )
		self setDepthOfField( 0, 0, 512, 512, 4, 0 );
}
