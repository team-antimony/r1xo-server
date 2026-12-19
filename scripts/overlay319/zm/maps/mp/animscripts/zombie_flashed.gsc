// Clean-room zombie flashed reaction animation script.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\animscripts\zombie_shared;
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self setFlashBanged( false );

	if ( isDefined( self.has_legs ) && !self.has_legs )
	{
		return;
	}
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "flash" );
	if ( !isDefined( clip ) )
	{
		return;
	}
	rate = 1.0;
	if ( isDefined( self.animplaybackrate ) )
	{
		rate = self.animplaybackrate;
	}
	self animmode( "gravity" );
	self setFlaggedAnimKnobAllRestart( "flashanim", clip, %body, 1, 0.2, rate );
	len = getAnimLength( clip );
	if ( len <= 0 )
	{
		len = 0.8;
	}
	self zombie_note_pump_for_time( len, "flashanim", undefined );
	self animmode( "normal" );
}
