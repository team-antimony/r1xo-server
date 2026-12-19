// Clean-room zombie death animation script.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\animscripts\zombie_shared;
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self stopsounds();
	self animmode( "gravity" );

	clip = undefined;
	if ( isDefined( self.deathanim ) )
	{
		clip = self.deathanim;
	}
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death" );
	}
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death_crawl" );
	}
	if ( !isDefined( clip ) )
	{
		wait( 0.5 );
		return;
	}

	self setFlaggedAnimKnobAllRestart( "deathanim", clip, %body, 1, 0.05, 1 );
	len = getAnimLength( clip );
	if ( len <= 0 )
	{
		len = 1.5;
	}
	self zombie_note_pump_for_time( len + 0.1, "deathanim", undefined );
}
