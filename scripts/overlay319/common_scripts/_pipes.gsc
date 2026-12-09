// Clean-room shootable steam/fire pipe handler.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	pipes = getEntArray( "pipe_shootable", "targetname" );
	if ( !pipes.size )
		return;

	for ( i = 0; i < pipes.size; i++ )
		pipes[ i ] thread pipe_think();
}

pipe_think()
{
	self setCanDamage( true );
	self waittill( "damage", amount, attacker, direction_vec, P, type );
	self setCanDamage( false );
}
