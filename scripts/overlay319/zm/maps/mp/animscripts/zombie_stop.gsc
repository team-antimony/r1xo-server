// Clean-room zombie stop (idle) animation script using true retail idle pools.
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

	clip = self pick_idle_clip();
	if ( !isDefined( clip ) )
	{
		for ( ;; )
		{
			wait( 0.2 );
		}
	}
	rate = 1.0;
	if ( isDefined( self.animplaybackrate ) )
	{
		rate = self.animplaybackrate;
	}
	self setFlaggedAnimKnobAll( "idleanim", clip, %body, 1, 0.3, rate );
	for ( ;; )
	{
		self zombie_note_pump_for_time( 2.5, "idleanim", undefined );
		nextClip = self pick_idle_clip();
		if ( isDefined( nextClip ) && nextClip != clip )
		{
			clip = nextClip;
			self setFlaggedAnimKnobAll( "idleanim", clip, %body, 1, 0.3, rate );
		}
	}
}

pick_idle_clip()
{
	if ( isDefined( self.has_legs ) && !self.has_legs )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "idle_crawl" );
	}
	if ( !isDefined( self.zombie_cached_idle ) )
	{
		self.zombie_cached_idle = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "idle_stand" );
	}
	return self.zombie_cached_idle;
}
