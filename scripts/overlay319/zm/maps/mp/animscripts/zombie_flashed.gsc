// Clean-room ZM zombie flashed animscript.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self.safetochangescript = false;
	if ( isDefined( level.zm_anims ) && isDefined( level.zm_anims[ "flashed" ] ) )
	{
		self setFlaggedAnimKnobAllRestart( "zm_flashed", level.zm_anims[ "flashed" ], %body, 1.0, 0.15, 1.0 );
	}
	wait 0.6;
	self.safetochangescript = true;
}
