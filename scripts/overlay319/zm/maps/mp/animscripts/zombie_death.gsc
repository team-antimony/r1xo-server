// Clean-room zombie death animscript: special weapon deaths + ragdoll handoff.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\animscripts\zombie_shared;
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self stopsounds();
	self animmode( "gravity" );

	clip = self pick_death_clip();
	if ( !isDefined( clip ) )
	{
		self startRagdoll();
		wait( 0.5 );
		return;
	}
	self setFlaggedAnimKnobAllRestart( "deathanim", clip, %body, 1, 0.05, 1 );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.1 )
	{
		len = 1.4;
	}
	self thread death_ragdoll_trigger( len * 0.65 );
	self zombie_note_pump_for_time( len + 0.1, "deathanim", undefined );
}

death_ragdoll_trigger( delay )
{
	self endon( "killanimscript" );
	wait( delay );
	if ( isDefined( self ) )
	{
		self startRagdoll();
	}
}

pick_death_clip()
{
	crawl = isDefined( self.has_legs ) && !self.has_legs;
	kind = self.zm_death_kind;
	if ( isDefined( kind ) )
	{
		if ( kind == "tesla" )
		{
			if ( crawl )
			{
				return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death_tesla_crawl" );
			}
			return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death_tesla" );
		}
		if ( kind == "freeze" )
		{
			return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death_freeze" );
		}
		if ( kind == "blackhole" )
		{
			if ( crawl )
			{
				return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death_blackhole_crawl" );
			}
			return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death_blackhole" );
		}
		if ( kind == "napalm" )
		{
			return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death_napalm" );
		}
		if ( kind == "thundergun" )
		{
			return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death_thundergun" );
		}
	}
	if ( crawl )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death_crawl" );
	}
	if ( isDefined( self.deathanim ) )
	{
		return self.deathanim;
	}
	return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death" );
}
