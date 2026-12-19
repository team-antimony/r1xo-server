// Clean-room Zarena zombie death animscript.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	self endon( "killanimscript" );
	self.safetochangescript = false;
	self animMode( "gravity" );
	if ( isDefined( level.za_anims ) && isDefined( level.za_anims[ "death" ] ) )
	{
		self setFlaggedAnimKnobAllRestart( "za_death", level.za_anims[ "death" ], %body, 1.0, 0.1, 1.0 );
		wait 1.2;
	}
	else
	{
		wait 0.5;
	}
}
