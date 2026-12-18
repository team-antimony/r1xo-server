// Original build164 tree/clip names. Scheduling and reach are reconstruction.
#using_animtree( "zombie_dog" );

precache_fire_breath()
{
	weapon = "zombie_fireball_salty";
	if ( getWeaponIndexFromName( weapon ) <= 0 )
		return;
	precacheItem( weapon );
	level.zarena_dog_breath_fx = loadFX( "zombie/island/fx_zi_saltydog_breath" );
	levels = getNotetrackTimes( %zombie_dog_fire_breath, "fire" );
	if ( levels.size > 0 )
		level.zarena_dog_breath_phase = levels[ 0 ];
}

try_fire_breath()
{
	if ( !isDefined( level.zarena_dog_breath_phase ) ||
	     ( isDefined( self.zarena_dog_next_breath ) && getTime() < self.zarena_dog_next_breath ) )
		return false;
	target = self.enemy;
	if ( !isDefined( target ) || !isPlayer( target ) || !self can_breathe_at( target ) )
		return false;
	clip = %zombie_dog_fire_breath;
	deadline = getTime() + int( getAnimLength( clip ) * 1000 );
	self.zarena_dog_next_breath = deadline + 3500;
	self orientmode( "face enemy" );
	self animmode( "zonly_physics" );
	self.safeToChangeScript = false;
	self pose( clip, "zarena_dog_breath", true );
	wait 0.05;
	while ( self getAnimTime( clip ) < level.zarena_dog_breath_phase && getTime() < deadline )
		wait 0.05;
	if ( self getAnimTime( clip ) >= level.zarena_dog_breath_phase && isDefined( target ) && self can_breathe_at( target ) )
	{
		tag = "j_head";
		if ( self codol_hasTag( "tag_breath_fx" ) )
			tag = "tag_breath_fx";
		start = self getTagOrigin( tag );
		end = target.origin + ( 0, 0, 40 );
		if ( self codol_zarenadogfireball( start, end ) && level.zarena_dog_breath_fx > 0 )
			level thread fire_breath_fx( self, target, tag, deadline );
	}
	remaining = deadline - getTime();
	if ( remaining > 0 )
		wait( remaining / 1000.0 );
	self.safeToChangeScript = true;
	self animmode( "normal" );
	return true;
}

fire_breath_fx( dog, target, tag, deadline )
{
	// Own the carrier on level so an interrupted actor animscript cannot
	// skip stop/delete. Like neck_spray, use a real model/tag for native FX.
	if ( !isDefined( dog ) || !isAlive( dog ) || !isDefined( target ) ||
	     getTime() >= deadline || level.gameEnded || !level.zarena_wave_active )
		return;
	wave = level.zarena_current_wave;
	fx = level.zarena_dog_breath_fx;
	carrier = spawn( "script_model", dog getTagOrigin( tag ) );
	if ( !isDefined( carrier ) )
		return;
	carrier.targetname = "zarena_dog_breath_fx";
	carrier setModel( "tag_origin" );
	carrier.zarena_breath_cancelled = false;
	carrier thread fire_breath_fx_cancel( dog, "death" );
	carrier thread fire_breath_fx_cancel( dog, "killanimscript" );
	carrier thread fire_breath_fx_cancel( level, "end_game" );
	carrier thread fire_breath_fx_cancel( level, "zarena_end_game" );
	// Allow the carrier model to reach the client before its tagged event.
	wait 0.05;
	playing = false;
	while ( isDefined( dog ) && isAlive( dog ) && isDefined( target ) &&
	        !carrier.zarena_breath_cancelled && getTime() < deadline &&
	        !level.gameEnded && level.zarena_wave_active && level.zarena_current_wave == wave )
	{
		if ( !dog codol_hasTag( tag ) )
			break;
		carrier.origin = dog getTagOrigin( tag );
		end = target.origin + ( 0, 0, 40 );
		// Preserve the aimed direction as the muzzle moves, without passing
		// a zero vector to vectorToAngles when the target meets the muzzle.
		carrier.angles = dog.angles;
		if ( distanceSquared( end, carrier.origin ) > 0 )
			carrier.angles = vectorToAngles( end - carrier.origin );
		if ( !playing )
		{
			playFxOnTag( fx, carrier, "tag_origin" );
			playing = true;
		}
		wait 0.05;
	}
	carrier notify( "zarena_breath_fx_done" );
	if ( playing )
	{
		stopFxOnTag( fx, carrier, "tag_origin" );
		wait 0.05;
	}
	carrier delete();
}

fire_breath_fx_cancel( owner, event )
{
	// These listeners only request cancellation; the level thread always
	// runs the paired cleanup, including when the actor is already gone.
	self endon( "zarena_breath_fx_done" );
	owner waittill( event );
	self.zarena_breath_cancelled = true;
}

can_breathe_at( target )
{
	if ( !self maps\mp\animscripts\zombie_combat::can_swing_at_enemy() ||
	     self.enemy != target || !isAlive( target ) || !self codol_hasTag( "j_head" ) )
		return false;
	dist = distanceSquared( self.origin, target.origin );
	return dist > 80 * 80 && dist <= 500 * 500 && bulletTracePassed( self getTagOrigin( "j_head" ), target.origin + ( 0, 0, 40 ), false, self );
}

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
		if ( self try_fire_breath() )
		{
			self orientmode( "face motion" );
			self pose( %zombie_dog_run, "", false );
			move_rate = self maps\mp\gametypes\_zombiemode_locomotion::playback_rate();
			self setAnimKnob( %zombie_dog_run, 1, 0.1, move_rate );
		}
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

combat()
{
	self endon( "killanimscript" );
	self endon( "death" );
	for ( ;; )
	{
		if ( !self maps\mp\animscripts\zombie_combat::can_swing_at_enemy() )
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
			if ( note != "dog_melee" || landed )
				continue;
			if ( !self maps\mp\animscripts\zombie_combat::can_swing_at_enemy() )
				break;
			landed = isDefined( self maps\mp\animscripts\zombie_combat::land_melee_hit() );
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
