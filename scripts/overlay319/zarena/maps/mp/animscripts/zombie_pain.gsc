// zm zombie animscript: zombie_pain.  The flinch.
//
// Ported from T5 animscripts\zombie_pain.gsc:9 main (618 lines), the ordinary
// (non-thundergun, non-special) arm.
//
// CONTRACT WITH THE NATIVE PATH.  MEASURED,
// src/codol/player/codol_actor_lifecycle.cpp:863-869: the frame keeps
// <animscript>_pain selected for as long as THIS THREAD IS ALIVE
// (painRunning), and only then re-evaluates move/combat/stop.  So the flinch
// ends when this function returns, and the function must always return.
// Every wait below is therefore bounded by the clip's own length rather than
// by waiting for an "end" that a missing notetrack would never deliver.
//
// TAKEN, by T5 line:
//   :11  SetFlashBanged(false)
//   :36  the self.a.disablePain gate
//   :44  self.a.painTime = GetTime()
//   :51  the nextStandingHitDying rule (the next standing hit kills)
//   :71  AnimMode("gravity")
//   :90  getPainAnim, reduced to the two pools CoDOL ships
//   the SetFlaggedAnim + notetrack wait
//
// NOT TAKEN, and why:
//   T5's thundergun launch/landing controller. Shotguns use the shipped
//     flat-on-back/getup pair below, holding the actor at its hit position
//     while the body's own animation provides the short lift and flip.
//   anim.pain_test, self.a.flamepainTime, specialPain, helmetPop -- SP
//     systems with no zm caller.
//   animscripts\face::SayGenericDialogue -- no face tree.
//   the location-specific additive "hit" pose (T5's second animation) --
//     it is played with SetFlaggedAnimLimited onto an additive node chosen
//     from self.damageLocation.  CoDOL's shipped ai_zombie set has exactly
//     two arm-hit clips and no per-bone additive. Play the selected reaction
//     as a complete branch while the native pain state holds the actor.
//
// C1-vs-T5 CONFLICT, C1 WINS: T5's pain pool for animname "zombie" is
// level.scr_anim["zombie"]["pain*"], fed from clips CoDOL does not ship.
// The clips CoDOL DOES ship for a zombie reacting to a hit are
// %ai_zombie_shot_arm_left / %ai_zombie_shot_arm_right (standing).
// Build164's authenticated common_mp RawFile208 declares neither old
// walk_on_hands_shot clip. Crawlers keep taking damage but skip the optional
// flinch; no fabricated animation alias or standing pose is substituted.


#include maps\mp\gametypes\_zombiemode_utility;
#include maps\mp\animscripts\zombie_shared;

#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self setFlashBanged( false );
	if ( is_true( self.zarena_is_bugger ) )
	{
		/* The flyer has no flinch clip in any island tree; its reaction is the
		 * shipped glow flash only, owned by zarena_bugger::pain. Returning here
		 * also keeps the humanoid pain pool (ai_zombie_shot_arm_*) off a
		 * four-legged model. */
		self maps\mp\animscripts\zarena_bugger::pain();
		return;
	}
	if ( is_true( self.zarena_is_crab ) )
		return;

	if ( is_true( self.a.disablePain ) || !is_true( self.allowpain ) )
		return;

	// T5 :51.  A zombie marked by the previous hit dies on this one.
	if ( is_true( self.a.nextStandingHitDying ) )
		self.health = 1;

	// T5 :44, plus the rate limit T5 gets from anim.pain_test.
	now = getTime();
	shotgun = is_true( self.zm_shotgun_hit_pending );
	self.zm_shotgun_hit_pending = false;
	if ( shotgun && is_true( self.has_legs ) )
	{
		// The ordinary arm-flinch cooldown must not swallow a shotgun hit.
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

	// The shipped ai_zombie_idle_v1 lives beneath add_idle : additive, while
	// these reaction clips live beneath the separate body > scripted > zombie
	// branch.  A limited anim sets only the leaf weight; the zombie branch
	// remains inactive and the client displays a bind/T pose on every hit.
	// Complete the reaction's ancestor chain as the primary pain animation.
	self setFlaggedAnimKnobAll( "painanim", painAnim, %body, 1, 0.1, self.animplaybackrate );

	DoNoteTracksForTime( getAnimLength( painAnim ), "painanim" );

	self clearAnim( painAnim, 0.2 );
	self animmode( "normal" );
}

shotgun_knockdown()
{
	fall = %ai_zombie_thundergun_hit_flatonback;
	getup = %ai_zombie_thundergun_getup_a;
	// Each wait rounds up to a native frame; clear the deadline on return.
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

// T5 zombie_pain.gsc:90 getPainAnim, retargeted -- see the header.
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
