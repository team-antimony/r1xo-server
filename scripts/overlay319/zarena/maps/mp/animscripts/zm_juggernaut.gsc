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
	self.zarena_heavy_idle = %zombie_stationary_idle_v7;
	self.zarena_heavy_armed = false;
	/* THE ISLAND'S OWN 胖子 CLIPS. The goliath bodies are authored against
	 * zom_heavy_cannon_idle / _walk_f / _fire / _melee_01 (the island zone's own
	 * animation pool). On the ordinary zombie gait the cannon swings out of the
	 * hand and the legs do not match the body, which is what "手上有了 但是动画
	 * 都不对" shows. zm_juggernaut_init runs before the wave code marks the
	 * entity, so the clip set is chosen on the first animscript entry instead of
	 * here -- see use_heavy_clips(). */
	self.meleeAttackDist = 48;
	self.pathEnemyFightDist = self.meleeAttackDist;
	self.stopAnimDistSq = 1024;
	self.zm_roarer_emp_ready_at = getTime() + int( level.zm_roarer_emp_cooldown * 1000 );
	self.zm_roarer_emp_state = "cooldown";
	self.zm_roarer_stomp_ready_at = getTime();
	self.safeToChangeScript = true;
	self setTalkToSpecies( "zombie_juggernaut", "zombie_juggernaut_melee" );
}

/* Switch the 胖子 onto the island's own goliath clips. Called from stop/move the
 * first time the animscript runs, because the entity is marked heavy AFTER the
 * actor spawns (spawn_enemy sets self.zarena_is_heavy after spawnActor).
 *
 * ONLY THE CANNON BODY GETS THE CANNON CLIPS. The melee 胖子 carries a beach
 * sign, not a crew-served cannon, and the zom_heavy_cannon_* set is authored
 * around the cannon's two-handed grip: on the sign carrier it bent him over the
 * prop and both arms went through the body ("路牌胖子动画还是有问题"). The sign
 * carrier keeps the ordinary humanoid set. */
use_heavy_clips()
{
	if ( self.zarena_heavy_armed )
		return;
	if ( !isDefined( self.zarena_is_heavy ) || !self.zarena_is_heavy )
		return;
	if ( !isDefined( self.zarena_heavy_kind ) || self.zarena_heavy_kind != "cannon" )
		return;
	self.zarena_heavy_armed = true;
	self.run_noncombatanim = %zom_heavy_cannon_walk_f;
	self.zarena_heavy_idle = %zom_heavy_cannon_idle;
	codolprintln( "CoDOL zarena heavy: goliath anim clips armed for " + self getEntityNumber() );
}

/* THE CANNON REPORT. _zarena_pve's heavy_cannon_shot only fires the projectile
 * and the FX; the arm has to swing too, which is the "有的时候拿炮攻击没有动画"
 * the player saw. It stamps self.zarena_heavy_fire_until; the locomotion loops
 * below play the authored zom_heavy_cannon_fire clip once per stamp. */
try_heavy_fire()
{
	if ( !isDefined( self.zarena_heavy_fire_until ) || getTime() >= self.zarena_heavy_fire_until )
		return false;
	if ( isDefined( self.zarena_heavy_fire_played ) &&
	     self.zarena_heavy_fire_played == self.zarena_heavy_fire_until )
		return false;
	self.zarena_heavy_fire_played = self.zarena_heavy_fire_until;
	self setFlaggedAnimKnobAllRestart( "zarena_heavy_fire", %zom_heavy_cannon_fire, %body, 1, 0.1, 1 );
	return true;
}

/* THE MELEE SWING. _zarena_pve's heavy_stomp only plays FX and damage, so the
 * beach-sign carrier swung nothing -- the "拿武器的动画还是有问题" report. The
 * stomp stamps zarena_heavy_melee_until; the loops below play the goliath's own
 * authored swing once per stamp, alternating the two variants. */
try_heavy_melee()
{
	if ( !isDefined( self.zarena_heavy_melee_until ) || getTime() >= self.zarena_heavy_melee_until )
		return false;
	if ( isDefined( self.zarena_heavy_melee_played ) &&
	     self.zarena_heavy_melee_played == self.zarena_heavy_melee_until )
		return false;
	self.zarena_heavy_melee_played = self.zarena_heavy_melee_until;
	if ( isDefined( self.zarena_heavy_melee_alt ) && self.zarena_heavy_melee_alt )
	{
		self.zarena_heavy_melee_alt = false;
		self setFlaggedAnimKnobAllRestart( "zarena_heavy_melee", %zom_heavy_cannon_melee_02, %body, 1, 0.1, 1 );
	}
	else
	{
		self.zarena_heavy_melee_alt = true;
		self setFlaggedAnimKnobAllRestart( "zarena_heavy_melee", %zom_heavy_cannon_melee_01, %body, 1, 0.1, 1 );
	}
	return true;
}

