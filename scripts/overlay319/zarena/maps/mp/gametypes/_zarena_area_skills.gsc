// Local island tuning. All derived damage uses MOD_UNKNOWN and never
// feeds a second area effect or death explosion.

init()
{
	if ( getDvar( "mapname" ) != "za_island" || getDvar( "g_gametype" ) != "zarena" )
		return false;
	if ( isDefined( level.zarena_area_skills ) )
		return true;

	state = spawnStruct();
	state.tank3_id = 3;
	state.committing = false;
	state.stun_chance = 15;
	state.stun_seconds = 0.8;
	state.stun_cooldown = 2500;
	state.splash_radius = 112;
	state.splash_percent = 25;
	state.splash_cap = 30;
	state.splash_targets = 3;
	state.splash_cooldown = 250;
	state.death_radius = 160;
	state.death_damage = 45;
	state.death_targets = 4;
	state.death_cooldown = 1200;
	state.barrage_radius = 128;
	state.barrage_damage = 80;
	state.barrage_targets = 4;
	state.barrage_start = 144;
	state.barrage_step = 112;
	state.barrage_count = 4;
	state.barrage_interval = 0.35;
	state.grenade_interval = 20000;
	state.radius_sq = 180 * 180;
	state.max_damage = 8;
	state.interval_ms = 1000;
	state.max_targets = 4;
	level.zarena_area_skills = state;
	return true;
}

// Early or repeated startup calls are safe; proc_damage also registers lazily
// for the existing team aura tick. True means queued, not necessarily applied.
proc_damage( enemy, attacker, damage )
{
	if ( !init() || !isDefined( damage ) || damage <= 0 )
		return false;
	state = level.zarena_area_skills;
	if ( state.committing || !eligible( enemy, attacker, state ) )
		return false;
	if ( damage > state.max_damage )
		damage = state.max_damage;
	damage = int( damage );
	if ( damage <= 0 )
		return false;

	// Reserve before starting the thread. Multiple auras do not stack on one
	// actor, and each holder queues at most four actors per one-second window.
	now = getTime();
	if ( isDefined( enemy.zarena_area_next_proc_at ) && now < enemy.zarena_area_next_proc_at )
		return false;
	if ( !isDefined( attacker.zarena_area_budget_until ) || now >= attacker.zarena_area_budget_until )
	{
		attacker.zarena_area_budget_until = now + state.interval_ms;
		attacker.zarena_area_budget_used = 0;
	}
	if ( attacker.zarena_area_budget_used >= state.max_targets )
		return false;
	if ( !clear_path( enemy, attacker ) )
		return false;

	enemy.zarena_area_next_proc_at = now + state.interval_ms;
	attacker.zarena_area_budget_used++;
	attacker thread commit_proc( enemy, damage, level.zarena_current_wave, attacker.zarena_team_assist_life );
	return true;
}

primary_hit( enemy, damage, means )
{
	if ( !running() || damage <= 0 || means == "MOD_UNKNOWN" || level.zarena_area_skills.committing ||
	     !maps\mp\gametypes\_zarena_skills::active_player( self ) )
		return;
	state = level.zarena_area_skills;
	now = getTime();
	wave = level.zarena_current_wave;
	life = self.zarena_team_assist_life;
	if ( means == "MOD_RIFLE_BULLET" || means == "MOD_PISTOL_BULLET" )
	{
		if ( self maps\mp\gametypes\_zarena_skills::has( 301 ) && randomInt( 100 ) < state.stun_chance &&
		     ( !isDefined( enemy.zarena_stun_ready_at ) || now >= enemy.zarena_stun_ready_at ) &&
		     maps\mp\gametypes\_zarena_gambler::small_humanoid( enemy ) && !enemy getFlashBangedStrength() )
		{
			enemy.zarena_stun_ready_at = now + state.stun_cooldown;
			enemy thread apply_stun( self, wave, life, state.stun_seconds );
		}
		if ( self maps\mp\gametypes\_zarena_skills::has( 304 ) &&
		     ( !isDefined( self.zarena_splash_ready_at ) || now >= self.zarena_splash_ready_at ) )
		{
			self.zarena_splash_ready_at = now + state.splash_cooldown;
			splash = min( state.splash_cap, max( 1, int( damage * state.splash_percent / 100 ) ) );
			self thread pulse_next_frame( enemy.origin, enemy, state.splash_radius, splash, state.splash_targets, wave, life, 304 );
		}
	}
}

