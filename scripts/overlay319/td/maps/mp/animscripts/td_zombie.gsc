// Clean-room Tower Defence (td) zombie actor animscript for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

init()
{
	self.r1xo_td_idle = %ai_zombie_idle_01;
	self.r1xo_td_walk = %ai_zombie_walk_v2_t5;
	self.r1xo_td_run = %ai_zombie_run_v1;
	self.r1xo_td_melee = %ai_zombie_walk_attack_v1;
	self.r1xo_td_death = %ai_zombie_death_v1;
	self.a = spawnStruct();
	self.a.pose = "stand";
	self.a.movement = "run";
	self.animplaybackrate = 1.0;
	self.moveplaybackrate = 1.0;
	self.pathEnemyFightDist = 64;
	self.stopAnimDistSq = 1024;
	self.safeToChangeScript = true;
}

stop()
{
	self endon( "death" );
	self endon( "killanimscript" );
	self animMode( "normal" );
	self orientMode( "face current" );
	self setFlaggedAnimKnobAllRestart( "td_idle", self.r1xo_td_idle, %body, 1, 0.2, 1.0 );
	for ( ;; )
		wait( 0.25 );
}

move()
{
	self endon( "death" );
	self endon( "killanimscript" );
	self animMode( "normal" );
	self orientMode( "face motion" );
	clip = self.r1xo_td_run;
	if ( isDefined( self.r1xo_td_slow ) && self.r1xo_td_slow )
		clip = self.r1xo_td_walk;
	rate = 1.0;
	if ( isDefined( self.r1xo_td_speed_rate ) )
		rate = self.r1xo_td_speed_rate;
	self setFlaggedAnimKnobAllRestart( "td_move", clip, %body, 1, 0.2, rate );
	for ( ;; )
		wait( 0.25 );
}

combat()
{
	self endon( "death" );
	self endon( "killanimscript" );
	self animMode( "normal" );
	self orientMode( "face enemy" );
	self setFlaggedAnimKnobAllRestart( "td_melee", self.r1xo_td_melee, %body, 1, 0.15, 1.0 );
	wait( 0.6 );
}

death()
{
	self animMode( "normal" );
	self setFlaggedAnimKnobAllRestart( "td_death", self.r1xo_td_death, %body, 1, 0.1, 1.0 );
	wait( 1.2 );
}

pain()
{
	self endon( "death" );
	self endon( "killanimscript" );
	wait( 0.15 );
}

flashed()
{
	self endon( "death" );
	self endon( "killanimscript" );
	wait( 0.4 );
	if ( isDefined( self ) )
		self setFlashBanged( false );
}

turn()
{
	self endon( "death" );
	self endon( "killanimscript" );
	self orientMode( "face motion" );
	wait( 0.05 );
}

jump( begin, begin_angles, end, animscript )
{
	self endon( "death" );
	self endon( "killanimscript" );
	self move();
}
