// Clean-room zombie pain animscript: hitloc/thundergun reactions, zero clearAnim bind-pose snap.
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
	if ( isDefined( self.has_legs ) && !self.has_legs )
	{
		return;
	}
	if ( isDefined( self.zm_thundergun_knockdown ) && self.zm_thundergun_knockdown )
	{
		self.zm_thundergun_knockdown = undefined;
		self play_thundergun_knockdown();
		return;
	}
	if ( !self pain_cooldown_ready() )
	{
		return;
	}
	clip = self pick_pain_clip();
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
	self setFlaggedAnimKnobAll( "painanim", clip, %body, 1, 0.12, rate );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.1 )
	{
		len = 0.55;
	}
	self zombie_note_pump_for_time( len, "painanim", undefined );
	self animmode( "normal" );
}

pain_cooldown_ready()
{
	now = getTime();
	interval = 1500;
	if ( isDefined( level.zombie_pain_interval ) )
	{
		interval = int( level.zombie_pain_interval * 1000 );
	}
	if ( isDefined( self.zombie_last_pain ) && now - self.zombie_last_pain < interval )
	{
		return false;
	}
	self.zombie_last_pain = now;
	return true;
}

pick_pain_clip()
{
	loc = self.damagelocation;
	if ( isDefined( loc ) )
	{
		if ( isSubStr( loc, "left" ) )
		{
			return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "pain_left" );
		}
		if ( isSubStr( loc, "right" ) )
		{
			return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "pain_right" );
		}
	}
	return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "pain" );
}

play_thundergun_knockdown()
{
	hit = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "thundergun_hit" );
	if ( isDefined( hit ) )
	{
		self animmode( "gravity" );
		self setFlaggedAnimKnobAllRestart( "tgunhit", hit, %body, 1, 0.1, 1.0 );
		len = getAnimLength( hit );
		if ( !isDefined( len ) || len <= 0.1 )
		{
			len = 1.0;
		}
		self zombie_note_pump_for_time( len, "tgunhit", undefined );
	}
	getup = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "thundergun_getup" );
	if ( isDefined( getup ) )
	{
		self setFlaggedAnimKnobAllRestart( "tgunup", getup, %body, 1, 0.15, 1.0 );
		upLen = getAnimLength( getup );
		if ( !isDefined( upLen ) || upLen <= 0.1 )
		{
			upLen = 1.0;
		}
		self zombie_note_pump_for_time( upLen, "tgunup", undefined );
	}
	self animmode( "normal" );
}
