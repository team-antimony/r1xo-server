// Clean-room zombie move animation script.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\animscripts\zombie_shared;
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self orientmode( "face motion" );
	self animmode( "normal" );
	self.safetochangescript = true;

	for ( ;; )
	{
		clip = self zombie_run_clip();
		if ( !isDefined( clip ) )
		{
			wait( 0.05 );
			continue;
		}
		rate = 1.0;
		if ( isDefined( self.moveplaybackrate ) )
		{
			rate = self.moveplaybackrate;
		}
		else if ( isDefined( self.animplaybackrate ) )
		{
			rate = self.animplaybackrate;
		}
		self setFlaggedAnimKnobAll( "runanim", clip, %body, 1, 0.2, rate );
		self zombie_note_pump_for_time( 0.4, "runanim", undefined );
	}
}

zombie_run_clip()
{
	speed = "walk";
	if ( isDefined( self.zombie_move_speed ) )
	{
		speed = self.zombie_move_speed;
	}
	if ( !isDefined( self.zombie_cached_clip ) || !isDefined( self.zombie_cached_speed ) || self.zombie_cached_speed != speed )
	{
		group = "walk";
		if ( speed == "run" )
		{
			group = "run";
		}
		else if ( speed == "sprint" )
		{
			group = "sprint";
		}
		self.zombie_cached_clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( group );
		self.zombie_cached_speed = speed;
	}
	return self.zombie_cached_clip;
}
