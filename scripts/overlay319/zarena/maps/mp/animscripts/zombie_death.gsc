// zm zombie animscript: zombie_death.
//
// Ported from T5 animscripts\zombie_death.gsc:25 main (1,774 lines), the
// self.deathanim arm (:72-:110) -- the arm every zm zombie takes, because
// _zombiemode_spawner::set_zombie_run_cycle assigns self.deathanim on every
// spawn exactly as T5 does.
//
// CONTRACT WITH THE NATIVE PATH.  MEASURED,
// src/codol/player/codol_actor_lifecycle.cpp:668-678: once health reaches 0
// CODOL_ActorRunFrame switches to <animscript>_death with safeToChangeScript
// forced, and turns the actor into a corpse only when THIS THREAD HAS ENDED.
// So the death animation's length is the corpse delay, and returning early
// would snap the body away mid-fall.  T5 has the same contract and the same
// comment (:44).
//
// TAKEN, by T5 line:
//   :27  stopsounds
//   :34  self.deathFunction hook
//   :43  the self.a.nodeath early-out, with T5's own 0.1 s wait and its
//        reason (the actor must think once before it can be deleted)
//   :76  SetFlaggedAnimKnobAll of self.deathanim
//   :79  the "no start_ragdoll notetrack" ragdoll fallback timer
//   :88  DoNoteTracks with self.handle_death_notetracks
//   :104 the self.deathanimscript hook -- this is the hook the previous
//        pass listed as deferred; it is live now.
//
// NOT TAKEN, and why:
//   :62 ClearAnim( %scripted_look_straight ) -- facial animation; the zombie
//     heads are separate xmodels with no face tree.
//   T5 do_gib -- Build164's own modular models are handled before native
//     death in _zombiemode_hitfx. Replaying that work here would duplicate
//     fragments and lose the killing hit's location. The optional gib_func
//     remains available to other actor owners.
//   the non-deathanim arms (:112-:1774): explosive deaths, helmetPop, the
//     long-death set, the bullet-shield set.  Every one selects from a T5
//     anim table whose entries have no shipped xanim in a zm zone.
//   death_anim_short_circuit (:86) -- it calls stopanimscripted.
//
// C1-vs-T5 CONFLICT, C1 WINS: T5 passes %root as the knob-all root anim.
// MEASURED, CoDOL's generic_human.atr declares no root node; its single
// top-level node is body, which is also the only legal knob-all root on this
// server (docs/CODOL_SCRIPTED_ANIMATION_20260920.md section 4.2 refuses a
// root anim that has a parent).  %body is used.


#include maps\mp\gametypes\_zombiemode_utility;
#include maps\mp\animscripts\zombie_shared;

