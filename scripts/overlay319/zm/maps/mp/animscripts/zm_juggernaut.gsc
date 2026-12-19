#include maps\mp\gametypes\_zombiemode_utility;
#using_animtree( "generic_human" );

spawn_roar()
{
	self endon( "death" );
	self.zm_special_spawning = true;
	self playSound( "zmb_juggernaut_spawn" );
	self animscripted( "special_roar", self.origin, self.angles, %juggernaut_scream, "normal", %body, 1, 0.1 );
	wait( getAnimLength( %juggernaut_scream ) );
	if ( isAlive( self ) )
		self stopanimscripted();
	self.zm_special_spawning = false;
}

init()
{
	self.a = spawnStruct();
	self.a.pose = "stand";
	self.a.movement = "walk";
	self.has_legs = true;
	self.animplaybackrate = 1;
	// Match the forward-bent forearms and heavy steps in the Outpost footage.
	self.moveplaybackrate = 1.7;
	self.run_noncombatanim = %ai_heavy_cyborg_walk_v3;
	self.meleeAttackDist = 48;
	self.pathEnemyFightDist = self.meleeAttackDist;
	self.stopAnimDistSq = 1024;
	self.zm_roarer_emp_ready_at = getTime() + int( level.zm_roarer_emp_cooldown * 1000 );
	self.zm_roarer_emp_state = "cooldown";
	self.zm_roarer_stomp_ready_at = getTime();
	self.safeToChangeScript = true;
	self setTalkToSpecies( "zombie_juggernaut", "zombie_juggernaut_melee" );
}

stop()
{
	self endon( "killanimscript" );
	self.safeToChangeScript = true;
	self animmode( "normal" );
	self stopLoopSound();
	self setAnimKnobAll( %zombie_stationary_idle_v7, %body, 1, 0.15, 1 );
	for ( ;; )
	{
		self try_roar();
		wait 0.1;
	}
}

move()
{
	self endon( "killanimscript" );
	self.safeToChangeScript = true;
	self animmode( "normal" );
	self stopLoopSound();
	self orientmode( "face motion" );
	// Cyborg v3 keeps the elbows bent without the old gatling grip.
	// The walk_and_run_loops sync group supplies its continuous clock.
	update_time = 0.4;
	if ( isDefined( level.zombie_run_anim_update_time ) )
		update_time = level.zombie_run_anim_update_time;
	for ( ;; )
	{
		if ( self try_roar() )
			self orientmode( "face motion" );
		rate = self maps\mp\gametypes\_zombiemode_locomotion::playback_rate();
		self setAnimKnobAll( self.run_noncombatanim, %body, 1, 0.2, rate );
		wait( update_time );
	}
}

combat()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self setAnimKnobAll( %zombie_stationary_idle_v7, %body, 1, 0.15, 1 );
	for ( ;; )
	{
		self orientmode( "face enemy" );
		self animmode( "zonly_physics" );
		if ( !self try_roar() && self can_attack() && isDefined( self.enemy ) && isAlive( self.enemy ) &&
			distanceSquared( self.origin, self.enemy.origin ) <= 64 * 64 &&
			getTime() >= self.zm_roarer_stomp_ready_at )
		{
			self.safeToChangeScript = false;
			self stomp();
			self setAnimKnobAll( %zombie_stationary_idle_v7, %body, 1, 0.15, 1 );
		}
		self.safeToChangeScript = true;
		self animmode( "normal" );
		wait 0.1;
	}
}

// Roar at an acquired enemy from any distance, including during pursuit.
// The animscript lock keeps movement from interrupting the attack.
try_roar()
{
	if ( !self can_attack() || !isDefined( self.enemy ) || !isAlive( self.enemy ) ||
		getTime() < self.zm_roarer_emp_ready_at )
		return false;
	self.safeToChangeScript = false;
	self orientmode( "face enemy" );
	self animmode( "zonly_physics" );
	self roar_emp();
	self.safeToChangeScript = true;
	self animmode( "normal" );
	return true;
}

can_attack()
{
	return isAlive( self ) && !is_true( self.zm_special_spawning ) &&
		!is_true( self.trap_frozen ) && !is_true( self.zm_smoke_suppressed ) &&
		!is_true( self.zm_bookkeeping_death ) && !level.gameEnded;
}

