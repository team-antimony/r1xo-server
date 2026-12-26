// za_coliseum zombie_stop animscript (island wraith/crab hooks omitted).
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zombiemode_utility;
#include maps\mp\animscripts\zombie_shared;

#using_animtree ("generic_human");

main()
{
	self notify( "stopScript" );
	self endon( "killanimscript" );

	self orientmode( "face default" );
	self animmode( "normal" );

	for ( ;; )
	{
		if ( is_true( self.has_legs ) )
			idle = %zombie_stationary_idle_v7;
		else
			idle = %ai_zombie_idle_crawl;

		self setFlaggedAnimKnobAll( "idleanim", idle, %body, 1, 0.3, self.animplaybackrate );

		DoNoteTracksForTime( 1, "idleanim" );
	}
}
