// Clean-room zombie move animation script honoring needs_run_update, stop_soon, and crawlers.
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
	self.needs_run_update = true;
	self thread watch_stop_soon();
	ticks = 0;

	for ( ;; )
	{
		if ( !isDefined( self.needs_run_update ) || self.needs_run_update || ticks >= 10 )
		{
			self apply_run_anim();
			ticks = 0;
		}
		ticks = ticks + 1;
		wait( 0.1 );
	}
}

watch_stop_soon()
{
	self endon( "killanimscript" );
	self endon( "death" );
	for ( ;; )
	{
		self waittill( "stop_soon" );
		self.needs_run_update = true;
	}
}

apply_run_anim()
{
	clip = self zombie_run_clip();
	if ( !isDefined( clip ) )
	{
		return;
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
	self.needs_run_update = false;
	self setFlaggedAnimKnobAll( "runanim", clip, %body, 1, 0.25, rate );
}

zombie_run_clip()
{
	crawl = isDefined( self.has_legs ) && !self.has_legs;
	speed = "walk";
	if ( crawl )
	{
		speed = "crawl";
	}
	else if ( isDefined( self.zombie_move_speed ) )
	{
		speed = self.zombie_move_speed;
	}
	if ( !isDefined( self.zombie_cached_clip ) || !isDefined( self.zombie_cached_speed ) || self.zombie_cached_speed != speed )
	{
		group = "walk";
		if ( speed == "crawl" )
		{
			group = "crawl";
		}
		else if ( speed == "run" )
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
