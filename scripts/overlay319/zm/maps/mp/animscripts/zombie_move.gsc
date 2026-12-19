// Clean-room ZM zombie move animscript.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self.safetochangescript = true;
	self animMode( "normal" );
	self orientMode( "face goal" );

	clip = level.zm_anims[ "walk" ];
	if ( isDefined( self.zm_speed_tier ) )
	{
		if ( self.zm_speed_tier == "sprint" && isDefined( level.zm_anims[ "sprint" ] ) )
		{
			clip = level.zm_anims[ "sprint" ];
		}
		else if ( self.zm_speed_tier == "run" && isDefined( level.zm_anims[ "run" ] ) )
		{
			clip = level.zm_anims[ "run" ];
		}
	}
	if ( isDefined( clip ) )
	{
		self setFlaggedAnimKnobAllRestart( "zm_move", clip, %body, 1.0, 0.2, 1.0 );
	}
	for ( ;; )
	{
		wait 0.5;
	}
}
