// Clean-room Zarena zombie pain animscript.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self.safetochangescript = false;
	if ( isDefined( level.za_anims ) && isDefined( level.za_anims[ "taunt" ] ) )
	{
		self setFlaggedAnimKnobAllRestart( "za_pain", level.za_anims[ "taunt" ], %body, 1.0, 0.1, 1.2 );
	}
	wait 0.25;
	self.safetochangescript = true;
}
