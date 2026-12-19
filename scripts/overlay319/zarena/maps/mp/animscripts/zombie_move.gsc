// Clean-room Zarena zombie move animscript.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self.safetochangescript = true;
	self animMode( "normal" );
	self orientMode( "face goal" );
	if ( isDefined( level.za_anims ) && isDefined( level.za_anims[ "run" ] ) )
	{
		self setFlaggedAnimKnobAllRestart( "za_move", level.za_anims[ "run" ], %body, 1.0, 0.2, 1.0 );
	}
	for ( ;; )
	{
		wait 0.5;
	}
}