apply_stun( owner, wave, life, duration )
{
	self endon( "death" );
	wait( 0.05 );
	if ( !running() || level.zarena_current_wave != wave ||
	     !maps\mp\gametypes\_zarena_skills::active_player( owner ) ||
	     !isDefined( life ) || !isDefined( owner.zarena_team_assist_life ) ||
	     owner.zarena_team_assist_life != life ||
	     !maps\mp\gametypes\_zarena_gambler::live_enemy( self ) || self getFlashBangedStrength() )
		return;
	self setFlashBanged( true );
	owner maps\mp\gametypes\_zarena_skill_fx::proc( 301, self.origin );
	self clear_stun( duration );
}

clear_stun( duration )
{
	self endon( "death" );
	wait( duration );
	if ( maps\mp\gametypes\_zarena_gambler::live_enemy( self ) )
		self setFlashBanged( false );
}

on_kill( enemy )
{
	if ( !running() || level.zarena_area_skills.committing ||
	     !maps\mp\gametypes\_zarena_skills::active_player( self ) ||
	     !self maps\mp\gametypes\_zarena_skills::has( 306 ) ||
	     ( isDefined( enemy.zarena_last_derived_hit ) && enemy.zarena_last_derived_hit ) )
		return;
	now = getTime();
	if ( isDefined( self.zarena_death_blast_at ) && now < self.zarena_death_blast_at )
		return;
	state = level.zarena_area_skills;
	self.zarena_death_blast_at = now + state.death_cooldown;
	self thread pulse_next_frame( enemy.origin, enemy, state.death_radius, state.death_damage, state.death_targets,
	                             level.zarena_current_wave, self.zarena_team_assist_life, 306 );
}

running()
{
	return init() && !level.gameEnded && isDefined( level.zarena_wave_active ) && level.zarena_wave_active &&
	       isDefined( level.zarena_current_wave ) &&
	       ( !isDefined( level.zarena_transitioning ) || !level.zarena_transitioning );
}

pulse_next_frame( origin, excluded, radius, damage, limit, wave, life, skill )
{
	self endon( "disconnect" );
	wait( 0.05 );
	self pulse( origin, excluded, radius, damage, limit, wave, life, skill );
}

pulse( origin, excluded, radius, damage, limit, wave, life, skill )
{
	if ( !running() || !maps\mp\gametypes\_zarena_skills::active_player( self ) || !isDefined( life ) ||
	     !isDefined( self.zarena_team_assist_life ) || self.zarena_team_assist_life != life || wave != level.zarena_current_wave ||
	     !isDefined( level.zarena_enemies ) || level.zarena_area_skills.committing )
		return;
	level.zarena_area_skills.committing = true;
	hits = 0;
	foreach ( enemy in level.zarena_enemies )
	{
		if ( ( isDefined( excluded ) && excluded == enemy ) || !maps\mp\gametypes\_zarena_gambler::live_enemy( enemy ) ||
		     distanceSquared( origin, enemy.origin ) > radius * radius ||
		     !maps\mp\gametypes\_zarena_gambler::clear_path( origin, enemy, self ) )
			continue;
		enemy doDamage( damage, origin + ( 0, 0, 24 ), self, self, 0, "MOD_UNKNOWN", 0, "none" );
		hits++;
		if ( hits >= limit )
			break;
	}
	level.zarena_area_skills.committing = false;
	if ( isDefined( skill ) && ( hits > 0 || skill == 307 ) )
		self maps\mp\gametypes\_zarena_skill_fx::proc( skill, origin );
}

activate( id )
{
	if ( id != 307 || !running() || !self maps\mp\gametypes\_zarena_skills::has( id ) ||
	     !isDefined( self.zarena_team_assist_life ) )
		return false;
	angles = self getPlayerAngles();
	forward = anglesToForward( ( 0, angles[ 1 ], 0 ) );
	self thread barrage( self.origin, forward, level.zarena_current_wave, self.zarena_team_assist_life );
	return true;
}

barrage( origin, forward, wave, life )
{
	self endon( "disconnect" );
	state = level.zarena_area_skills;
	for ( strike = 0; strike < state.barrage_count; strike++ )
	{
		wait( state.barrage_interval );
		if ( !running() || wave != level.zarena_current_wave ||
		     !maps\mp\gametypes\_zarena_skills::active_player( self ) ||
		     !isDefined( life ) || !isDefined( self.zarena_team_assist_life ) || self.zarena_team_assist_life != life )
			return;
		point = origin + forward * ( state.barrage_start + strike * state.barrage_step );
		ground = bulletTrace( point + ( 0, 0, 96 ), point - ( 0, 0, 192 ), false, self );
		if ( ground[ "fraction" ] < 1 && ground[ "normal" ][ 2 ] > 0.5 &&
		     bulletTracePassed( origin + ( 0, 0, 44 ), ground[ "position" ] + ( 0, 0, 24 ), false, self ) )
			self pulse( ground[ "position" ], undefined, state.barrage_radius, state.barrage_damage, state.barrage_targets, wave, life, 307 );
	}
}

