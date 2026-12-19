// Clean-room ZM zombie death animscript.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	self endon( "killanimscript" );
	self.safetochangescript = false;
	self animMode( "gravity" );
	if ( isDefined( level.zm_anims ) && isDefined( level.zm_anims[ "death" ] ) )
	{
		self setFlaggedAnimKnobAllRestart( "zm_death", level.zm_anims[ "death" ], %body, 1.0, 0.1, 1.0 );
		wait 1.2;
	}
	else
	{
		wait 0.5;
	}
}
