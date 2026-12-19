// Clean-room Zarena zombie jump animscript.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self.safetochangescript = false;
	if ( isDefined( level.za_anims ) && isDefined( level.za_anims[ "jump" ] ) )
	{
		self setFlaggedAnimKnobAllRestart( "za_jump", level.za_anims[ "jump" ], %body, 1.0, 0.1, 1.0 );
	}
	wait 0.6;
	self.safetochangescript = true;
}
