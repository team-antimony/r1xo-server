// Original build164 tree/clip names. Scheduling and reach are reconstruction.
#include maps\mp\gametypes\_zombiemode_utility;
#using_animtree( "zombie_dog" );

init()
{
	self.a = spawnStruct();
	self.a.pose = "stand";
	self.a.movement = "run";
	self.has_legs = true;
	self.animplaybackrate = 1;
	self.moveplaybackrate = 1;
	self.run_noncombatanim = %zombie_dog_run;
	self.meleeAttackDist = 64;
	self.pathEnemyFightDist = 64;
	self.stopAnimDistSq = 1024;
	self.safeToChangeScript = true;
	self setTalkToSpecies( "zombie_dog" );
}

pose( clip, flag, restart )
{
	if ( isDefined( self.zm_special_anim ) )
		self clearAnim( self.zm_special_anim, 0.1 );
	self.zm_special_anim = clip;
	if ( restart )
		self setFlaggedAnimKnobRestart( flag, clip, 1, 0.1, 1 );
	else
		self setAnimKnob( clip, 1, 0.1, self.moveplaybackrate );
}

stop()
{
	self endon( "killanimscript" );
	self animmode( "normal" );
	self.safeToChangeScript = true;
	self pose( %zombie_dog_idle, "", false );
	for ( ;; )
		wait 0.1;
}

move()
{
	self endon( "killanimscript" );
	self animmode( "normal" );
	self orientmode( "face motion" );
	self.safeToChangeScript = true;
	self pose( %zombie_dog_run, "", false );
	move_rate = self maps\mp\gametypes\_zombiemode_locomotion::playback_rate();
	self setAnimKnob( %zombie_dog_run, 1, 0.1, move_rate );
	for ( ;; )
	{
		wait 0.05;
		rate = self maps\mp\gametypes\_zombiemode_locomotion::playback_rate();
		if ( abs( rate - move_rate ) > 0.01 )
		{
			move_rate = rate;
			self setAnimKnob( %zombie_dog_run, 1, 0.1, move_rate );
		}
		// The run leaf is inside a loopsync group; bite/death are root leaves.
		// Checkpoint both clocks while chasing so a client with a stalled group
		// receives the actual running pose instead of sliding in its first frame.
		// Read the native clock: do not restart the clip or synthesize root motion.
		phase = self getAnimTime( %zombie_dog_run );
		self setAnimTime( %zombie_dog_run_knob, phase );
		self setAnimTime( %zombie_dog_run, phase );
	}
}

can_swing_at_enemy()
{
	return !is_true( level.gameEnded ) && isAlive( self ) && !is_true( self.trap_frozen ) &&
		!is_true( self.zm_smoke_suppressed ) && !is_true( self.zm_bookkeeping_death ) &&
		isDefined( self.enemy ) && isAlive( self.enemy );
}

land_melee_hit()
{
	if ( !isDefined( self.aiweapon ) || self.aiweapon == "" )
	{
		if ( !isDefined( self.melee_weapon_warned ) )
		{
			self.melee_weapon_warned = true;
			codolprintln( "CoDOL zm: a dog has no aiweapon; its melee notetrack cannot damage anyone" );
		}
		return undefined;
	}

	return self melee();
}

combat()
{
	self endon( "killanimscript" );
	self endon( "death" );
	for ( ;; )
	{
		if ( !self can_swing_at_enemy() )
		{
			wait 0.05;
			continue;
		}
		self orientmode( "face enemy" );
		self animmode( "zonly_physics" );
		self.safeToChangeScript = false;
		self pose( %zombie_dog_run_attack, "special_attack", true );
		landed = false;
		for ( ;; )
		{
			self waittill( "special_attack", note );
			if ( !isDefined( note ) || note == "end" || note == "finish" )
				break;
			// dog_melee is authored into the original bite clip.
			if ( note != "dog_melee" || landed )
				continue;
			if ( !self can_swing_at_enemy() )
				break;
			landed = isDefined( self land_melee_hit() );
			if ( landed )
			{
				if ( !isDefined( self.zm_special_attacks ) )
					self.zm_special_attacks = 0;
				self.zm_special_attacks++;
				self.zm_special_last_attack = getTime();
			}
		}
		self.safeToChangeScript = true;
		self animmode( "normal" );
		wait 0.05;
	}
}

death()
{
	self endon( "killanimscript" );
	self stopsounds();
	self pose( %zombie_dog_death_front, "special_death", true );
	wait( getAnimLength( %zombie_dog_death_front ) );
}

pain()
{
	self endon( "killanimscript" );
	self pose( %zombie_dog_pain_hit_front, "special_pain", true );
	wait( getAnimLength( %zombie_dog_pain_hit_front ) );
	self.safeToChangeScript = true;
}
