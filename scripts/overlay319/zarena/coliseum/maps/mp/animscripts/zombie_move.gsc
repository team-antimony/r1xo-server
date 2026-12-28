// za_coliseum zombie_move animscript (island wraith/crab hooks omitted).
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zombiemode_utility;
#include maps\mp\animscripts\zombie_shared;

#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );

	self orientmode( "face motion" );
	self animmode( "normal" );

	MoveMainLoop();
}

MoveMainLoop()
{
	self endon( "killanimscript" );

	self.a.runLoopCount = randomInt( 10000 );
	prevLoopTime = 0;

	if ( isDefined( self.zombie_move_speed ) && self.zombie_move_speed != "walk" )
	{
		if ( isDefined( self.pathGoalPos ) && distanceSquared( self.origin, self.pathGoalPos ) < 4096 )
			self.a.movement = "walk";
	}

	for ( ;; )
	{
		loopTime = self getAnimTime( %walk_and_run_loops );
		if ( loopTime < prevLoopTime )
			self.a.runLoopCount++;
		prevLoopTime = loopTime;

		MoveRun();
	}
}

MoveRun()
{
	self endon( "killanimscript" );

	if ( is_true( self.has_legs ) )
		MoveStandRun();
	else
		MoveCrawl();
}

MoveStandRun()
{
	runAnim = current_run_anim();
	if ( !isDefined( runAnim ) )
	{
		wait( 0.05 );
		return;
	}

	self setFlaggedAnimKnobAll( "runanim", runAnim, %body, 1, 0.2, self maps\mp\gametypes\_zombiemode_locomotion::playback_rate() );
	DoNoteTracksForTime( level.zombie_run_anim_update_time, "runanim" );
}

MoveCrawl()
{
	crawlAnim = self.crawl_anim;
	if ( !isDefined( crawlAnim ) )
		crawlAnim = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "crawl" );
	if ( !isDefined( crawlAnim ) )
	{
		wait( 0.05 );
		return;
	}

	self setFlaggedAnimKnobAll( "runanim", crawlAnim, %body, 1, 0.2, self maps\mp\gametypes\_zombiemode_locomotion::playback_rate() );
	DoNoteTracksForTime( level.zombie_run_anim_update_time, "runanim" );
}

current_run_anim()
{
	if ( isDefined( self.enemy ) && isDefined( self.run_combatanim ) )
		return self.run_combatanim;

	if ( isDefined( self.run_noncombatanim ) )
		return self.run_noncombatanim;

	if ( isDefined( self.run_combatanim ) )
		return self.run_combatanim;

	// Fall back to _zombie_anims::zombie_anims_init() tables populated by zombie_init.gsc.
	speed = "walk";
	if ( isDefined( self.zombie_move_speed ) )
		speed = self.zombie_move_speed;
	if ( !isDefined( self.zombie_cached_clip ) || !isDefined( self.zombie_cached_speed ) || self.zombie_cached_speed != speed )
	{
		group = "walk";
		if ( speed == "run" )
			group = "run";
		else if ( speed == "sprint" || speed == "super_sprint" )
			group = "sprint";
		self.zombie_cached_clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( group );
		self.zombie_cached_speed = speed;
	}
	return self.zombie_cached_clip;
}