#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );

	self stopsounds();
	if ( is_true( self.zarena_is_bugger ) )
	{
		/* The flyer bursts: its own alias zmb_bugger_exp (a two-variant random
		 * of explosion samples) plus maps/za_island/fx_bug_explode. The old
		 * early hide() skipped both, so a killed bat used to just vanish. */
		self maps\mp\animscripts\zarena_bugger::death();
		return;
	}
	if ( is_true( self.zarena_is_crab ) )
	{
		self maps\mp\animscripts\zarena_crab::death();
		return;
	}

	// T5 :34.
	if ( isDefined( self.deathFunction ) )
	{
		successful_death = self [[ self.deathFunction ]]();

		if ( !isDefined( successful_death ) || successful_death )
			return;
	}

	// T5 :43, comment and timing preserved.
	if ( is_true( self.a.nodeath ) )
	{
		wait( 0.1 );
		return;
	}

	beheaded = isDefined( self.zm_severed ) && is_true( self.zm_severed[ "head" ] );
	if ( beheaded && is_true( self.has_legs ) )
	{
		deaths = headshot_deaths();
		self.deathanim = deaths[ randomInt( deaths.size ) ];
	}
	else if ( is_true( self.zm_shotgun_death ) && is_true( self.has_legs ) )
		// The clip lifts the body/legs while native death keeps the hit origin.
		self.deathanim = %ai_zombie_thundergun_hit_flatonback;

	if ( !isDefined( self.deathanim ) )
	{
		// set_zombie_run_cycle always assigns one; this is the one-frame-old
		// actor case.  Fall back to the stand death rather than vanishing.
		if ( is_true( self.has_legs ) )
			self.deathanim = %ai_zombie_death_v1;
		else
			self.deathanim = %ai_zombie_crawl_death_v1;
	}

	if ( isDefined( self.gib_func ) )
		self thread [[ self.gib_func ]]();

	if ( beheaded )
	{
		level thread neck_spray( self );
		if ( is_true( self.has_legs ) )
			self headshot_reaction();
	}

	self setFlaggedAnimKnobAll( "deathanim", self.deathanim, %body, 1, 0.05, 1 );

	// T5 :79.  A clip with no ragdoll notetrack gets one on a timer at 35% of
	// its length, so the body always ends up on the floor.
	if ( !animHasNotetrack( self.deathanim, "start_ragdoll" ) )
		self thread waitForRagdoll( getAnimLength( self.deathanim ) * 0.35 );

	self DoNoteTracks( "deathanim", self.handle_death_notetracks );

	// T5 :104.  The hook the previous pass deferred: a level script or
	// _zombiemode_spawner may run its own tail here (the round accounting
	// already runs off the "death" notify, so this is presentation only).
	if ( isDefined( self.deathanimscript ) )
		self [[ self.deathanimscript ]]();
}

// Both additional clips are shipped in common_gametype_zm (60/68 frames at
// 30 fps). Keep the four ordinary falls available for varied headshot deaths.
headshot_deaths()
{
	deaths = [];
	deaths[ 0 ] = %ai_zombie_death_v1;
	deaths[ 1 ] = %ai_zombie_death_v2;
	deaths[ 2 ] = %ch_dazed_a_death;
	deaths[ 3 ] = %ch_dazed_b_death;
	deaths[ 4 ] = %ch_dazed_c_death;
	deaths[ 5 ] = %ch_dazed_d_death;
	return deaths;
}

headshot_reaction()
{
	// BV1et41177A9 04:55-04:57: the headless body recoils and staggers
	// upright before falling. The ordinary death clips alone omit that beat.
	reactions = [];
	reactions[ 0 ] = %ai_zombie_shot_arm_left;
	reactions[ 1 ] = %ai_zombie_shot_arm_right;
	reaction = reactions[ randomInt( reactions.size ) ];
	self setFlaggedAnimKnobAll( "headshot_reaction", reaction, %body, 1, 0.05, 1 );
	self DoNoteTracksForTime( 1.0, "headshot_reaction" );
}

neck_spray( corpse )
{
	// The original blue effect emits along local +X. Give it an explicit
	// world-up axis on a tag_origin carrier; the actor neck's bolt orientation
	// must not turn the stream sideways. Follow the cut at the head-base bone.
	wait 0.05;
	if ( !isDefined( corpse ) )
		return;
	carrier = spawn( "script_model", corpse getTagOrigin( "j_head" ) );
	carrier setModel( "tag_origin" );
	carrier.angles = vectorToAngles( ( 0, 0, 1 ) );
	wait 0.05;
	playFxOnTag( level.zm_sever_fx, carrier, "tag_origin" );
	// The source loops for 1s; retain the carrier for its delayed particles.
	// Level ownership lets cleanup run even if the actor becomes a corpse.
	end_time = getTime() + 3000;
	while ( isDefined( corpse ) && getTime() < end_time )
	{
		carrier.origin = corpse getTagOrigin( "j_head" );
		wait 0.05;
	}
	stopFxOnTag( level.zm_sever_fx, carrier, "tag_origin" );
	carrier delete();
}

// T5 zombie_death.gsc waitForRagdoll.
waitForRagdoll( delay )
{
	self endon( "killanimscript" );

	wait( delay );

	if ( is_true( self.allow_ragdoll ) )
		self startRagdoll();
}