/* THE SELF-DETONATING PIRATE RUNS. The keggernaut body was moving on the
 * generic humanoid run cycles, which on the powder-keg pirate reads as a heavy
 * walk ("自爆海盗改为奔跑"). The island ships the authored clip for exactly this
 * creature -- evac_dm_suicide_cyborg_run_1, in the island animation pool next to
 * its charge-up -- so the carrier switches to it on the first animscript entry,
 * the same lazy way use_heavy_clips handles the 胖子. */
use_suicide_clips()
{
	if ( isDefined( self.zarena_suicide_armed ) && self.zarena_suicide_armed )
		return;
	if ( !isDefined( self.zarena_keggernaut ) || !self.zarena_keggernaut )
		return;
	self.zarena_suicide_armed = true;
	self.run_noncombatanim = %evac_dm_suicide_cyborg_run_1;
	codolprintln( "CoDOL zarena keggernaut: suicide run clip armed for " + self getEntityNumber() );
}

/* THE AIRBORNE ARC. _zarena_pve's heavy_stomp moves the actor along a parabola;
 * without an airborne clip the body kept the ground walk pose and the whole
 * action read as "walked up and slammed". The island's own tree carries
 * ai_zombie_jump_down_120 for the falling half of a zombie jump, so the loops
 * play it while the leap stamp is live. */
try_heavy_leap()
{
	if ( !isDefined( self.zarena_heavy_leap_until ) || getTime() >= self.zarena_heavy_leap_until )
		return false;
	if ( isDefined( self.zarena_heavy_leap_played ) &&
	     self.zarena_heavy_leap_played == self.zarena_heavy_leap_until )
		return false;
	self.zarena_heavy_leap_played = self.zarena_heavy_leap_until;
	self animmode( "zonly_physics" );
	self setFlaggedAnimKnobAllRestart( "zarena_heavy_leap", %ai_zombie_jump_down_120, %body, 1, 0.05, 1 );
	return true;
}

