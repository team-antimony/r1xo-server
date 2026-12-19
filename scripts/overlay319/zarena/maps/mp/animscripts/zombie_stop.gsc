// Clean-room Zarena zombie stop animscript.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self.safetochangescript = true;
	self animMode( "normal" );
	self orientMode( "face enemy or motion" );
	if ( isDefined( level.za_anims ) && isDefined( level.za_anims[ "idle" ] ) )
	{
		self setFlaggedAnimKnobAllRestart( "za_stop", level.za_anims[ "idle" ], %body, 1.0, 0.2, 1.0 );
	}
	for ( ;; )
	{
		wait 0.5;
	}
}
