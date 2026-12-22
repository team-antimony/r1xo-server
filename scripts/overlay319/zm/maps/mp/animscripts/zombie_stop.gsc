// Clean-room zombie stop (idle) animation script.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\animscripts\zombie_shared;
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self orientmode( "face enemy or motion" );
	self animmode( "normal" );
	self.safetochangescript = true;

	for ( ;; )
	{
		rate = 1.0;
		if ( isDefined( self.has_legs ) && !self.has_legs )
		{
			clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "idle_crawl" );
		}
		else
		{
			// Avoid freezing in static A-pose (%zombie_stationary_idle_v7); sway slowly with a walk clip.
			clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "walk" );
			rate = 0.45;
		}
		if ( !isDefined( clip ) )
		{
			wait( 0.1 );
			continue;
		}
		if ( isDefined( self.animplaybackrate ) && isDefined( self.has_legs ) && !self.has_legs )
		{
			rate = self.animplaybackrate;
		}
		self setFlaggedAnimKnobAll( "idleanim", clip, %body, 1, 0.3, rate );
		self zombie_note_pump_for_time( 1.2, "idleanim", undefined );
	}
}