replenish_grenade()
{
	if ( !self maps\mp\gametypes\_zarena_skills::has( 303 ) || !running() )
		return;
	now = getTime();
	if ( !isDefined( self.zarena_rampage_grenade_at ) )
		self.zarena_rampage_grenade_at = now + level.zarena_area_skills.grenade_interval;
	if ( now < self.zarena_rampage_grenade_at )
		return;
	self.zarena_rampage_grenade_at = now + level.zarena_area_skills.grenade_interval;
	weapon = self getOffhandEquipment( 0 );
	if ( weapon == "none" || !self hasWeapon( weapon ) || weaponType( weapon ) != "grenade" )
		return;
	clip = self getWeaponAmmoClip( weapon );
	if ( clip < weaponClipSize( weapon ) )
	{
		self setWeaponAmmoClip( weapon, clip + 1 );
		self maps\mp\gametypes\_zarena_skill_fx::proc( 303, self.origin );
	}
}

// self is the attacker; wave is the wave number, life is its team spawn token.
commit_proc( enemy, damage, wave, life )
{
	self endon( "disconnect" );
	// Never enter native damage from inside another hit's callback stack.
	wait( 0.05 );
	state = level.zarena_area_skills;
	if ( state.committing || !eligible( enemy, self, state ) || level.zarena_current_wave != wave ||
	     !isDefined( life ) || !isDefined( self.zarena_team_assist_life ) ||
	     self.zarena_team_assist_life != life || !clear_path( enemy, self ) )
		return;

	before = enemy.health;
	origin = enemy.origin;
	// Keep a nonzero damage direction even when the two origins coincide.
	source = self.origin + ( 0, 0, 36 );
	if ( distanceSquared( source, origin ) < 1 )
		source = origin + ( 0, 0, 1 );
	// CODOL_Scr_DoDamage enters G_Damage and the actor callback synchronously.
	// ActorFinishDamage sets actorDamageFinishing before committing through
	// G_Damage, so that commit skips the actor callback. The match latch also
	// blocks new area procs from any nested damage or death callback.
	state.committing = true;
	enemy doDamage( damage, source, self, self, 0, "MOD_UNKNOWN", 0, "none" );
	state.committing = false;
	if ( isDefined( enemy ) && isDefined( enemy.health ) )
	{
		lost = before - max( 0, enemy.health );
		if ( lost > 0 )
		{
			self maps\mp\gametypes\_zarena_skill_fx::proc( 3, origin );
			level notify( "zarena_area_proc_effect", self, origin, lost );
		}
	}
}

// Both the queued and commit stages use the same match/entity eligibility.
eligible( enemy, attacker, state )
{
	return isDefined( level.gameEnded ) && !level.gameEnded &&
	       isDefined( level.zarena_wave_active ) && level.zarena_wave_active &&
	       isDefined( level.zarena_current_wave ) &&
	       ( !isDefined( level.zarena_transitioning ) || !level.zarena_transitioning ) &&
	       isDefined( enemy ) && isAI( enemy ) && isDefined( enemy.is_zombie ) && enemy.is_zombie &&
	       isDefined( enemy.targetname ) && ( enemy.targetname == "zarena_enemy" || enemy.targetname == "zarena_skill_special" ) &&
	       isAlive( enemy ) && isDefined( enemy.health ) && enemy.health > 0 &&
	       maps\mp\gametypes\_zarena_skills::active_player( attacker ) &&
	       attacker.sessionteam == "allies" && attacker.sessionstate == "playing" &&
	       ( !isDefined( attacker.zarena_spawn_in_progress ) || !attacker.zarena_spawn_in_progress ) &&
	       isDefined( attacker.zarena_team_assist_life ) &&
	       attacker maps\mp\gametypes\_zarena_skills::has( state.tank3_id ) &&
	       distanceSquared( attacker.origin, enemy.origin ) <= state.radius_sq;
}

clear_path( enemy, attacker )
{
	return bulletTracePassed( attacker.origin + ( 0, 0, 36 ), enemy.origin + ( 0, 0, 40 ), false, attacker );
}
