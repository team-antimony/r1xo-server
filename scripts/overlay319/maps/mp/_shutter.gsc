// Clean-room ambient wind shutter mover.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	shutters = getEntArray( "shutter", "targetname" );
	if ( !shutters.size )
		return;

	for ( i = 0; i < shutters.size; i++ )
		shutters[ i ] thread shutter_sway();
}

shutter_sway()
{
	baseAngles = self.angles;
	for ( ;; )
	{
		delta = randomFloatRange( -6.0, 6.0 );
		dur = randomFloatRange( 1.2, 3.0 );
		self rotateTo( ( baseAngles[ 0 ], baseAngles[ 1 ] + delta, baseAngles[ 2 ] ), dur, dur * 0.25, dur * 0.25 );
		self waittill( "rotatedone" );
		wait( randomFloatRange( 0.2, 1.5 ) );
	}
}
