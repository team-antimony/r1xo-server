// coop dog animscript: animscripts/coop_dog_pain.gsc

//

// The Spec Ops dog (survival's dog_reg / dog_splode, IW5 maps\_so_survival_ai

// spawn_dogs; species "coop_dog", codol_actor_scripts.cpp).  Generated from

// this tree's zm hellhound set animscripts/zombie_dog_pain.gsc (category-clean: it names

// no multiplayer module), bound against C1's animtrees/dog.atr (common_mp) and

// common_dog.animlist (common_gametype_coop) instead of zombie_dog:

//   - module paths animscripts\zombie_dog_* -> animscripts\coop_dog_*;

//   - #using_animtree("dog"), setTalkToSpecies("dog");

//   - the hellhound vocals -> the German shepherd's anml_dog_* aliases

//     (common_gametype_coop / common_mp).

// The original file's notes follow.



// zm hellhound animscript: animscripts/zombie_dog_pain.gsc

//

// Ported from this tree's multiplayer dog animscript

// maps/mp/animscripts/dog_pain.gsc (itself adapted from the shipped T5

// maps\mp\animscripts\dog_pain.gsc, header kept below).  The zm hellhound

// (species "zombie_dog", codol_actor_scripts.cpp) runs the same native T5 dog

// state machine bound against C1's animtrees/zombie_dog.atr, and every state

// is selected by name through setanimstate(), so the bodies are the MP

// dog's.  Changed for zm, the same way T5 forks animscripts\dog_* into

// animscripts\coop_dog_*:

//   - module paths maps\mp\animscripts\dog_* -> ...\zombie_dog_*, so the zm

//     category compiles no multiplayer module (see _zombiemode.gsc);

//   - no maps\mp\_utility and no maps\mp\_dogs reference;

//   - nothing else changed.



/*

	maps/mp/animscripts/dog_pain.gsc



	Adapted from the shipped Black Ops (T5) script source:

		D:\CoD\COD-GSC-Source\T5-STEAM-GSC\maps\mp\animscripts\dog_pain.gsc



	Changed for CoDOL:

	  - #include maps\mp\animscripts\utility and the namespaced

	    maps\mp\animscripts\shared::DoNoteTracksForTime call now point at the

	    dog-local animscripts\coop_dog_shared module.

	  - nothing else changed.

*/



//#using_animtree ("dog");

#include animscripts\coop_dog_shared;



main()

{

	{}



	self endon("killanimscript");

	self SetAimAnimWeights( 0, 0 );



	if ( isdefined( self.enemy ) && isdefined( self.enemy.syncedMeleeTarget) && self.enemy.syncedMeleeTarget == self )

	{

		self unlink();

		self.enemy.syncedMeleeTarget = undefined;

	}



	speed = length( self getvelocity() );



	pain_anim = getAnimDirection( self t5DamageYaw() );



	// should only do this while running because the anim is supposed to while running

	if ( speed > level.dogRunPainSpeed )

	{

			pain_anim = "pain_run_" + pain_anim;

	}

	else

	{

			pain_anim = "pain_" + pain_anim;

	}



	self setanimstate( pain_anim );



	self animscripts\coop_dog_shared::DoNoteTracksForTime(0.2, "done");

}