stop()
{
	self endon( "killanimscript" );
	self.safeToChangeScript = true;
	self animmode( "normal" );
	self stopLoopSound();
	self use_heavy_clips();
	self use_suicide_clips();
	self setAnimKnobAll( self.zarena_heavy_idle, %body, 1, 0.15, 1 );
	for ( ;; )
	{
		if ( self try_heavy_leap() )
		{
			wait( 0.9 );
			self animmode( "normal" );
			self setAnimKnobAll( self.zarena_heavy_idle, %body, 1, 0.15, 1 );
		}
		if ( self try_heavy_melee() )
		{
			wait( getAnimLength( %zom_heavy_cannon_melee_01 ) * 0.6 );
			self setAnimKnobAll( self.zarena_heavy_idle, %body, 1, 0.15, 1 );
		}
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
	self use_heavy_clips();
	self use_suicide_clips();
	// Cyborg v3 keeps the elbows bent without the old gatling grip.
	// The walk_and_run_loops sync group supplies its continuous clock.
	update_time = 0.4;
	if ( isDefined( level.zombie_run_anim_update_time ) )
		update_time = level.zombie_run_anim_update_time;
	for ( ;; )
	{
		if ( self try_heavy_leap() )
		{
			wait( 0.9 );
			self animmode( "normal" );
			self setAnimKnobAll( self.zarena_heavy_idle, %body, 1, 0.15, 1 );
		}
		if ( self try_heavy_fire() )
		{
			wait( getAnimLength( %zom_heavy_cannon_fire ) );
			self setAnimKnobAll( self.zarena_heavy_idle, %body, 1, 0.15, 1 );
		}
		if ( self try_heavy_melee() )
		{
			wait( getAnimLength( %zom_heavy_cannon_melee_01 ) * 0.6 );
			self setAnimKnobAll( self.zarena_heavy_idle, %body, 1, 0.15, 1 );
		}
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
	if ( is_true( self.zarena_keggernaut ) )
	{
		self powder_keg_combat();
		return;
	}
	self use_heavy_clips();
	self use_suicide_clips();
	self setAnimKnobAll( self.zarena_heavy_idle, %body, 1, 0.15, 1 );
	for ( ;; )
	{
		if ( self try_heavy_leap() )
		{
			wait( 0.9 );
			self animmode( "normal" );
			self setAnimKnobAll( self.zarena_heavy_idle, %body, 1, 0.15, 1 );
		}
		if ( self try_heavy_fire() )
		{
			wait( getAnimLength( %zom_heavy_cannon_fire ) );
			self setAnimKnobAll( self.zarena_heavy_idle, %body, 1, 0.15, 1 );
		}
		if ( self try_heavy_melee() )
		{
			wait( getAnimLength( %zom_heavy_cannon_melee_01 ) * 0.6 );
			self setAnimKnobAll( self.zarena_heavy_idle, %body, 1, 0.15, 1 );
		}
		self orientmode( "face enemy" );
		self animmode( "zonly_physics" );
		if ( !self try_roar() && self can_attack() && isDefined( self.enemy ) && isAlive( self.enemy ) &&
			distanceSquared( self.origin, self.enemy.origin ) <= 64 * 64 &&
			getTime() >= self.zm_roarer_stomp_ready_at )
		{
			self.safeToChangeScript = false;
			self stomp();
			self setAnimKnobAll( self.zarena_heavy_idle, %body, 1, 0.15, 1 );
		}
		self.safeToChangeScript = true;
		self animmode( "normal" );
		wait 0.1;
	}
}

powder_keg_combat()
{
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		if ( !self can_attack() || !isDefined( self.enemy ) || !isAlive( self.enemy ) ||
		     distanceSquared( self.origin, self.enemy.origin ) > 64 * 64 )
		{
			self.safeToChangeScript = true;
			wait 0.05;
			continue;
		}

		self.safeToChangeScript = false;
		self orientmode( "face enemy" );
		self animmode( "zonly_physics" );
		if ( soundExists( "zmb_keggernaut_fuse_lp" ) )
			self playLoopSound( "zmb_keggernaut_fuse_lp" );
		// The retail fuse and blast tuning have not been recovered.
		wait 1.25;
		self stopLoopSound();
		if ( !isDefined( self.zarena_keg_committed ) && self can_attack() && level.zarena_wave_active )
		{
			self.zarena_keg_committed = true;
			origin = self.origin + ( 0, 0, 16 );
			if ( level.zarena_keg_blast_fx > 0 )
				playFX( level.zarena_keg_blast_fx, origin );
			if ( soundExists( "zmb_keggernaut_exp" ) )
				playSoundAtPosition( "zmb_keggernaut_exp", origin );
			codolprintln( "CoDOL zarena PvE: powder keg detonated at " + origin );
			codol_radiusdamage( origin, 160, 100, 25, self, level.zarena_melee_weapon, "MOD_GRENADE_SPLASH" );
			if ( isAlive( self ) )
				self doDamage( self.health + 100, self.origin );
			return;
		}
		self.safeToChangeScript = true;
		self animmode( "normal" );
		wait 0.05;
	}
}

// Roar at an acquired enemy from any distance, including during pursuit.
// The animscript lock keeps movement from interrupting the attack.
try_roar()
{
	if ( is_true( self.zarena_no_emp_roar ) || is_true( self.zarena_keggernaut ) )
		return false;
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
			if ( !isDefined( self.zm_special_attacks ) )
				self.zm_special_attacks = 0;
			self.zm_special_attacks++;
			self.zm_special_last_attack = getTime();
			if ( soundExists( "zmb_juggernaut_step" ) )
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
	if ( soundExists( "zmb_juggernaut_taunt" ) )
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
	// The island Heavy and Keggernaut use the humanoid fall. Cannoneer
	// keeps its existing reaction/explosion timing.
	clip = %juggernaut_flash_react;
	if ( is_true( self.zarena_no_emp_roar ) || is_true( self.zarena_keggernaut ) )
		clip = %ch_dazed_c_death;
	self setFlaggedAnimKnobAllRestart( "special_death", clip, %body, 1, 0, 1 );
	wait( max( getAnimLength( clip ), level.zm_heavy_death_delay + 0.2 ) );
}

pain()
{
	self endon( "killanimscript" );
	self stopLoopSound();
	self setFlaggedAnimKnobAllRestart( "special_pain", %juggernaut_flash_react, %body, 1, 0.1, 1 );
	wait( getAnimLength( %juggernaut_flash_react ) );
	self.safeToChangeScript = true;
}
