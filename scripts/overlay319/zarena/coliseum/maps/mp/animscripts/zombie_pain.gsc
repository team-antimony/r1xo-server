// za_coliseum zombie_pain animscript (island bugger/crab hooks omitted).
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zombiemode_utility;
#include maps\mp\animscripts\zombie_shared;

#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self setFlashBanged( false );

	if ( is_true( self.a.disablePain ) || !is_true( self.allowpain ) )
		return;

	if ( is_true( self.a.nextStandingHitDying ) )
		self.health = 1;

	now = getTime();
	shotgun = is_true( self.zm_shotgun_hit_pending );
	self.zm_shotgun_hit_pending = false;
	if ( shotgun && is_true( self.has_legs ) )
	{
		self.a.painTime = now;
		self shotgun_knockdown();
		return;
	}
	if ( isDefined( self.a.painTime ) && now - self.a.painTime < level.zombie_pain_interval * 1000 )
		return;
	self.a.painTime = now;

	if ( isDefined( self.pain_override ) )
	{
		self [[ self.pain_override ]]();
		return;
	}

	self endon( "zm_shotgun_hit" );
	painAnim = getPainAnim();
	if ( !isDefined( painAnim ) )
		return;
	self animmode( "gravity" );

	self setFlaggedAnimKnobAll( "painanim", painAnim, %body, 1, 0.1, self.animplaybackrate );

	DoNoteTracksForTime( getAnimLength( painAnim ), "painanim" );

	self clearAnim( painAnim, 0.2 );
	self animmode( "normal" );
}

shotgun_knockdown()
{
	fall = %ai_zombie_thundergun_hit_flatonback;
	getup = %ai_zombie_thundergun_getup_a;
	self.zm_shotgun_reaction_end = getTime() + int( ( getAnimLength( fall ) + getAnimLength( getup ) + 0.1 ) * 1000 );
	self animmode( "nophysics" );
	self orientmode( "face angle", self.angles[ 1 ] );
	self setFlaggedAnimKnobAllRestart( "shotgun_fall", fall, %body, 1, 0.05, 1 );
	self DoNoteTracksForTime( getAnimLength( fall ), "shotgun_fall" );
	if ( is_true( self.has_legs ) )
	{
		self setFlaggedAnimKnobAllRestart( "shotgun_getup", getup, %body, 1, 0.05, 1 );
		self DoNoteTracksForTime( getAnimLength( getup ), "shotgun_getup" );
		self clearAnim( getup, 0.1 );
	}
	else
		self clearAnim( fall, 0.1 );
	self.zm_shotgun_reaction_end = getTime();
	self animmode( "normal" );
}

getPainAnim()
{
	if ( is_true( self.has_legs ) )
	{
		if ( isDefined( self.damagelocation ) )
		{
			switch ( self.damagelocation )
			{
			case "left_arm_upper": case "left_arm_lower": case "left_hand":
				return %ai_zombie_shot_arm_left;
			case "right_arm_upper": case "right_arm_lower": case "right_hand":
				return %ai_zombie_shot_arm_right;
			}
		}
		if ( randomInt( 2 ) == 0 )
			return %ai_zombie_shot_arm_left;
		return %ai_zombie_shot_arm_right;
	}

	return undefined;
}
