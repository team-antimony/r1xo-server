// Clean-room zombie pain reaction animation script.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\animscripts\zombie_shared;
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self setFlashBanged( false );

	if ( isDefined( self.allowpain ) && !self.allowpain )
	{
		return;
	}

	now = getTime();
	interval = 1500;
	if ( isDefined( level.zombie_pain_interval ) )
	{
		interval = int( level.zombie_pain_interval * 1000 );
	}
	if ( isDefined( self.zombie_last_pain ) && now - self.zombie_last_pain < interval )
	{
		return;
	}
	self.zombie_last_pain = now;

	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "pain" );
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
	self setFlaggedAnimKnobAll( "painanim", clip, %body, 1, 0.1, rate );
	len = getAnimLength( clip );
	if ( len <= 0 )
	{
		len = 0.6;
	}
	self zombie_note_pump_for_time( len, "painanim", undefined );
	self clearAnim( clip, 0.2 );
	self animmode( "normal" );
}
