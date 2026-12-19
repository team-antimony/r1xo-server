// Clean-room ZM zombie jump/traverse animscript.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self.safetochangescript = false;
	if ( isDefined( level.zm_anims ) && isDefined( level.zm_anims[ "jump" ] ) )
	{
		self setFlaggedAnimKnobAllRestart( "zm_jump", level.zm_anims[ "jump" ], %body, 1.0, 0.1, 1.0 );
	}
	wait 0.6;
	self.safetochangescript = true;
}
