// Clean-room Zarena zombie combat animscript.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self.safetochangescript = false;
	self animMode( "normal" );
	self orientMode( "face enemy" );
	if ( isDefined( level.za_anims ) && isDefined( level.za_anims[ "attack" ] ) )
	{
		self setFlaggedAnimKnobAllRestart( "za_combat", level.za_anims[ "attack" ], %body, 1.0, 0.1, 1.0 );
	}
	wait 0.55;
	self.safetochangescript = true;
}