stomp()
{
	// Authored recovery interval; the hit itself follows the shipped foot plant.
	self.zm_roarer_stomp_ready_at = getTime() + 3000;
	started = getTime();
	duration = getAnimLength( %ai_heavy_cyborg_attack_stomp );
	// The shipped clip plants its foot at 3.25s. Skip its armed lead-in,
	// but keep that real notetrack at the same elapsed time by adjusting rate.
	start_phase = 0.20;
	rate = ( 3.25 - start_phase * duration ) / 3.25;
	self setFlaggedAnimKnobAllRestart( "special_attack", %ai_heavy_cyborg_attack_stomp, %body, 1, 0.1, rate );
	self setAnimTime( %ai_heavy_cyborg_attack_stomp, start_phase );
	self thread unarmed_attack_end( %ai_heavy_cyborg_attack_stomp, 0.80 );
	landed = false;
	for ( ;; )
	{
		self waittill( "special_attack", note );
		if ( !isDefined( note ) || note == "end" || note == "finish" || note == "unarmed_end" )
		{
			// Keep the original recovery interval after hiding the armed tail.
			remaining = duration - ( getTime() - started ) / 1000.0;
			if ( remaining > 0 ) wait( remaining );
			return;
		}
		if ( note == "footstep_right_large" && !landed )
		{
			landed = true;
			if ( !self can_attack() || !isDefined( self.enemy ) || !isAlive( self.enemy ) )
				continue;
			self.zm_special_attacks++;
			self.zm_special_last_attack = getTime();
			self playSound( "zmb_juggernaut_step" );
			// Native melee owns reach, obstruction and the normal damage callback.
			self melee();
		}
	}
}

roar_emp()
{
	self.zm_roarer_emp_state = "windup";
	self.zm_roarer_emp_ready_at = getTime() + int( level.zm_roarer_emp_cooldown * 1000 );
	self playSound( "zmb_juggernaut_taunt" );
	// Only the middle of the shipped scream is unarmed. Stretch that
	// 0.20..0.55 window across the original full clip duration.
	self setFlaggedAnimKnobAllRestart( "special_attack", %juggernaut_scream, %body, 1, 0.1, 0.35 );
	self setAnimTime( %juggernaut_scream, 0.20 );
	self thread unarmed_attack_end( %juggernaut_scream, 0.55 );
	self thread maps\mp\gametypes\_zombiemode_roarer_emp::attack_fx();
	for ( ;; )
	{
		self waittill( "special_attack", note );
		// The cropped visual reaches its end after the original duration.
		if ( note == "end" || note == "finish" || note == "unarmed_end" )
		{
			self maps\mp\gametypes\_zombiemode_roarer_emp::release();
			break;
		}
		if ( !isDefined( note ) )
			break;
	}
	self.zm_roarer_emp_state = "cooldown";
}


// Crop only the obsolete armed bookends; the attack's live phase owns the
// handoff. Do not let a cancelled attack notify a later animscript.
unarmed_attack_end( clip, end_phase )
{
	self endon( "killanimscript" );
	self endon( "death" );
	level endon( "end_game" );
	while ( self getAnimTime( clip ) < end_phase )
		wait 0.05;
	self setAnimKnobAll( %zombie_stationary_idle_v7, %body, 1, 0.05, 1 );
	self notify( "special_attack", "unarmed_end" );
}

death()
{
	self endon( "killanimscript" );
	self stopsounds();
	self stopLoopSound();
	// Cut the outgoing pose so the 164 snapshot can publish the death reaction
	// without an unnamed blend group still fading out.
	self setFlaggedAnimKnobAllRestart( "special_death", %juggernaut_flash_react, %body, 1, 0, 1 );
	// Retain the actor until the delayed explosion has hidden the body.
	wait( max( getAnimLength( %juggernaut_flash_react ), level.zm_heavy_death_delay + 0.2 ) );
}

pain()
{
	self endon( "killanimscript" );
	self stopLoopSound();
	self setFlaggedAnimKnobAllRestart( "special_pain", %juggernaut_flash_react, %body, 1, 0.1, 1 );
	wait( getAnimLength( %juggernaut_flash_react ) );
	self.safeToChangeScript = true;
}
