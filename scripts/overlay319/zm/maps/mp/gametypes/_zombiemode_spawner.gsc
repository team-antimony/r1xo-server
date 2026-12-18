// zm spawner: the round's spawn budget, and the actors that consume it.
//
// Port of the BUDGET half of T5's maps\_zombiemode_spawner.gsc (5,030 lines)
// plus the spawn loop from maps\_zombiemode.gsc:3103 round_spawning().
//
// ============================== SCOPE ======================================
//
// 2026-09-20 UPDATE.  The first pass of this file left every animation path
// out, because this server registered no animation builtin and naming one in
// GSC is a COMPILE error that kills the match at map load.  Commit d4548385
// registered twenty of them and MEASURED that the %anim reference system and
// the notetrack producer were already complete
// (docs/CODOL_SCRIPTED_ANIMATION_20260920.md).  The deferred list below is
// now RESTORED:
//
//   zombie_setup_attack_properties  T5 :3899   -- live
//   the animscript handoff in zombie_think  T5 :415 -- live
//   set_zombie_run_cycle / set_run_speed / set_run_anim  T5 :3690 -- live
//   zombie_eye_glow / zombie_eye_glow_stop / delayed_zombie_eye_glow
//                                   T5 :3657   -- live, FX form, see below
//   zombie_death_animscript         T5 :3840   -- live
//   do_zombies_playvocals / play_ambient_zombie_vocals
//                                   T5 _zombiemode_audio -- live
//   make_crawler                    T5 :4416   -- live
//
// STILL OUT, with the reason, not as a silent gap:
// Build164 damage presentation now runs synchronously in _callbacksetup via
// _zombiemode_hitfx, using the shipped upper/lower body replacements. It does
// not depend on the asynchronous death hook or the notify's missing bone.
//   other maps\_zombiemode_ai_* variants (apes, monkeys, thieves,
//     napalm, quads, astro, sonic, faller) -- each is a species of its own.
//   Build164 mechanical hounds and base juggernauts are implemented in
//     _zombiemode_special with their own actor species and animscripts.
//
// MELEE IS NO LONGER A HOLE.  maps\mpnimscripts\zombie_combat.gsc plays
// T5's attack clips and lands the damage on their "fire" notetrack through
// the registered melee() method, which is T5's own mechanism.  The only
// thing this file owes it is self.aiweapon, resolved in init() below.
//
// TAKEN, by T5 function:
//   round_spawning              _zombiemode.gsc:3103  -- the whole budget:
//                               ai_calculate_health, the per-player multiplier,
//                               the >=10 exponential, max_zombie_func, the
//                               zombie_ai_limit gate, the spawn_delay pacing
//                               and the level.zombie_total decrement.
//   default_max_zombie_func     _zombiemode.gsc:3075  -- the round 1-6 ramp.
//   zombie_speed_up             _zombiemode.gsc:3294
//   round_spawn_failsafe        _zombiemode.gsc:4059  -- the stuck/fell-out-of
//                               -world killer.
//   zombie_spawn_init           _zombiemode_spawner.gsc:142
//   zombie_death_event          _zombiemode_spawner.gsc:3795
//   find_flesh                  _zombiemode_spawner.gsc:3922
//

#include maps\mp\gametypes\_zombiemode_utility;

#using_animtree ("generic_human");

// --------------------------------------------------------------------------
// Init.  T5 _zombiemode_spawner.gsc:9 init() reads the map's spawner
// entities; CoDOL's zm maps author zombie spawn points as script_structs with
// script_noteworthy "zombie_spawner" (51 of them on zm_zombie_training,
// docs/CODOL_ZOMBIES_STARTUP_20260915.md section 3.6) rather than as
// actor_zombie_* entities the engine would build spawners from.
// --------------------------------------------------------------------------

init()
{
	level.zombies = [];
	level.zombie_total = 0;
	level.total_zombies_killed = 0;
	level.zombie_ai_limit = 24;
	level.zombie_health = level.zombie_vars[ "zombie_health_start" ];
	level.zombie_move_speed = 1;

	flag_init( "spawn_zombies" );
	flag_set( "spawn_zombies" );
	flag_init( "begin_spawning" );
	flag_init( "end_round_wait" );

	level.zombie_melee_weapon = resolve_melee_weapon();
	level._effect[ "zombie_eye_glow" ] = loadfx( "maps/zombie/zm_eye_lensflare_blue" );
	level._effect[ "zombie_eye_glow_yellow" ] = loadfx( "maps/zombie/zm_eye_lensflare_yellow" );
	level._effect[ "zombie_eye_glow_orange" ] = loadfx( "maps/zombie/zm_eye_lensflare_orange" );
	level._effect[ "zombie_eye_glow_red" ] = loadfx( "maps/zombie/zm_eye_lensflare_red" );
	level.zm_eye_glow_rounds = zombie_eye_glow_round_thresholds();
	level.zm_eye_glow_near_radius = 200;
	level.zm_eye_glow_step_msec = 3000;
	maps\mp\gametypes\_zombiemode_hitfx::init();

	init_spawn_points();
	init_spawner();
	maps\mp\gametypes\_zombiemode_special::init();

	// Developer-only entrance-walk soak (scr_codol_pathtest); returns at once
	// on a production server.
	level thread maps\mp\gametypes\_zombiemode_pathtest::init();
}

// The aiweapon every zombie needs before melee() will do anything.
//
// MEASURED, docs/zone_assets/ALL_weapon.txt: "zombie_melee" ships in
// common_gametype_zm -- T5's own zombie claw WeaponDef name, carried into
// CoDOL unchanged.  "dog_bite_zm" (the three zm MAP zones) is the fallback
// because it is the only other melee-shaped WeaponDef a zm match mounts.
//
// Validated the same way _zombiemode_weapons::add_zombie_weapon and
// _zombiemode::resolveStartWeapon validate theirs: precache, then ask the
// engine whether the name actually resolved.
resolve_melee_weapon()
{
	candidates = [];
	candidates[ 0 ] = "zombie_melee";
	candidates[ 1 ] = "dog_bite_zm";

	for ( i = 0; i < candidates.size; i++ )
	{
		precacheItem( candidates[ i ] );
		if ( getWeaponIndexFromName( candidates[ i ] ) > 0 )
		{
			codolprintln( "CoDOL zm: zombie melee weapon " + candidates[ i ] );
			return candidates[ i ];
		}
	}

	codolprintln( "CoDOL zm: no zombie melee WeaponDef is present; zombies cannot damage anyone" );
	return undefined;
}

// T5 keys the spawn list off the active zone (maps\_zombiemode_zone_manager).
init_spawn_points()
{
	maps\mp\gametypes\_zombiemode_zone_manager::init();

	codolprintln( "CoDOL zm: spawn points found: " + level.enemy_spawns.size + " on " + getDvar( "mapname" ) );
}

// The template every zombie is duplicated from.  Same two-step the dogs
// killstreak uses (maps/mp/_dogs.gsc:650-706): prefer an authored actor
// spawner, otherwise build one from the aitype through the engine's own actor
// spawner path so that aitype/enemy_zombie_zm::spawner() still runs on it.
init_spawner()
{
	level.zombie_spawner = undefined;

	candidates = getEntArray( "zombie_spawner", "targetname" );
	for ( i = 0; i < candidates.size; i++ )
	{
		usable = candidates[ i ] isActorSpawner();
		if ( isDefined( usable ) && usable )
		{
			level.zombie_spawner = candidates[ i ];
			break;
		}
	}

	if ( !isDefined( level.zombie_spawner ) )
	{
		level.zombie_spawner = spawnActorSpawner( "actor_enemy_zombie_zm", ( 0, 0, 0 ) );

		if ( !isDefined( level.zombie_spawner ) )
		{
			// The native side has already printed a "CoDOL actor:" line naming
			// the cause.  The round loop reads this and stops asking.
			codolprintln( "CoDOL zm: spawnactorspawner produced no zombie spawner; no enemies this match" );
			level.no_zombies = true;
			return;
		}

		level.zombie_spawner.targetname = "zombie_spawner";
	}

	codolprintln( "CoDOL zm: zombie spawner ready" );
}

// --------------------------------------------------------------------------
// The budget.  T5 _zombiemode.gsc:3075 and :3103, unchanged arithmetic.
// --------------------------------------------------------------------------

default_max_zombie_func( max_num )
{
	max = max_num;

	if ( is_true( level.first_round ) )
		max = int( max_num * 0.25 );
	else if ( level.round_number < 3 )
		max = int( max_num * 0.3 );
	else if ( level.round_number < 4 )
		max = int( max_num * 0.5 );
	else if ( level.round_number < 5 )
		max = int( max_num * 0.7 );
	else if ( level.round_number < 6 )
		max = int( max_num * 0.9 );

	return max;
}

// T5 _zombiemode.gsc:4017.  Round 1 health, +zombie_health_increase per round
// to round 9, then compounding by zombie_health_increase_multiplier.
ai_calculate_health( round_number )
{
	level.zombie_health = level.zombie_vars[ "zombie_health_start" ];

	for ( i = 2; i <= round_number; i++ )
	{
		if ( i >= 10 )
			level.zombie_health += int( level.zombie_health * level.zombie_vars[ "zombie_health_increase_multiplier" ] );
		else
			level.zombie_health = int( level.zombie_health + level.zombie_vars[ "zombie_health_increase" ] );
	}
}

// T5 _zombiemode.gsc:3103 budget loop. Active regions come from the zone
// manager; build164 specials replace selected slots through _zombiemode_special.
round_spawning()
{
	level endon( "end_game" );
	level endon( "intermission" );
	level endon( "end_of_round" );
	level endon( "restart_round" );

	if ( is_true( level.intermission ) )
		return;

	ai_calculate_health( level.round_number );

	// The split-start Asylum map has no single hardcoded initial room.  The
	// player_volume may not have been polled yet when round one begins.
	for ( zone_wait = 0; zone_wait < 100 && level.enemy_spawns.size < 1; zone_wait++ )
	{
		maps\mp\gametypes\_zombiemode_zone_manager::refresh_spawners();
		if ( level.enemy_spawns.size > 0 )
			break;
		wait( 0.1 );
	}

	if ( is_true( level.no_zombies ) || level.enemy_spawns.size < 1 )
	{
		// A missing map binding is an aborted match, never a free cleared wave.
		maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "no_active_spawners" );
		return;
	}

	max = level.zombie_vars[ "zombie_max_ai" ];

	multiplier = level.round_number / 5;
	if ( multiplier < 1 )
		multiplier = 1;

	if ( level.round_number >= 10 )
		multiplier *= level.round_number * 0.15;

	player_num = maps\mp\gametypes\_zombiemode_join::participant_count();

	if ( player_num == 1 )
		max += int( ( 0.5 * level.zombie_vars[ "zombie_ai_per_player" ] ) * multiplier );
	else
		max += int( ( ( player_num - 1 ) * level.zombie_vars[ "zombie_ai_per_player" ] ) * multiplier );

	if ( !isDefined( level.max_zombie_func ) )
		level.max_zombie_func = ::default_max_zombie_func;

	level.zombie_total = [[ level.max_zombie_func ]]( max );
	level.zm_round_budget = level.zombie_total;
	level.zm_round_spawned = 0;
	if ( level.zm_round_budget <= 0 )
	{
		maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "empty_round_budget" );
		return;
	}
	level.zm_round_spawner_ready = true;
	spawn_failure_started = -1;

	codolprintln( "CoDOL zm: round " + level.round_number + " budget " + level.zombie_total +
		" zombies at " + level.zombie_health + " health" );

	old_spawn = undefined;

	while ( level.zombie_total > 0 )
	{
		while ( get_enemy_count() >= level.zombie_ai_limit )
		{
			// Waiting for a live enemy slot is not a failed spawn attempt.
			spawn_failure_started = -1;
			wait( 0.1 );
		}

		if ( !flag( "spawn_zombies" ) )
		{
			spawn_failure_started = -1;
			flag_wait( "spawn_zombies" );
			spawn_failure_started = -1;
		}
		if ( is_true( level.no_zombies ) || level.enemy_spawns.size < 1 )
		{
			maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "active_spawners_lost" );
			return;
		}

		spawn_point = level.enemy_spawns[ randomInt( level.enemy_spawns.size ) ];

		// T5's "don't use the same window twice in a row" reroll.
		if ( isDefined( old_spawn ) && spawn_point == old_spawn )
			spawn_point = level.enemy_spawns[ randomInt( level.enemy_spawns.size ) ];
		old_spawn = spawn_point;

		kind = maps\mp\gametypes\_zombiemode_special::round_kind( level.round_number, level.zm_round_spawned );
		if ( kind == "zombie" )
			ai = spawn_zombie( spawn_point );
		else
		{
			ai = maps\mp\gametypes\_zombiemode_special::spawn_special( kind );
			if ( !isDefined( ai ) )
				ai = spawn_zombie( spawn_point );
		}
		if ( isDefined( ai ) )
		{
			level.zombie_total--;
			level.zm_round_spawned++;
			spawn_failure_started = -1;
			ai thread round_spawn_failsafe();
			// One line per round, not per zombie: enough to prove the chain
			// reached a live actor and where it was put.
			if ( !isDefined( level.zm_spawn_reported ) || level.zm_spawn_reported != level.round_number )
			{
				level.zm_spawn_reported = level.round_number;
				codolprintln( "CoDOL zm: round " + level.round_number + " first zombie spawned at " +
					ai.origin + " (ent " + ai getEntityNumber() + ", " + ai.health + " hp)" );
			}
		}
		else if ( !isDefined( level.zm_spawn_fail_reported ) || level.zm_spawn_fail_reported != level.round_number )
		{
			level.zm_spawn_fail_reported = level.round_number;
			codolprintln( "CoDOL zm: round " + level.round_number + " spawn attempt FAILED: " +
				level.zm_spawn_fail_reason );
		}
		if ( !isDefined( ai ) && spawn_failure_started < 0 )
			spawn_failure_started = getTime();
		if ( !isDefined( ai ) && getTime() - spawn_failure_started >= 30000 )
		{
			maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "spawn_failed_for_30_seconds" );
			return;
		}

		wait( level.zombie_vars[ "zombie_spawn_delay" ] );
		wait_network_frame();
	}
	level.zm_round_spawner_finished = true;
}

// --------------------------------------------------------------------------
// The actor.  T5 _zombiemode_spawner.gsc:142 zombie_spawn_init, data half.
// --------------------------------------------------------------------------

spawn_zombie( spawn_point )
{
	if ( !maps\mp\gametypes\_zombiemode_zone_manager::spawner_entrance_available( spawn_point ) )
	{
		level.zm_spawn_fail_reason = "spawn point targets a locked entrance";
		return undefined;
	}
	level.zm_spawn_fail_reason = "unknown";

	if ( !isDefined( level.zombie_spawner ) )
	{
		level.zm_spawn_fail_reason = "no zombie spawner (init_spawner produced none)";
		return undefined;
	}

	ai = level.zombie_spawner spawnActor();
	if ( !isDefined( ai ) )
	{
		// The native actor layer prints its own "CoDOL actor:" stage warning.
		level.zm_spawn_fail_reason = "spawnactor returned nothing (actor budget, aitype or animscripts)";
		return undefined;
	}

	ai hide();
	origin = spawn_point.origin;
	angles = spawn_point.angles;
	if ( !isDefined( angles ) )
		angles = ( 0, randomInt( 360 ), 0 );

	ai forceTeleport( origin, angles );

	ai.targetname = "zombie";
	ai.animname = "zombie";
	// T5 spawns the zombie from a spawner entity and the AI inherits its
	// .target; here the spawner is a struct, so the AI keeps the struct and
	// pick_entrance_node reads the target from it (T5 zombie_think :461).
	ai.zm_spawn_point = spawn_point;
	ai.is_zombie = true;
	// Freeze this actor's round-selected color before its emergence thread.
	ai.zm_eye_glow_spawn_round = level.round_number;
	ai.zm_eye_glow_color = zombie_eye_glow_color_for_round( ai.zm_eye_glow_spawn_round, level.zm_eye_glow_rounds );
	ai.zm_eye_glow_birth_color = ai.zm_eye_glow_color;

	ai.maxhealth = level.zombie_health;
	ai.health = level.zombie_health;

	// T5 :142.  The fields that exist as native class fields here; the rest of
	// T5's list addresses the animscript state machine and is left out.
	ai.ignoreSuppression = true;
	ai.suppressionThreshold = 1;
	ai.noDodgeMove = true;
	ai.disableArrivals = true;
	ai.disableExits = true;
	ai.grenadeawareness = 0;
	ai.badplaceawareness = 0;
	ai.dropweapon = false;
	ai.allowdeath = true;

	// Melee.  Without a real aiweapon the melee() method raises a script
	// error instead of damaging anyone -- see zombie_combat.gsc.
	if ( isDefined( level.zombie_melee_weapon ) )
		ai.aiweapon = level.zombie_melee_weapon;

	// T5 :159-:160.  A freshly spawned zombie ignores every sentient until it
	// has walked to its entrance and torn the boards; zombie_think hands it
	// zombie_setup_attack_properties (ignoreall = false) only then, exactly
	// where T5 zombie_goto_entrance :620 does.  Calling that at spawn, as
	// this file did until 2026-09-21, let the native chase override the
	// entrance goal with the player's position on the very next frame
	// (docs/CODOL_ZOMBIE_ROUTE_20260921.md).
	ai.ignoreall = true;
	ai maps\mp\gametypes\_zombiemode_locomotion::init();
	ai.ignoreme = true;

	// T5 :3690 set_zombie_run_cycle picks BOTH halves: the animation and, via
	// set_run_speed, the walk/run/sprint bucket.  The scalar half -- how fast
	// the actor actually travels -- is apply_move_speed_scale(), which derives
	// it from the bucket the cycle chose rather than from the raw round speed,
	// so the clip and the translation agree.
	ai set_zombie_run_cycle();
	ai apply_move_speed_scale();
	ai.needs_run_update = false;

	// T5 :3840.  zombie_death.gsc runs this before the death clip, so the eye
	// glow stops and the death vocal plays as the actor goes down.
	ai.deathanimscript = ::zombie_death_animscript;

	// Publish the first emergence pose before showing the model.  A zero
	// blend prevents a frame of standing idle above the ground.  Scripted
	// animation holds the native mover until zombie_think releases it.
	ai.zm_spawn_anim = zombie_spawn_anim();
	ai.zm_spawning = true;
	ai animscripted( "zombie_spawn_anim", origin, angles, ai.zm_spawn_anim, "normal", %body, 1, 0 );
	ai show();

	level.zombies[ level.zombies.size ] = ai;

	ai play_sound_on_ent( "zombie_spawn" );
	ai thread play_ambient_zombie_vocals();

	level thread zombie_death_event( ai );
	ai thread zombie_think();
	ai thread zombie_damage_watch();
	ai codol_setDamageCallback( ::zombie_hit_feedback );

	return ai;
}

zombie_spawn_anim()
{
	// All three non-looping clips ship in common_gametype_zm and the
	// client's common_zombie animlist (72, 79 and 91 frames at 30 fps).
	anims = [];
	anims[ 0 ] = %ai_zombie_traverse_ground_v2_walk;
	anims[ 1 ] = %ai_zombie_traverse_ground_v2_walk_altA;
	anims[ 2 ] = %ai_zombie_traverse_ground_v2_walk_altB;
	return anims[ randomInt( anims.size ) ];
}

// T5 _zombiemode_spawner.gsc:3899 zombie_setup_attack_properties, restored.
// T5's own comment: "this is where zombies go into attack mode, and need
// different attributes set up".
//
// NOT TAKEN from it: PushPlayer( true ) -- T5 itself has the call commented
// out -- and self.maxsightdistsqrd, which is not a field this server's actor
// class declares (Scr_AddClassField, codol_actor_lifecycle.cpp:190-199).
zombie_setup_attack_properties()
{
	self maps\mp\gametypes\_zombiemode_locomotion::enable_hunt();

	self.pathEnemyFightDist = 64;
	self.meleeAttackDist = 64;

	self.disableArrivals = true;
	self.disableExits = true;
}

// T5 :3690 set_zombie_run_cycle.
set_zombie_run_cycle( new_move_speed )
{
	if ( isDefined( self.zm_special_kind ) )
		return;
	// Leg loss owns locomotion even after enrage or an explicit speed buff.
	// A round refresh must not roll a surviving enraged zombie back to walk.
	if ( !is_true( self.has_legs ) )
		new_move_speed = "walk";
	else if ( !isDefined( new_move_speed ) && is_true( self.zm_enraged ) )
		new_move_speed = "sprint";
	if ( isDefined( new_move_speed ) )
		self.zombie_move_speed = new_move_speed;
	else
	{
		self set_run_speed();
		self.zombie_move_speed_original = self.zombie_move_speed;
	}

	self.needs_run_update = true;

	// T5 :3706.  self.deathanim is what zombie_death.gsc plays.
	if ( is_true( self.has_legs ) )
		deaths = level._zombie_deaths[ self.animname ];
	else
		deaths = level._zombie_crawl_deaths[ self.animname ];

	if ( isDefined( deaths ) && deaths.size > 0 )
		self.deathanim = deaths[ randomInt( deaths.size ) ];

	if ( !is_true( self.has_legs ) )
	{
		self set_run_anim( "crawl" + randomIntRange( 1, 7 ) );
		self.crawl_anim = self.run_noncombatanim;
		return;
	}

	switch ( self.zombie_move_speed )
	{
	case "walk":
		// BV1et41177A9 05:53-05:55: one low-arm, forward-leaning walk.
		self set_run_anim( "walk1" );
		break;
	case "run":
		self set_run_anim( "run" + randomIntRange( 1, 8 ) );
		break;
	case "sprint":
		self set_run_anim( "sprint" + randomIntRange( 1, 5 ) );
		break;
	}
}

// T5 maps\_utility.gsc:7551 set_run_anim, minus the assertEx trio and the
// weapon-relative alwaysRunForward flag (no zm actor carries a weapon pose).
set_run_anim( anime )
{
	if ( !isDefined( self.animname ) )
		return;

	animRef = level.scr_anim[ self.animname ][ anime ];
	if ( !isDefined( animRef ) )
		return;

	self.a.combatrunanim = animRef;
	self.run_combatanim = animRef;
	self.run_noncombatanim = animRef;
	self.walk_combatanim = animRef;
	self.walk_noncombatanim = animRef;
}

// T5 :3671 set_run_speed.  level.zombie_move_speed is the round's 0..100 dial
// that round_think raises; this buckets it into the three cycles.
set_run_speed()
{
	rand = randomIntRange( level.zombie_move_speed, level.zombie_move_speed + 35 );

	if ( rand <= 35 )
		self.zombie_move_speed = "walk";
	else if ( rand <= 70 )
		self.zombie_move_speed = "run";
	else
		self.zombie_move_speed = "sprint";
}

// The translation that matches the cycle the actor is playing.  T5 gets this
// for free because its AI moves at the animation's own root-motion speed;
// this server's mover is scalar, so the bucket picks the scalar.
// MEASURED (qconsole.log, 6 per spawn wave): `ai setMoveSpeedScale(...)` threw
// "only valid on players; called on entity N ... classname
// actor_enemy_zombie_zm".  setmovespeedscale IS registered
// (src/scr_vm_main.c:867) but its handler calls GetPlayerEntity first and
// writes client->sess.moveSpeedScaleMultiplier, so it rejects any entity
// without a client.  There is no actor speed-scale builtin on this server.
//
// The lever that DOES move an actor here is the animation playback rate:
// actor translation is pure root motion (CODOL_ActorAdvanceGoalAnimation ->
// XAnimCalcDelta, no speed multiplier anywhere in the actor sources), and
// `animplaybackrate` is a registered actor class field
// (src/codol/player/codol_actor_lifecycle.cpp:194).  The zm tree already
// drives the move cycle off self.moveplaybackrate
// (zm/maps/mp/animscripts/zombie_move.gsc:105,:122), so scaling that is the
// faithful equivalent of T5's call.
//
// 0.9 is the original "run" scalar and the centre of the
// per-zombie jitter zombie_init.gsc:137 assigns, so it is the normalisation
// point. Movement uses 1.5x pace; move_speed_scale halves the original sprint
// scalar for BOTH natural and hit-enraged sprinters, without stacking cuts.
// Always derive from the base rate so reapplying it cannot compound.
apply_move_speed_scale( scale )
{
	if ( !isDefined( scale ) )
	{
		if ( !is_true( self.has_legs ) )
			scale = 0.35;
		else
			scale = move_speed_scale();
	}

	base = 1;
	if ( isDefined( self.animplaybackrate ) )
		base = self.animplaybackrate;

	self.moveplaybackrate = base * ( scale / 0.9 ) * 1.5;
	// Preserve slow-walk speed after replacing the back-leaning v1_t5 clip.
	// Calibrated by full-cycle movement against the old 48.90 u/s pace.
	if ( isDefined( self.zombie_move_speed ) && self.zombie_move_speed == "walk" &&
		isDefined( self.run_noncombatanim ) && self.run_noncombatanim == level.scr_anim[ "zombie" ][ "walk1" ] )
		self.moveplaybackrate *= 0.965;
	// Match the new walking clip to run1's low-end jog root speed. Measured
	// full cycles at rate 1.05: run1 67.71 u/s, run7 40.23 u/s.
	if ( isDefined( self.zombie_move_speed ) && self.zombie_move_speed == "run" &&
		isDefined( self.run_noncombatanim ) && self.run_noncombatanim == level.scr_anim[ "zombie" ][ "run7" ] )
		self.moveplaybackrate *= 1.68;
}

move_speed_scale()
{
	if ( !isDefined( self.zombie_move_speed ) )
		return 0.5;

	switch ( self.zombie_move_speed )
	{
	case "walk":
		return 0.845;
	case "sprint":
		return 0.7;
	case "run":
		return 0.63;
	}

	return 0.5;
}

// Explicit temporary round policy, not recovered retail thresholds.
// User-selected on 2026-10-27; ordinary and hero share this policy.
zombie_eye_glow_round_thresholds()
{
	thresholds = [];
	thresholds[ "yellow" ] = 5;
	thresholds[ "orange" ] = 9;
	thresholds[ "red" ] = 12;
	return thresholds;
}

zombie_eye_glow_color_for_round( round_number, thresholds )
{
	if ( !isDefined( round_number ) || round_number < 1 ||
		!isDefined( thresholds ) ||
		!isDefined( thresholds[ "yellow" ] ) ||
		!isDefined( thresholds[ "orange" ] ) ||
		!isDefined( thresholds[ "red" ] ) )
		return "blue";
	if ( thresholds[ "yellow" ] < 2 ||
		thresholds[ "orange" ] <= thresholds[ "yellow" ] ||
		thresholds[ "red" ] <= thresholds[ "orange" ] )
		return "blue";
	if ( round_number >= thresholds[ "red" ] )
		return "red";
	if ( round_number >= thresholds[ "orange" ] )
		return "orange";
	if ( round_number >= thresholds[ "yellow" ] )
		return "yellow";
	return "blue";
}

zombie_eye_glow_color_index( color )
{
	if ( color == "red" ) return 3;
	if ( color == "orange" ) return 2;
	if ( color == "yellow" ) return 1;
	return 0;
}

zombie_eye_glow_color_at_index( index )
{
	if ( index >= 3 ) return "red";
	if ( index == 2 ) return "orange";
	if ( index == 1 ) return "yellow";
	return "blue";
}

zombie_eye_glow_proximity_allowed()
{
	return self.health > 0 && !isDefined( self.zm_special_kind ) &&
		!is_true( self.zm_spawning ) &&
		!( isDefined( self.zm_severed ) && is_true( self.zm_severed[ "head" ] ) );
}

zombie_eye_glow_player_near()
{
	player = closest_valid_player( self.origin );
	return isDefined( player ) && distanceSquared( self.origin, player.origin ) <=
		level.zm_eye_glow_near_radius * level.zm_eye_glow_near_radius;
}

// User-selected proximity rule: a continuous near/far interval changes one
// stage every three seconds. Target identity does not reset the interval.
zombie_eye_glow_proximity_update( near, now )
{
	if ( !self zombie_eye_glow_proximity_allowed() || !isDefined( self.zm_eye_glow_birth_color ) )
	{
		self.zm_eye_glow_proximity_near = undefined;
		self.zm_eye_glow_proximity_since = undefined;
		return false;
	}
	if ( !isDefined( self.zm_eye_glow_proximity_near ) || self.zm_eye_glow_proximity_near != near ||
		!isDefined( self.zm_eye_glow_proximity_since ) || now < self.zm_eye_glow_proximity_since )
	{
		self.zm_eye_glow_proximity_near = near;
		self.zm_eye_glow_proximity_since = now;
		return false;
	}
	if ( now - self.zm_eye_glow_proximity_since < level.zm_eye_glow_step_msec )
		return false;
	self.zm_eye_glow_proximity_since = now;
	current = zombie_eye_glow_color_index( self.zm_eye_glow_color );
	birth = zombie_eye_glow_color_index( self.zm_eye_glow_birth_color );
	next = current;
	if ( near && next < 3 ) next++;
	if ( !near && next > birth ) next--;
	if ( next < birth ) next = birth;
	if ( next == current ) return false;
	self.zm_eye_glow_color = zombie_eye_glow_color_at_index( next );
	if ( is_true( self.eye_glow_on ) ) self zombie_eye_glow();
	return true;
}

zombie_eye_glow_proximity_watch()
{
	self endon( "death" );
	self endon( "zombie_delete" );
	level endon( "end_game" );
	if ( is_true( self.zm_eye_glow_proximity_started ) ) return;
	self.zm_eye_glow_proximity_started = true;
	for ( ;; )
	{
		if ( !self zombie_eye_glow_proximity_allowed() ) return;
		self zombie_eye_glow_proximity_update( self zombie_eye_glow_player_near(), getTime() );
		wait( 0.1 );
	}
}

zombie_eye_glow_effect()
{
	if ( isDefined( self.zm_eye_glow_color ) )
	{
		if ( self.zm_eye_glow_color == "red" )
			return level._effect[ "zombie_eye_glow_red" ];
		if ( self.zm_eye_glow_color == "orange" )
			return level._effect[ "zombie_eye_glow_orange" ];
		if ( self.zm_eye_glow_color == "yellow" )
			return level._effect[ "zombie_eye_glow_yellow" ];
	}
	return level._effect[ "zombie_eye_glow" ];
}

// Authenticated common_gametype_zm asset 58 contains eight looping elements
// for BOTH eyes, with X offsets -0.15/-2.85. Mount once on the left eye.
// Each paired color uses the same left-eye frame. Current color starts from
// the birth round and follows proximity, never damage counts. Retail rules
// remain unresolved; the round/proximity policy is explicitly user-selected.
zombie_eye_glow()
{
	self endon( "death" );

	if ( is_true( self.no_eye_glow ) || self.health <= 0 || isDefined( self.zm_special_kind ) )
		return;

	if ( !isDefined( level._effect[ "zombie_eye_glow" ] ) )
		return;

	if ( isDefined( self.zm_severed ) && is_true( self.zm_severed[ "head" ] ) )
		return;
	effect = self zombie_eye_glow_effect();
	if ( !isDefined( effect ) )
		return;
	if ( is_true( self.eye_glow_on ) )
	{
		if ( isDefined( self.zm_eye_glow_effect ) && self.zm_eye_glow_effect == effect )
			return;
		self zombie_eye_glow_stop();
	}
	tags = [];
	tags[ 0 ] = "j_eyeball_le";
	self.zm_eye_glow_tags = [];
	for ( i = 0; i < tags.size; i++ )
	{
		if ( !( self codol_hasTag( tags[ i ] ) ) )
			continue;
		playFxOnTag( effect, self, tags[ i ] );
		self.zm_eye_glow_tags[ self.zm_eye_glow_tags.size ] = tags[ i ];
	}
	self.eye_glow_on = self.zm_eye_glow_tags.size > 0;
	if ( self.eye_glow_on )
		self.zm_eye_glow_effect = effect;
}

zombie_eye_glow_stop()
{
	if ( !is_true( self.eye_glow_on ) )
		return;

	// Dismemberment may already have removed the head from this DObj.
	// Do not address a missing bone or leave the eye effect running.
	effect = self.zm_eye_glow_effect;
	if ( !isDefined( effect ) )
		effect = level._effect[ "zombie_eye_glow" ];
	if ( isDefined( self.zm_eye_glow_tags ) )
	{
		for ( i = 0; i < self.zm_eye_glow_tags.size; i++ )
		{
			tag = self.zm_eye_glow_tags[ i ];
			if ( self codol_hasTag( tag ) )
				stopFxOnTag( effect, self, tag );
		}
	}
	self.zm_eye_glow_tags = [];
	self.eye_glow_on = false;
	self.zm_eye_glow_effect = undefined;
}

// T5 _zombiemode_ai_ape.gsc:236 uses this for a zombie that rises out of the
// ground: the eyes would otherwise float above the floor before the rise
// animation starts.
delayed_zombie_eye_glow( delay )
{
	self endon( "death" );

	if ( !isDefined( delay ) )
		delay = 1;

	wait( delay );

	self zombie_eye_glow();
}

// T5 maps\_zombiemode_audio.gsc do_zombies_playvocals, reduced to the alias
// lookup _zombiemode_utility already provides.  T5 keys its vocals off
// self.animname and a per-map alias prefix; CoDOL ships one zombie voice set
// (zmb_zombie_*, docs/zone_assets/ALL_sound.txt), so the ref is the state.
do_zombies_playvocals( state )
{
	if ( !isDefined( state ) )
		return;

	self play_sound_on_ent( "zombie_" + state );
}

// T5 :3620 play_ambient_zombie_vocals.
play_ambient_zombie_vocals()
{
	self endon( "death" );

	for ( ;; )
	{
		wait( randomFloatRange( 3, 8 ) );

		if ( is_true( self.has_legs ) )
			self play_sound_on_ent( "zombie_ambient" );
		else
			self play_sound_on_ent( "crawler_ambient" );
	}
}

// T5 :4416 make_crawler.  A zombie whose legs are gone keeps fighting on the
// ground: the cycle, the melee pool and the death clip all switch sets, and
// the native mover is told to travel at a crawl.
//
// _zombiemode_hitfx calls this as soon as a leg is severed, before native pain
// or death chooses its animation. The existing crawl pools remain authoritative.
make_crawler( lethal )
{
	if ( isDefined( self.zm_special_kind ) )
		return;
	if ( !is_true( self.has_legs ) || is_true( lethal ) || self.health <= 0 )
		return;

	self.has_legs = false;
	self.zm_enraged = false;
	self.a.gib_ref = "no_legs";
	self.a.pose = "prone";

	self set_zombie_run_cycle( "walk" );
	// setMoveSpeedScale is player-only on this engine; see
	// apply_move_speed_scale() below.  0.35 is T5's crawler scalar, which is
	// lower than any bucket move_speed_scale() returns, so it is passed
	// explicitly rather than derived.
	self apply_move_speed_scale( 0.35 );

	// Let zombie_move interrupt its stand run cycle cleanly without sending a
	// raw killanimscript while zombie_combat or zombie_jump holds the actor.
	self notify( "zm_became_crawler" );
}

// T5 :3840 zombie_death_animscript.  The hook zombie_death.gsc runs before
// the death clip starts, so the eye glow and death vocal stop/play as the
// actor goes down; the clip itself is bounded in zombie_death.gsc.
zombie_death_animscript()
{
	self zombie_eye_glow_stop();
	self do_zombies_playvocals( "death" );
}

// Per-hit callback preserves simultaneous shotgun pellets for feedback.
zombie_hit_feedback( amount, attacker, direction, point, mod, modelName, tagName, partName, flags, weapon )
{
	if ( !isDefined( attacker ) || !isPlayer( attacker ) )
		return;
	// Tesla's projectile only starts a chain; its secondary hits do the damage.
	if ( maps\mp\gametypes\_zombiemode_weap_tesla::is_tesla_damage( weapon, mod ) )
		return;
	self zombie_enrage_on_hit( amount, mod );
	headshot = mod == "MOD_HEAD_SHOT" || partName == "head" || partName == "helmet" ||
		partName == "j_head" || partName == "j_head_end" || partName == "j_helmet";
	shotgun = isDefined( weapon ) && codol_getWeaponClass( weapon ) == "weapon_shotgun";
	bullet = mod == "MOD_RIFLE_BULLET" || mod == "MOD_PISTOL_BULLET" || mod == "MOD_HEAD_SHOT";
	// Each penetrated target starts around the reticle instead of stacking at its center.
	penetrated = bullet && isDefined( flags ) && ( flags & level.iDFLAGS_PENETRATION ) != 0;
	scatter = shotgun || penetrated || mod == "MOD_GRENADE" || mod == "MOD_GRENADE_SPLASH" ||
		mod == "MOD_PROJECTILE" || mod == "MOD_PROJECTILE_SPLASH" || mod == "MOD_EXPLOSIVE";
	if ( !isDefined( point ) )
		point = self.origin;
	attacker maps\mp\gametypes\_zombiemode_damagefeedback::hit( amount, self.health <= 0, point, headshot, shotgun, scatter );
}

// This callback runs after native health loss. Only a surviving ordinary
// standing zombie shot by a player enters enrage; keep special and crawler
// movement, lethal hits and non-bullet reactions on their existing paths.
zombie_enrage_on_hit( amount, mod )
{
	if ( amount <= 0 || self.health <= 0 || isDefined( self.zm_special_kind ) ||
		!is_true( self.has_legs ) || is_true( self.zm_enraged ) )
		return;
	if ( mod != "MOD_RIFLE_BULLET" && mod != "MOD_PISTOL_BULLET" && mod != "MOD_HEAD_SHOT" )
		return;
	// Already-fast natural sprinters keep their current pace on a bullet hit.
	if ( self.zombie_move_speed == "sprint" )
		return;

	self.zm_enraged = true;
	self set_zombie_run_cycle( "sprint" );
	self apply_move_speed_scale();
	// The chosen clip and rate already agree. Repeated pellets must neither
	// re-pick the cycle nor multiply its playback rate, and pain still plays.
	self.needs_run_update = false;
}

// T5 _zombiemode_spawner.gsc:3518 zombie_damage(), scoring half.
//
// T5 reaches this from level.callbackActorDamage. This port keeps scoring
// on the ordinary "damage" and "death" notifies emitted by finishActorDamage,
// after CodeCallback_ActorDamage applies ZM's fixed headshot multiplier.
// The award uses the same two events T5 pays for:
// "damage" (or "damage_ads" while the attacker is aiming down sights) per hit,
// and "death" for the kill, with T5's hit-location bonus.
zombie_damage_watch()
{
	// NO endon( "death" ).  MEASURED 2026-09-24 (probe w3, temporary log of
	// both notifies): on an actor the killing hit's "damage" notify reaches
	// this thread only AFTER "death" has been delivered, in the same frame.
	// With endon( "death" ) the killing hit was therefore never seen, and
	// zombie_death_event read the mod, hit location and weapon of the
	// PREVIOUS hit (a revive-knife kill after a money-ball hit was paid as a
	// money-ball kill).  Without it this thread records the killing hit, and
	// zombie_death_event waits for the end of the frame before reading it.
	// The health <= 0 test below keeps the killing hit from also paying
	// "damage" points.  The thread ends when the corpse entity is freed.

	for ( ;; )
	{
		self waittill( "damage", amount, attacker, direction, point, mod, modelName, tagName, partName, flags, weapon );

		// DIAGNOSTIC 2026-09-20.  The parameter list of the actor "damage"
		// notify was INFERRED by the porting pass, never measured, and the
		// live log says the economy only ever SPENDS: every score change in
		// bin/home/main/qconsole.log reaches set_player_score_hud through
		// minus_to_player_score (:231, 5 changes), and add_to_player_score
		// (:218) appears in ZERO stacks.  If `attacker` is not in fact the
		// 2nd argument of this notify, that is the reason.  Report the first
		// few so the next live test answers it outright instead of guessing.
		if ( !isDefined( level.zm_diag_damage ) )
			level.zm_diag_damage = 0;

		if ( level.zm_diag_damage < 5 )
		{
			level.zm_diag_damage++;
			codolprintln( "CoDOL zm DIAG damage notify #" + level.zm_diag_damage +
				": amount=" + diag_val( amount ) +
				" attacker=" + diag_ent( attacker ) +
				" direction=" + diag_val( direction ) +
				" point=" + diag_val( point ) +
				" mod=" + diag_val( mod ) +
				" modelName=" + diag_val( modelName ) +
				" tagName=" + diag_val( tagName ) +
				" partName=" + diag_val( partName ) );
		}

		if ( !isDefined( attacker ) || !isPlayer( attacker ) )
		{
			self.attacker = undefined;
			self.damagemod = mod;
			self.damagelocation = undefined;
			self.damageweapon = undefined;
			continue;
		}

		self.attacker = attacker;
		self.damagemod = mod;
		// finishActorDamage's retained notify may have an empty partName.
		// Keep the real hit location already saved by the synchronous callback.
		if ( isDefined( partName ) && partName != "" )
			self.damagelocation = partName;
		// CoDOL equipment kill hook: the killing hit's weapon (10th notify
		// argument, codol_equipment_lifecycle.c CODOL_AddDamageWeaponArgument),
		// read by zombie_death_event for level.zombie_kill_weapon_callbacks.
		self.damageweapon = weapon;

		// BEGIN tesla hook -- T5 _zombiemode_spawner.gsc:3548 zombie_damage:
		// a tesla projectile hit starts the chain lightning (the weapon's
		// real damage) and pays no damage points.  Threaded on level because
		// this watcher ends with this zombie, the chain's first kill.
		if ( maps\mp\gametypes\_zombiemode_weap_tesla::is_tesla_damage( weapon, mod ) )
		{
			hit_origin = point;
			if ( !isDefined( hit_origin ) )
				hit_origin = self.origin;
			level thread maps\mp\gametypes\_zombiemode_weap_tesla::tesla_damage_init( self, partName, hit_origin, attacker );
			continue;
		}
		// END tesla hook

		if ( self.health <= 0 )
			continue;

		// T5 pays damage_ads at 1.25x for a hit landed while aiming.
		if ( attacker playerADS() > 0.9 )
			attacker maps\mp\gametypes\_zombiemode_score::player_add_points( "damage_ads", mod, partName );
		else
			attacker maps\mp\gametypes\_zombiemode_score::player_add_points( "damage", mod, partName );
	}
}

// T5 _zombiemode_spawner.gsc:3922 find_flesh plus the animscript handoff in
// T5's zombie_think (:415), which the previous pass deferred.
//
// THE HANDOFF.  T5's zombie_think re-picks the run cycle whenever the round
// raises the move speed (self.needs_run_update), and hands the actor to the
// melee animscript when it closes on its target.  On this server the SECOND
// half is the native frame's job already -- CODOL_ActorRunFrame selects
// <animscript>_combat once the enemy is inside self.meleeAttackDist
// (codol_actor_lifecycle.cpp:702-712 and :866) -- so the handoff here is the
// first half only: keep the cycle in step with the round, and keep the goal
// pointed at flesh.
zombie_think()
{
	self endon( "death" );
	self endon( "zombie_delete" );

	self maps\mp\animscripts\zombie_shared::DoNoteTracksForTime( getAnimLength( self.zm_spawn_anim ), "zombie_spawn_anim" );
	self stopanimscripted();
	self.zm_spawning = false;
	self zombie_eye_glow();
	self thread zombie_eye_glow_proximity_watch();

	// T5 zombie_think :415-:568 and zombie_goto_entrance :572, restored
	// 2026-09-21 (docs/CODOL_ZOMBIE_SPAWN_20260921.md part 2).  A zombie is
	// spawned OUTSIDE the playable area (the 42 zombie_spawner structs on
	// zm_prototype_sh all are) and T5 never sends it at the player from
	// there: it first walks to an entrance -- one of the closest exterior_goal
	// structs (3 candidates, dropping any more than max_dist farther than
	// the previous, random among the rest) at goalradius 128 -- tears the
	// boards there, and only then seeks flesh.  The old loop went straight for
	// the player, so with the entrance 100+ units to the side the zombie
	// walked into the outer wall next to the window and stood there.
	node = self pick_entrance_node();
	if ( isDefined( node ) )
	{
		self.first_node = node;
		self.zm_path_phase = "entrance";
		self.goalradius = 128;
		self.zm_entrance_intent = self maps\mp\gametypes\_zombiemode_locomotion::claim( "entrance", node.origin, 128, 0 );
		// T5 waits on "goal" alone (:585), with zombie_assure_node moving
		// the goal to the next closest entrance on "bad_path".  The 20 s
		// give-up this port had here fired on every zombie -- a walk cycle
		// covers the 700-1100 units from a yard spawner to its window in
		// 45-70 s -- and sent it into the chase with the boards still up
		// (docs/CODOL_ZOMBIE_WINDOW_20260921.md).
		if ( self zombie_wait_entrance() )
		{
			while ( is_true( self.trap_frozen ) )
				wait( 0.1 );
			node = self.first_node;
			self.goalradius = 64;
			self tear_into_building( node );
			self open_barrier_paths( node );
			self zombie_climb_in( node );
		}
		else if ( !self zombie_can_reach_flesh() )
		{
			// T5 zombie_assure_node :688-:697: no entrance is reachable from
			// here.  T5 leaves the zombie where it is for 20 s and then kills
			// it ("Please fix pathing or Entity setup").  Sending it on to the
			// boards of an unreachable window and then at the player, as this
			// port did, walked it from the yard into the outer wall and left
			// it there until the 30 s failsafe.
			self.zm_path_phase = "gave_up";
			wait( 20 );
			self.no_powerup_drop = true;
			self.zm_bookkeeping_death = true;
			self doDamage( self.health + 10, self.origin );
			return;
		}
		// else: no entrance, but the route to a player exists -- the spawner
		// is on the playable side already (zm_zombie_training's start-room
		// spawner (125 -1246 272) has no target and no reachable window).
		// T5 sends such zombies straight to find_flesh (should_skip_teardown,
		// :478).
	}

	// T5 zombie_goto_entrance :620 and find_flesh :3934: attack mode and
	// visibility to other AI begin once the entrance has been dealt with.
	self maps\mp\gametypes\_zombiemode_locomotion::release( self.zm_entrance_intent );
	self.zm_entrance_intent = undefined;
	self.goalradius = 32;
	self zombie_setup_attack_properties();
	self.ignoreme = false;
	self.zm_path_phase = "hunt";

	for ( ;; )
	{
		// Smoke clears the native enemy and holds this actor's current goal.
		// Do not seed a new player goal until it leaves the cloud.
		if ( is_true( self.zm_smoke_suppressed ) )
		{
			wait( 0.1 );
			continue;
		}
		// ---- zm placeable traps hook (_zombiemode_traps_placeable.gsc) ----
		// A zombie held by a freeze trap stays in the native scripted state;
		// neither the chase nor a board tear (whose animscripted would
		// replace the freeze) may run until it thaws.
		if ( is_true( self.trap_frozen ) )
		{
			wait( 0.1 );
			continue;
		}
		// ---- end traps hook ----

		// T5 find_flesh :3922 hands off to tear_into_building when a barrier
		// stands between the zombie and the flesh.  Restored 2026-09-20; this
		// is what removes a board now that the invented timer is gone.
		barrier = self nearest_blocking_barrier( closest_valid_player( self.origin ) );
		if ( isDefined( barrier ) )
		{
			self tear_into_building( barrier );
			self open_barrier_paths( barrier );
			self.goalradius = 64;
			// Missing targets, busy spots or absent taunt clips can return
			// immediately. Every retry must yield, including those paths.
			wait( 0.1 );
			continue;
		}

		// T5 find_flesh :3989 / zombie_follow_enemy :4305: a point of interest
		// (cymbal monkey, black hole bomb) outranks flesh and owns the goal
		// for this pass; _zombiemode_poi hands the zombie back when it ends.
		if ( !self maps\mp\gametypes\_zombiemode_poi::zombie_follow_poi() )
		{
			player = closest_valid_player( self.origin );

			// Native perfect-info perception updates an acquired enemy's
			// chase goal every frame. A script goal clears its chase radius
			// and can discard the route; only seed a goal before acquisition.
			self maps\mp\gametypes\_zombiemode_locomotion::hunt( player );
		}

		// T5 :455.  The round raised level.zombie_move_speed since this actor
		// picked its cycle: re-roll the bucket, re-pick the clip and re-scale
		// the translation so all three agree again.  zombie_speed_up() below
		// sets needs_run_update on every live zombie when it fires.
		if ( is_true( self.needs_run_update ) && isDefined( self.a ) )
		{
			self set_zombie_run_cycle();
			self apply_move_speed_scale();
			// set_zombie_run_cycle raises the flag again (T5 :3699 does the
			// same), so it is cleared after the call, not before.
			self.needs_run_update = false;
		}

		wait( 0.25 );
	}
}

// T5 zombie_goto_entrance :601-:607: once the barrier's chunks are all gone
// the clip is dropped out of the way (disable_trigger) and the window's
// negotiation link is reconnected (native Path_ConnectPaths), so the
// interior route can cross it; the native mover then plays the traversal at
// the begin node (maps\mp\animscripts\zombie_jump).  Idempotent.
open_barrier_paths( node )
{
	if ( !isDefined( node ) || !isDefined( node.clip ) )
		return;

	if ( isDefined( node.barrier_chunks ) && !all_chunks_destroyed( node.barrier_chunks ) )
		return;

	if ( is_true( node.clip.paths_open ) )
		return;

	node.clip.paths_open = true;
	node.clip disable_trigger();
	node.clip connectpaths();
	codolprintln( "CoDOL zm: ent " + self getEntityNumber() + " opened the window at " + node.origin + " (clip dropped, paths connected)" );
}

// T5 zombie_think :448-:556: the entrance choice.
//
// A spawner that targets something names its window.  T5 :461-:475: the
// desired origin is the spawner's target (an ent, a struct or a node) and the
// entrance is the exterior_goal closest to it, with no zone filter.  Every
// zombie_spawner on zm_prototype_sh and 38 of 40 on zm_asylum_sh target the
// path node just inside their own window.  This port picked the three
// exterior_goals closest to the SPAWN point instead, which on Prototype are
// often in another yard: the directed graph cannot reach them (negotiation
// links run one way, yard -> interior), so each spawn burned bad_path on
// every candidate, gave up the entrance walk and chased the player from the
// yard into the outer wall (VPS 2026-10-01: ent 583 from the box-zone yard
// (700 1360) tried 633 566, 277 -257, -265 -185, -265 -752, 177 -943, never
// its own north window 457 1066, then wedged on the wall at 401 1035).
// A spawner without a target keeps T5's closest-3 choice (:497-:536).
pick_entrance_node()
{
	if ( !isDefined( level.exterior_goals ) || level.exterior_goals.size < 1 )
		return undefined;

	desired_origin = self zombie_desired_origin();
	if ( isDefined( desired_origin ) )
	{
		node = get_closest( desired_origin, level.exterior_goals );
		if ( isDefined( node ) && maps\mp\gametypes\_zombiemode_zone_manager::entrance_available( node ) )
		{
			self.entrance_nodes = [];
			self.entrance_nodes[ 0 ] = node;
			return node;
		}
		return undefined;
	}

	max_dist = 500;
	if ( isDefined( level.max_barrier_search_dist_override ) )
		max_dist = level.max_barrier_search_dist_override;

	nodes = closest_exterior_goals( self.origin, 3 );
	if ( nodes.size < 1 )
		return undefined;

	desired = [];
	desired[ 0 ] = nodes[ 0 ];
	prev_dist = distance( self.origin, nodes[ 0 ].origin );
	for ( i = 1; i < nodes.size; i++ )
	{
		dist = distance( self.origin, nodes[ i ].origin );
		if ( ( dist - prev_dist ) > max_dist )
			break;
		prev_dist = dist;
		desired[ i ] = nodes[ i ];
	}

	self.entrance_nodes = desired;
	return desired[ randomInt( desired.size ) ];
}

// T5 :549 get_desired_origin, for the spawner struct this zombie came from:
// its target as an entity, a struct or a path node.
zombie_desired_origin()
{
	return spawn_point_desired_origin( self.zm_spawn_point );
}

spawn_point_desired_origin( spawn_point )
{
	if ( !isDefined( spawn_point ) || !isDefined( spawn_point.target ) || spawn_point.target == "" )
		return undefined;

	ent = getEnt( spawn_point.target, "targetname" );
	if ( isDefined( ent ) )
		return ent.origin;

	s = get_struct( spawn_point.target, "targetname" );
	if ( isDefined( s ) )
		return s.origin;

	node = getNode( spawn_point.target, "targetname" );
	if ( isDefined( node ) )
		return node.origin;

	return undefined;
}

// T5 maps\_utility::get_array_of_closest, for the exterior_goal structs.
closest_exterior_goals( origin, n )
{
	pool = [];
	for ( i = 0; i < level.exterior_goals.size; i++ )
	{
		if ( maps\mp\gametypes\_zombiemode_zone_manager::entrance_available( level.exterior_goals[ i ] ) )
			pool[ pool.size ] = level.exterior_goals[ i ];
	}
	// An empty eligible pool must stay empty.  Reintroducing all entrances
	// here allows the retry path to select a still-locked room.

	result = [];
	while ( pool.size > 0 && result.size < n )
	{
		best = 0;
		best_dist = distanceSquared( origin, pool[ 0 ].origin );
		for ( i = 1; i < pool.size; i++ )
		{
			d = distanceSquared( origin, pool[ i ].origin );
			if ( d < best_dist )
			{
				best = i;
				best_dist = d;
			}
		}
		result[ result.size ] = pool[ best ];
		rest = [];
		for ( i = 0; i < pool.size; i++ )
		{
			if ( i != best )
				rest[ rest.size ] = pool[ i ];
		}
		pool = rest;
	}
	return result;
}

// T5 zombie_goto_entrance :585 `self waittill( "goal" )` plus
// zombie_assure_node :636: on "bad_path" (the native mover found no route,
// or was wedged twice) the goal moves to the next closest entrance in
// self.entrance_nodes, then to the 20 closest, and only when every one of
// those is unreachable does the zombie give up (returns false; zombie_think
// then does what T5 does: waits 20 s and kills it).
zombie_wait_entrance()
{
	self endon( "death" );

	for ( ;; )
	{
		while ( is_true( self.trap_frozen ) || is_true( self.zm_smoke_suppressed ) )
			wait( 0.1 );

		result = self zombie_wait_goal_or_bad_path();
		if ( is_true( self.trap_frozen ) || is_true( self.zm_smoke_suppressed ) )
		{
			while ( is_true( self.trap_frozen ) || is_true( self.zm_smoke_suppressed ) )
				wait( 0.1 );
			self maps\mp\gametypes\_zombiemode_locomotion::goal( self.zm_entrance_intent, self.first_node.origin, 128, true );
			continue;
		}
		if ( result == "goal" )
		{
			// A higher-priority hold may reach its own goal while this wait is
			// asleep. Only the entrance arrival completes this lifecycle.
			if ( self maps\mp\gametypes\_zombiemode_locomotion::at_goal( self.first_node.origin, 128 ) )
				return true;
			continue;
		}

		next = self next_entrance_node();
		if ( !isDefined( next ) )
		{
			codolprintln( "CoDOL zm: ent " + self getEntityNumber() + " found no reachable entrance from " + self.origin + "; giving up on the entrance walk" );
			return false;
		}

		codolprintln( "CoDOL zm: ent " + self getEntityNumber() + " bad_path to entrance " + self.first_node.origin + "; trying " + next.origin );
		self.first_node = next;
		self maps\mp\gametypes\_zombiemode_locomotion::goal( self.zm_entrance_intent, next.origin, 128 );
	}
}

zombie_wait_goal_or_bad_path()
{
	self endon( "death" );

	self thread notify_on( "goal", "entrance_result" );
	self thread notify_on( "bad_path", "entrance_result" );
	self waittill( "entrance_result", which );
	self notify( "entrance_result_done" );
	return which;
}

notify_on( event, forward )
{
	self endon( "death" );
	self endon( "entrance_result_done" );
	self waittill( event );
	self notify( forward, event );
}

// The next entrance to try: the rest of self.entrance_nodes, then (T5 :672)
// the 20 closest exterior_goals, each once.
next_entrance_node()
{
	if ( !isDefined( self.entrance_tried ) )
		self.entrance_tried = [];
	self.entrance_tried[ self.entrance_tried.size ] = self.first_node;

	pool = self.entrance_nodes;
	if ( !isDefined( pool ) || self.entrance_tried.size >= pool.size )
		pool = closest_exterior_goals( self.origin, 20 );

	for ( i = 0; i < pool.size; i++ )
	{
		if ( !maps\mp\gametypes\_zombiemode_zone_manager::entrance_available( pool[ i ] ) )
			continue;
		tried = false;
		for ( j = 0; j < self.entrance_tried.size; j++ )
		{
			if ( self.entrance_tried[ j ] == pool[ i ] )
				tried = true;
		}
		if ( !tried )
			return pool[ i ];
	}
	return undefined;
}

// T5 zombie_bad_path :706: set the goal and give the planner 2 s to say
// "bad_path".  Here the goal is the closest valid player.
zombie_can_reach_flesh()
{
	self endon( "death" );

	player = closest_valid_player( self.origin );
	if ( !isDefined( player ) )
		return false;

	self.goalradius = 64;
	self maps\mp\gametypes\_zombiemode_locomotion::goal( self.zm_entrance_intent, player.origin, 64 );
	self thread notify_on( "bad_path", "entrance_result" );
	self thread notify_after( 2, "entrance_result", "timeout" );
	self waittill( "entrance_result", which );
	self notify( "entrance_result_done" );
	return which != "bad_path";
}

// T5 zombie_goto_entrance :624-:626: after the tear the zombie starts
// find_flesh and waits for "zombie_start_traverse" / "zombie_end_traverse" --
// every zombie climbs through its window, because the path to the player runs
// through it.  When no path to a player exists from here (the player is
// downed, or stands where this side of the map cannot reach --
// zm_zombie_training's final room is its own graph component), the chase goal
// fails and the zombie would stand outside an open window.  So the goal is
// first the window's inside point (its node_negotiation_end); the native
// mover takes the window's traversal on the way, and the chase starts inside.
zombie_climb_in( node )
{
	self endon( "death" );

	if ( !isDefined( node ) || !isDefined( node.barrier_chunks ) || !all_chunks_destroyed( node.barrier_chunks ) )
		return;
	inside = maps\mp\gametypes\_zombiemode_zone_manager::entrance_inside_point( node );
	if ( !isDefined( inside ) )
		return;

	self.zm_path_phase = "climb";
	self.goalradius = 32;
	self maps\mp\gametypes\_zombiemode_locomotion::goal( self.zm_entrance_intent, inside, 32 );
	for ( ;; )
	{
		while ( is_true( self.trap_frozen ) || is_true( self.zm_smoke_suppressed ) )
			wait( 0.1 );
		self maps\mp\gametypes\_zombiemode_locomotion::goal( self.zm_entrance_intent, inside, 32 );
		self thread notify_on( "zombie_end_traverse", "entrance_result" );
		self thread notify_on( "goal", "entrance_result" );
		self thread notify_on( "bad_path", "entrance_result" );
		self thread notify_after_unfrozen( 15, "entrance_result", "timeout" );
		self waittill( "entrance_result", which );
		self notify( "entrance_result_done" );
		if ( is_true( self.trap_frozen ) || is_true( self.zm_smoke_suppressed ) )
			continue;
		if ( which != "goal" || self maps\mp\gametypes\_zombiemode_locomotion::at_goal( inside, 32 ) )
			break;
	}
	while ( is_true( self.trap_frozen ) )
		wait( 0.1 );
}

notify_after_unfrozen( seconds, event, value )
{
	self endon( "death" );
	self endon( "entrance_result_done" );
	elapsed = 0;
	while ( elapsed < seconds )
	{
		wait( 0.1 );
		if ( !is_true( self.trap_frozen ) && !is_true( self.zm_smoke_suppressed ) )
			elapsed += 0.1;
	}
	self notify( event, value );
}

notify_after( seconds, event, value )
{
	self endon( "death" );
	self endon( "entrance_result_done" );
	wait( seconds );
	self notify( event, value );
}

closest_valid_player( origin )
{
	players = getPlayers();

	best = undefined;
	best_dist = 0;

	for ( i = 0; i < players.size; i++ )
	{
		if ( !is_player_valid( players[ i ] ) )
			continue;

		d = distanceSquared( origin, players[ i ].origin );
		if ( !isDefined( best ) || d < best_dist )
		{
			best = players[ i ];
			best_dist = d;
		}
	}

	return best;
}

// T5 _zombiemode_spawner.gsc:3795, kill accounting and the kill award.
zombie_death_event( zombie )
{
	zombie waittill( "death", attacker );

	if ( !is_true( zombie.zm_bookkeeping_death ) )
		level.total_zombies_killed++;

	// DIAGNOSTIC 2026-09-20, same reason as the "damage" probe above: whether
	// the actor "death" notify carries an attacker at all is INFERRED.
	if ( !isDefined( level.zm_diag_death ) )
		level.zm_diag_death = 0;

	if ( level.zm_diag_death < 5 )
	{
		level.zm_diag_death++;
		cached = undefined;
		if ( isDefined( zombie ) )
			cached = zombie.attacker;

		codolprintln( "CoDOL zm DIAG death notify #" + level.zm_diag_death +
			": arg attacker=" + diag_ent( attacker ) +
			" cached .attacker=" + diag_ent( cached ) +
			" total killed=" + level.total_zombies_killed );
	}

	// MEASURED (src/asmsource/_g_combat_mp.asm, G_Damage): a NULL attacker is
	// replaced by g_entities[2046], the world entity, BEFORE the notify is
	// pushed -- so `attacker` is never undefined here and the old
	// !isDefined() fallback was dead code.  A world kill (the stuck-actor
	// cull and the between-round sweep both doDamage with no attacker)
	// arrives as a defined non-player entity, which is what this must catch.
	// MEASURED 2026-09-24 (probe w3): on an actor the killing hit's "damage"
	// notify reaches zombie_damage_watch AFTER this "death" waiter resumes, in
	// the same frame.  Wait for the frame's other threads so .attacker,
	// .damagemod, .damagelocation and .damageweapon describe the killing hit,
	// not the one before it.
	waittillframeend;
	// EMP/terminal cleanup is a world operation, not the last player's kill.
	// In particular, do not reuse a cached attacker from an earlier hit.
	if ( isDefined( zombie ) && is_true( zombie.zm_bookkeeping_death ) )
	{
		zombie_list_compact();
		level notify( "zom_kill" );
		return;
	}

	if ( isDefined( zombie ) )
		zombie thread maps\mp\gametypes\_zombiemode_special::heavy_death_explosion();

	non_player_kill = isDefined( zombie ) && ( is_true( zombie.nuked ) || is_true( zombie.no_powerup_drop ) );
	if ( non_player_kill )
		attacker = undefined;
	else if ( !isPlayer( attacker ) && isDefined( zombie ) && isDefined( zombie.attacker ) )
		attacker = zombie.attacker;

	mod = undefined;
	hit_location = undefined;
	kill_weapon = undefined;
	if ( isDefined( zombie ) )
	{
		mod = zombie.damagemod;
		hit_location = zombie.damagelocation;
		kill_weapon = zombie.damageweapon;
	}

	if ( !non_player_kill && isDefined( attacker ) && isPlayer( attacker ) )
	{
		attacker maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "kill" );
		attacker maps\mp\gametypes\_zombiemode_score::player_add_points( "death", mod, hit_location );
		// Credit the same eligible, real weapon kill to the match report. Use
		// the base kill award before headshot/Double Points cash bonuses.
		if ( isDefined( kill_weapon ) &&
		     maps\mp\gametypes\_zombiemode_score::combat_award_eligible( attacker ) )
			attacker codol_creditWeaponXP( kill_weapon,
				maps\mp\gametypes\_zombiemode_score::get_zombie_death_player_points() );

		if ( !isDefined( attacker.kills ) )
			attacker.kills = 0;
		// MEASURED 2026-09-21: the player's kills field arrives as a float
		// from the stats layer and ++ is int-only ("++ must be applied to an
		// int", seven runtime errors in one session, each killing this
		// thread before the drop roll and zom_kill notify below).
		attacker.kills = attacker.kills + 1;

		attacker notify( "zom_kill", zombie );
		if ( isDefined( zombie ) )
			attacker maps\mp\gametypes\_zombiemode_scavenger::drop_for_zombie( zombie );

		// CoDOL equipment kill hook: a per-weapon kill callback (money_ball_zm's
		// +100, _zombiemode_weap_money_ball.gsc), run on the attacker.
		if ( isDefined( kill_weapon ) && isDefined( level.zombie_kill_weapon_callbacks ) &&
			isDefined( level.zombie_kill_weapon_callbacks[ kill_weapon ] ) )
			attacker thread [[ level.zombie_kill_weapon_callbacks[ kill_weapon ] ]]( zombie, kill_weapon );
	}

	// T5 :3818.  The kill is what rolls for a power-up drop.
	//
	// Two kinds of kill must NOT roll: a nuke (T5 suppresses it so one
	// power-up cannot carpet the map with more) and a kill this server makes
	// for bookkeeping -- round_spawn_failsafe's stuck-actor cull and
	// clear_zombies' between-round sweep, neither of which T5 has at all.
	// Both set .no_powerup_drop.
	if ( isDefined( zombie ) && !is_true( zombie.nuked ) && !is_true( zombie.no_powerup_drop ) )
		level thread maps\mp\gametypes\_zombiemode_powerups::powerup_drop( zombie.origin, is_true( zombie.ignoreme ) );

	zombie_list_compact();

	level notify( "zom_kill" );
}

// T5 _zombiemode.gsc:4059.  Fell out of the world, or has not moved 24 inches
// in 30 seconds -> kill it and hand its slot back to the round budget.
//
// Keep unreachable actors from indefinitely blocking a wave. A stationary
// special that recently attacked is working, so it retains its live slot.
round_spawn_failsafe()
{
	self endon( "death" );

	prevorigin = self.origin;

	for ( ;; )
	{
		if ( !is_true( level.zombie_vars[ "zombie_use_failsafe" ] ) )
			return;

		wait( 30 );

		// T5 :4081: a zombie that tore a board in the last 8 s is working its
		// window, not stuck; check again in 30.
		if ( isDefined( self.lastchunk_destroy_time ) && getTime() - self.lastchunk_destroy_time < 8000 )
			continue;

		if ( self.origin[ 2 ] < level.zombie_vars[ "below_world_check" ] )
		{
			self.no_powerup_drop = true;
			self.zm_bookkeeping_death = true;
			level.zombie_total++;
			level.zm_round_spawned--;
			self doDamage( self.health + 100, ( 0, 0, 0 ) );
			return;
		}

		// A crowd yield or an explicit hold is intentional low translation.
		// Restart the displacement sample when it releases; the below-world
		// check still applies while held.
		if ( is_true( self.locomotionwaiting ) || is_true( self.trap_frozen ) ||
			is_true( self.zm_smoke_suppressed ) )
		{
			prevorigin = self.origin;
			continue;
		}

		if ( distanceSquared( self.origin, prevorigin ) < 576 )
		{
			if ( isDefined( self.zm_special_last_attack ) && getTime() - self.zm_special_last_attack < 8000 )
				continue;
			self.no_powerup_drop = true;
			self.zm_bookkeeping_death = true;
			level.zombie_total++;
			level.zm_round_spawned--;
			self doDamage( self.health + 100, ( 0, 0, 0 ) );
			return;
		}

		prevorigin = self.origin;
	}
}

// T5 _zombiemode.gsc:3294 zombie_speed_up, scalar half.  T5 also swaps the
// run cycle animation, which is left out.
zombie_speed_up()
{
	level endon( "end_of_round" );

	if ( level.round_number <= 3 )
		return;

	for ( ;; )
	{
		wait( 5 );

		if ( get_enemy_count() > 3 || level.zombie_total > 0 )
			continue;

		for ( i = 0; i < level.zombies.size; i++ )
		{
			if ( !isDefined( level.zombies[ i ] ) )
				continue;
			if ( isDefined( level.zombies[ i ].zm_special_kind ) )
				continue;
			// T5 :3294 swaps the run CYCLE as well as the scalar.  Passing
			// the bucket explicitly is T5's own set_zombie_run_cycle( speed )
			// form and skips the re-roll, so every straggler ends up
			// sprinting rather than re-rolling into a walk.
			level.zombies[ i ] set_zombie_run_cycle( "sprint" );
			level.zombies[ i ].needs_run_update = false;
			level.zombies[ i ] apply_move_speed_scale();
		}
		return;
	}
}

// Called by the round loop between rounds so a leftover actor cannot survive
// into the next round's accounting.  T5 has no equivalent because its rounds
// cannot end with a zombie alive.
clear_zombies()
{
	for ( i = 0; i < level.zombies.size; i++ )
	{
		if ( !isDefined( level.zombies[ i ] ) )
			continue;
		level.zombies[ i ].no_powerup_drop = true;
		level.zombies[ i ].zm_bookkeeping_death = true;
		level.zombies[ i ] doDamage( level.zombies[ i ].health + 100, ( 0, 0, 0 ) );
	}

	zombie_list_compact();
}

// ==========================================================================
// THE BARRICADE TEAR.  T5 _zombiemode_spawner.gsc:760 tear_into_building,
// :1114 get_attack_spot, :1150 zombie_tear_notetracks, :1790 get_tear_anim.
//
// THIS REPLACES AN INVENTED TIMER.  The previous pass could not tear a board
// with an animation, so _zombiemode_blockers.gsc carried
// blocker_zombie_tear_watch(), a barrier-side poll that deleted a chunk every
// few seconds while a zombie stood nearby.  That function is DELETED as of
// 2026-09-20.  A board now comes off only when the tear animation's "board"
// notetrack fires, which is T5's own mechanism, and remove_chunk on the other
// side of it is still T5's.
//
// T5 plays the tear clip with AnimScripted( "tear_anim", attacking_spot,
// node.angles, tear_anim, ... ).  As of 2026-09-21 that is what this does
// too: animscripted() is native (codol_script_anim.c publishes the clip,
// codol_actor_lifecycle.cpp kills the animscript and holds the actor in T5's
// AIS_SCRIPTEDANIM state, aligned to the spot and facing the window, until
// stopanimscripted() or the clip's length).  MEASURED in the 6f2b8e29 log:
// the previous in-place setFlaggedAnimKnobAllRestart lost to the move
// animscript's own knob-all loop, which re-applied the walk cycle every
// 0.2 s over the tear -- "tearing board 6" printed, then the actor stood in
// ai_zombie_walk_fast_v3 at weight 1 until it died, no "board" note, no
// board removed, all session.  The zombie still walks to the attack spot
// first (setGoalPos, goalradius 2); animscripted closes the remainder.
//
// ALSO NOT TAKEN: zombie_history (T5's per-actor debug ring),
// priority_board_bar_selection and get_linear_destroyed_chunk (T5 has both
// commented out in favour of get_closest_non_destroyed_chunk),
// self.zombie_board_tear_down_callback (no zm setter), and the bar/grate
// branches of get_tear_anim -- see _zombiemode_blockers.gsc's header for why
// the metal-bar variant does not exist in CoDOL.
// ==========================================================================

// T5 :1114.  Reserve one of the barrier's three attack positions.
get_attack_spot( node )
{
	if ( !isDefined( node ) || !isDefined( node.attack_spots ) )
		return false;

	// Death cancels the tear thread before reset_attack_spot. Validate the
	// owning actor instead of leaving a boolean reservation behind forever.
	if ( !isDefined( node.attack_spot_owners ) )
		node.attack_spot_owners = [];
	index = undefined;
	best_dist = 0;
	for ( i = 0; i < node.attack_spots.size; i++ )
	{
		owner = node.attack_spot_owners[ i ];
		if ( isDefined( owner ) && isAlive( owner ) &&
			isDefined( owner.attacking_node ) && owner.attacking_node == node &&
			isDefined( owner.attacking_spot_index ) && owner.attacking_spot_index == i )
			continue;
		node.attack_spots_taken[ i ] = false;
		node.attack_spot_owners[ i ] = undefined;
		// Do not select the same unreachable nearest spot on every retry.
		if ( isDefined( self.failed_attack_node ) && self.failed_attack_node == node &&
			self.failed_attack_spot == i && getTime() < self.failed_attack_retry )
			continue;
		d = distanceSquared( self.origin, node.attack_spots[ i ] );
		if ( !isDefined( index ) || d < best_dist )
		{
			index = i;
			best_dist = d;
		}
	}
	if ( !isDefined( index ) )
		return false;
	self.attacking_node = node;
	self.attacking_spot_index = index;
	node.attack_spots_taken[ index ] = true;
	node.attack_spot_owners[ index ] = self;
	self.attacking_spot = node.attack_spots[ index ];
	return true;
}

// T5 :1100 reset_attack_spot. A stale release must not clear a new owner.
reset_attack_spot()
{
	if ( !isDefined( self.attacking_node ) || !isDefined( self.attacking_spot_index ) )
		return;
	if ( isDefined( self.attacking_node.attack_spot_owners ) &&
		self.attacking_node.attack_spot_owners[ self.attacking_spot_index ] == self )
	{
		self.attacking_node.attack_spots_taken[ self.attacking_spot_index ] = false;
		self.attacking_node.attack_spot_owners[ self.attacking_spot_index ] = undefined;
	}
	self.attacking_node = undefined;
	self.attacking_spot_index = undefined;
	self.attacking_spot = undefined;
}

// T5 :1790 get_tear_anim, collapsed.
//
// T5's version is a 200-line switch on chunk.script_noteworthy (the barrier's
// slot number, "1".."6") crossed with the chunk's side and the actor's pose,
// picking one of the 36 boardtear clips.  The slot number is the index into
// the six clips of that side, which is what the switch computes the long way;
// the side comes from where the chunk sits relative to the barrier.
get_tear_anim( chunk, node )
{
	side = "m";
	if ( isDefined( node ) && isDefined( node.angles ) )
	{
		right = anglesToRight( node.angles );
		offset = chunk.origin - node.origin;
		dot = ( offset[ 0 ] * right[ 0 ] ) + ( offset[ 1 ] * right[ 1 ] );
		if ( dot > 12 )
			side = "r";
		else if ( dot < -12 )
			side = "l";
	}

	if ( is_true( self.has_legs ) )
		pool = level._zombie_boardtear[ side ];
	else
		pool = level._zombie_boardtear_crawl[ side ];

	if ( !isDefined( pool ) || pool.size < 1 )
	{
		// T5 falls back to the bash set for a slot with no tear clip.
		if ( !isDefined( level._zombie_boardbash ) || level._zombie_boardbash.size < 1 )
			return undefined;
		return level._zombie_boardbash[ randomInt( level._zombie_boardbash.size ) ];
	}

	// T5 indexes the pool by the authored slot number when there is one.
	if ( isDefined( chunk.script_noteworthy ) )
	{
		slot = int( chunk.script_noteworthy );
		if ( slot >= 1 && slot <= pool.size )
			return pool[ slot - 1 ];
	}

	return pool[ randomInt( pool.size ) ];
}

// T5 :1150 zombie_tear_notetracks.  Self is the zombie.
//
// The "board" arm is T5's, verbatim in behaviour: on the note, if the chunk
// is still there, stamp the time, play the tear FX and audio and call
// maps\mp\gametypes\_zombiemode_blockers::remove_chunk.  The FX/audio are
// threaded off remove_chunk itself here rather than off this note, because
// this port keeps them next to the chunk they act on; the ordering within the
// frame is the same.
//
// The "bar_bend" arm is dropped: MEASURED, CoDOL ships no ai_zombie_bar_bend
// xanim, so no clip this server can play ever emits that note.
zombie_tear_notetracks( msg, chunk, node )
{
	// T5 :1150 ends on "death" only.  The "killanimscript" endon this port
	// carried here attached to the CALLING thread (zombie_think) for the rest
	// of its life, and animscripted() now fires that notify to kill the move
	// animscript -- it would have ended the zombie's think loop instead.
	self endon( "death" );

	for ( ;; )
	{
		self waittill( msg, notetrack );

		if ( !isDefined( notetrack ) )
			return;

		if ( notetrack == "end" || notetrack == "finish" )
		{
			// MEASURED (obj/claude-workers/xanim_probe.py): every CoDOL
			// boardtear clip carries a "board" note at t 0.55-0.60, so this
			// arm only fires if notetrack delivery dropped it.  The tear
			// still happened on screen; remove the board and say so.
			if ( isDefined( chunk ) && !is_true( chunk.destroyed ) )
			{
				codolprintln( "CoDOL zm: ent " + self getEntityNumber() + " tear clip ended without its board notetrack; removing board " + chunk.script_noteworthy + " at the end instead" );
				self.lastchunk_destroy_time = getTime();
				maps\mp\gametypes\_zombiemode_blockers::remove_chunk( chunk, node, true, self );
			}
			return;
		}

		if ( notetrack == "board" )
		{
			if ( isDefined( chunk ) && !is_true( chunk.destroyed ) )
			{
				self.lastchunk_destroy_time = getTime();
				// T5 :1183 remove_chunk( chunk, node, true, zomb ): node is
				// the barrier, whose facing aims the board's flight
				// (2026-09-22, the boards fly now).  remove_chunk marks the
				// chunk synchronously and threads the flight itself.
				maps\mp\gametypes\_zombiemode_blockers::remove_chunk( chunk, node, true, self );
			}
			continue;
		}

		self maps\mp\animscripts\zombie_shared::HandleNoteTrack( notetrack, msg );
	}
}

// T5 :760 tear_into_building.
//
// Wrapped: while the zombie walks to its attack spot and tears, the native
// perception pass must not own the goal.  MEASURED 2026-09-21: with
// ignoreall false the native chase re-targets the goal at the enemy every
// frame (CODOL_ActorRunFrame), so the script's setGoalPos( attacking_spot )
// held for one frame and wait_until_at_spot timed out on every zombie; the
// tear animation was never played in a whole session (no boardtear clip in
// the log).  T5 has no native chase -- find_flesh sets the goal -- so
// ignoreall = true here IS the T5 contract: the script owns the goal.
tear_into_building( node )
{
	self endon( "death" );
	self endon( "zombie_delete" );

	intent = self maps\mp\gametypes\_zombiemode_locomotion::claim( "tear", self.origin, self.goalradius, 0 );
	phase = self.zm_path_phase;
	self.zm_path_phase = "tear";
	self tear_into_building_inner( node, intent );
	self.zm_path_phase = phase;
	self maps\mp\gametypes\_zombiemode_locomotion::release( intent );
}

tear_into_building_inner( node, intent )
{
	self endon( "death" );
	self endon( "zombie_delete" );

	if ( !isDefined( node ) || !isDefined( node.target ) )
		return;

	if ( isDefined( node.script_noteworthy ) && node.script_noteworthy == "no_blocker" )
		return;

	while ( !all_chunks_destroyed( node.barrier_chunks ) )
	{
		// T5 :785.  No free attack spot: taunt or wait outside until a spot
		// frees up or the current tearers finish the barrier.
		if ( !self get_attack_spot( node ) )
		{
			if ( is_true( self.has_legs ) && randomInt( 100 ) < 20 )
				self do_a_taunt();
			else
				wait( 0.5 );
			continue;
		}

		// T5 waits on "goal" and then on "orientdone" with a timeout.  The
		// native mover notifies "goal" inside goalradius; arrival is also
		// accepted within 32 units, and the wait is bounded (the spot is at most
		// ~130 units from the entrance goal: 15 s covers it at walk speed).
		if ( !self approach_attack_spot( node, intent, 15 ) )
		{
			codolprintln( "CoDOL zm: ent " + self getEntityNumber() + " did not reach attack spot " + self.attacking_spot + " from " + self.origin + " in 15 s" );
			self.failed_attack_node = node;
			self.failed_attack_spot = self.attacking_spot_index;
			self.failed_attack_retry = getTime() + 10000;
			self reset_attack_spot();
			wait( 0.25 );
			continue;
		}

		if ( all_chunks_destroyed( node.barrier_chunks ) )
		{
			self reset_attack_spot();
			return;
		}

		self tear_barrier_chunks( node );
		// tear_barrier_chunks also returns when no tear clip exists; never spin.
		wait( 0.05 );
	}
}

tear_barrier_chunks( node )
{
	self endon( "death" );
	self endon( "zombie_delete" );

	// T5 :820, the tear loop.
	for ( ;; )
	{
		chunk = get_closest_non_destroyed_chunk( self.origin, node.barrier_chunks );
		if ( !isDefined( chunk ) )
		{
			self stopanimscripted();
			if ( all_chunks_destroyed( node.barrier_chunks ) )
			{
				self reset_attack_spot();
				return;
			}
			wait( 0.2 );
			continue;
		}
		tear_anim = self get_tear_anim( chunk, node );
		if ( !isDefined( tear_anim ) )
		{
			self stopanimscripted();
			self reset_attack_spot();
			return;
		}
		chunk update_states( "target_by_zombie" );
		level thread recover_targeted_chunk_on_abort( self, chunk );
		codolprintln( "CoDOL zm: ent " + self getEntityNumber() + " tearing board " + chunk.script_noteworthy + " at " + chunk.origin + " (barrier " + node.origin + ")" );
		self thread do_zombies_playvocals( "teardown" );

		// T5 :405 AnimScripted( "tear_anim", attacking_spot, node.angles,
		// tear_anim, "normal", undefined, 1, 0.3 ): the animscript dies, the
		// clip owns the tree, the actor is aligned to the spot facing the
		// window.  MEASURED 2026-09-21 part 2: played with the knob-all from
		// this thread instead, the move animscript's own knob loop drove the
		// walk cycle back over the tear every 0.2 s and no "board" note ever
		// fired -- no board came down all session.  animscripted is native
		// now (codol_script_anim.c / codol_actor_lifecycle.cpp).
		self animscripted( "tear_anim", self.attacking_spot, node.angles, tear_anim, "normal", %body, self.animplaybackrate, 0.3 );
		self zombie_tear_notetracks( "tear_anim", chunk, node );
		chunk notify( "zm_chunk_tear_finished" );
		if ( isDefined( chunk ) && !is_true( chunk.destroyed ) && chunk get_chunk_state() == "target_by_zombie" )
			chunk update_states( "repaired" );
		if ( all_chunks_destroyed( node.barrier_chunks ) )
		{
			codolprintln( "CoDOL zm: ent " + self getEntityNumber() + " barrier " + node.origin + " is open" );
			self stopanimscripted();
			self reset_attack_spot();
			return;
		}
		// T5 :912.  Between boards, reach through at anyone standing there.
		/* inference: the 20% taunt rate is a tuning guess; T5 taunts on every pass. */
		if ( !self should_attack_player_thru_boards( node ) && is_true( self.has_legs ) && randomInt( 100 ) < 20 )
			self do_a_taunt( true );
		wait_network_frame();
	}
}

recover_targeted_chunk_on_abort( zombie, chunk )
{
	if ( !isDefined( chunk ) )
		return;
	chunk endon( "destroyed" );
	chunk endon( "repair_cancelled" );
	chunk endon( "zm_chunk_tear_finished" );
	if ( isDefined( zombie ) )
		zombie waittill_either( "death", "zombie_delete" );
	if ( isDefined( chunk ) && !is_true( chunk.destroyed ) && chunk get_chunk_state() == "target_by_zombie" )
		chunk update_states( "repaired" );
}

// Use the native "goal" notify and bounded distance polling for arrival.
// Both approach stages share the caller's original timeout budget.
// A near-side tearer can block the straight route to another original spot.
// Enter that spot from the window's exterior instead of joining its body queue.
attack_spot_approach_position( node, spot )
{
	if ( distanceSquared( self.origin, spot ) < 1024 || !isDefined( node.angles ) ||
		!isDefined( node.attack_spot_owners ) )
		return undefined;

	direction = spot - self.origin;
	length_squared = direction[ 0 ] * direction[ 0 ] + direction[ 1 ] * direction[ 1 ];
	if ( length_squared <= 0 )
		return undefined;

	for ( i = 0; i < node.attack_spots.size; i++ )
	{
		owner = node.attack_spot_owners[ i ];
		if ( !isDefined( owner ) || owner == self || !isAlive( owner ) ||
			!isDefined( owner.attacking_node ) || owner.attacking_node != node ||
			!isDefined( owner.attacking_spot_index ) || owner.attacking_spot_index != i )
			continue;
		offset = node.attack_spots[ i ] - self.origin;
		fraction = ( offset[ 0 ] * direction[ 0 ] + offset[ 1 ] * direction[ 1 ] ) / length_squared;
		fraction = max( 0, min( 1, fraction ) );
		x = offset[ 0 ] - direction[ 0 ] * fraction;
		y = offset[ 1 ] - direction[ 1 ] * fraction;
		if ( x * x + y * y < 1024 )
			return groundpos( spot - anglesToForward( node.angles ) * 64 + ( 0, 0, 60 ) );
	}
	return undefined;
}

approach_attack_spot( node, intent, timeout )
{
	deadline = getTime() + int( timeout * 1000 );
	approach = self attack_spot_approach_position( node, self.attacking_spot );
	if ( isDefined( approach ) )
	{
		self maps\mp\gametypes\_zombiemode_locomotion::goal( intent, approach, 12 );
		if ( !wait_until_at_spot( approach, timeout, node, 12 ) )
			return false;
		if ( all_chunks_destroyed( node.barrier_chunks ) )
			return true;
	}

	remaining = ( deadline - getTime() ) / 1000.0;
	if ( remaining <= 0 )
		return false;
	self.goalradius = 2;
	self maps\mp\gametypes\_zombiemode_locomotion::goal( intent, self.attacking_spot, 2 );
	return wait_until_at_spot( self.attacking_spot, remaining, node );
}

wait_until_at_spot( spot, timeout, node, arrival_radius )
{
	deadline = getTime() + int( timeout * 1000 );
	if ( !isDefined( arrival_radius ) )
		arrival_radius = 32;

	self.at_spot_goal = false;
	self thread flag_on_goal();

	for ( ;; )
	{
		// Another owner can finish the barrier while this actor is still
		// approaching. Let the caller release its spot and enter the opening.
		if ( isDefined( node ) && all_chunks_destroyed( node.barrier_chunks ) )
		{
			self notify( "at_spot_done" );
			return true;
		}

		if ( self.at_spot_goal || distanceSquared( self.origin, spot ) < arrival_radius * arrival_radius )
		{
			self notify( "at_spot_done" );
			return true;
		}

		if ( getTime() > deadline )
		{
			self notify( "at_spot_done" );
			return false;
		}

		wait( 0.1 );
	}
}

flag_on_goal()
{
	self endon( "death" );
	self endon( "at_spot_done" );
	self waittill( "goal" );
	self.at_spot_goal = true;
}

// T5 _zombiemode_utility.gsc get_closest_non_destroyed_chunk.
get_closest_non_destroyed_chunk( org, chunks )
{
	if ( !isDefined( chunks ) )
		return undefined;

	best = undefined;
	best_dist = 0;

	for ( i = 0; i < chunks.size; i++ )
	{
		if ( is_true( chunks[ i ].destroyed ) )
			continue;
		if ( chunks[ i ] get_chunk_state() == "target_by_zombie" )
			continue;

		d = distanceSquared( org, chunks[ i ].origin );
		if ( !isDefined( best ) || d < best_dist )
		{
			best = chunks[ i ];
			best_dist = d;
		}
	}

	return best;
}

// T5 :917 should_attack_player_thru_boards.  Standing zombies reach through
// the window at a player within 100 horizontal / 48 vertical units and land
// melee damage on the "fire" notetrack, throttled so every board isn't stalled.
should_attack_player_thru_boards( node )
{
	if ( !is_true( self.has_legs ) )
		return false;
	/* inference: 2.5 s window-attack cooldown is a tuning guess. */
	if ( isDefined( self.zm_last_window_attack ) && getTime() - self.zm_last_window_attack < 2500 )
		return false;
	if ( !isDefined( level._zombie_window_attack ) || level._zombie_window_attack.size < 1 )
		return false;

	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( !is_player_valid( p ) || is_true( p.ignoreme ) )
			continue;
		if ( abs( self.origin[ 2 ] - p.origin[ 2 ] ) > 48 )
			continue;
		dx = p.origin[ 0 ] - self.origin[ 0 ];
		dy = p.origin[ 1 ] - self.origin[ 1 ];
		if ( dx * dx + dy * dy >= 10000 )
			continue;

		self.zm_last_window_attack = getTime();
		reach = level._zombie_window_attack[ randomInt( level._zombie_window_attack.size ) ];
		angles = self.angles;
		if ( isDefined( node ) && isDefined( node.angles ) )
			angles = node.angles;
		self animscripted( "windowattack", self.origin, angles, reach, "normal", %body, self.animplaybackrate, 0.3 );
		self window_attack_notetracks( "windowattack", getAnimLength( reach ) / self.animplaybackrate );
		return true;
	}

	return false;
}

window_attack_notetracks( flagName, duration )
{
	self endon( "death" );
	pump = spawnStruct();
	self thread window_attack_pump( flagName, pump );
	wait( duration );
	pump notify( "stop_window_attack" );
}

window_attack_pump( flagName, pump )
{
	self endon( "death" );
	pump endon( "stop_window_attack" );
	for ( ;; )
	{
		self waittill( flagName, note );
		if ( !isDefined( note ) || note == "end" || note == "finish" )
			return;
		if ( note == "fire" )
		{
			self window_attack_hit();
			continue;
		}
		self maps\mp\animscripts\zombie_shared::HandleNoteTrack( note, flagName );
	}
}

window_attack_hit()
{
	forward = anglesToForward( ( 0, self.angles[ 1 ], 0 ) );
	if ( isDefined( self.aiweapon ) && self.aiweapon != "" )
	{
		hit = self melee( forward );
		if ( isDefined( hit ) && isPlayer( hit ) )
			return;
	}
	// Barrier clip brushes can stop the eye-height melee trace before the
	// player standing immediately against the inside of the window.
	/* inference: 84u reach, 50 damage and eye +56 are tuning guesses, not
	 * retail values; verify against the 3.19 zombie_melee weapon before shipping. */
	eye = self.origin + ( 0, 0, 56 );
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( !is_player_valid( p ) || is_true( p.ignoreme ) )
			continue;
		if ( abs( self.origin[ 2 ] - p.origin[ 2 ] ) > 48 )
			continue;
		to_p = p.origin - self.origin;
		dist_sq = to_p[ 0 ] * to_p[ 0 ] + to_p[ 1 ] * to_p[ 1 ];
		if ( dist_sq > 84 * 84 )
			continue;
		if ( dist_sq > 1 && ( to_p[ 0 ] * forward[ 0 ] + to_p[ 1 ] * forward[ 1 ] ) <= 0 )
			continue;
		if ( !sightTracePassed( eye, p.origin + ( 0, 0, 48 ), false, self ) )
			continue;
		p doDamage( 50, self.origin, self );
		return;
	}
}

// T5 :960 do_a_taunt.
do_a_taunt( keep_scripted )
{
	// T5 :424 ends on "death" only; see zombie_tear_notetracks.
	self endon( "death" );

	if ( !is_true( self.has_legs ) )
		return;

	pool = level._zombie_board_taunt[ self.animname ];
	if ( !isDefined( pool ) || pool.size < 1 )
		return;

	taunt = pool[ randomInt( pool.size ) ];

	self play_sound_on_ent( "zombie_taunt" );
	// T5 :437 animScripted( "zombie_taunt", self.origin, self.angles, anime, "normal", undefined, 1, 0.4 ).
	self animscripted( "tauntanim", self.origin, self.angles, taunt, "normal", %body, self.animplaybackrate, 0.4 );
	// Wait one playback-scaled cycle, bounded even if a repeated clip loses
	// its end notify. Keep animation ownership between boards so the native
	// idle/move selector cannot insert a pose before the next tear.
	self maps\mp\animscripts\zombie_shared::DoNoteTracksForTime( getAnimLength( taunt ) / self.animplaybackrate, "tauntanim" );
	if ( !is_true( keep_scripted ) )
		self stopanimscripted();
}

// The seeker's barrier test.  T5 reaches tear_into_building from find_flesh
// when the pathfinder reports the zombie's route is blocked by an
// exterior_goal node. Proximity alone is insufficient: Factory's open yards
// put several unrelated windows beside the chase. With a player target, only
// consider a window that the segment to that player actually crosses.
nearest_blocking_barrier( player )
{
	if ( !isDefined( level.exterior_goals ) )
		return undefined;

	best = undefined;
	best_dist = 0;

	for ( i = 0; i < level.exterior_goals.size; i++ )
	{
		node = level.exterior_goals[ i ];
		if ( !isDefined( node ) || !isDefined( node.target ) )
			continue;
		if ( isDefined( node.script_noteworthy ) && node.script_noteworthy == "no_blocker" )
			continue;
		if ( !maps\mp\gametypes\_zombiemode_zone_manager::entrance_available( node ) )
			continue;

		if ( !isDefined( node.barrier_chunks ) || node.barrier_chunks.size < 1 )
			continue;

		if ( !isDefined( node.attack_spots ) || node.attack_spots.size < 1 )
			continue;

		if ( all_chunks_destroyed( node.barrier_chunks ) )
			continue;

		// A nearby window is an obstacle only on its exterior side. Once an
		// actor has climbed inside, claiming another window's outdoor tear
		// spot sends it back through intact boards and suspends the chase.
		// Keep the plane at the authored board position while torn boards
		// fly or repaired boards return. Missing angles use the exterior
		// goal -> original board direction; height never changes the side.
		chunk = get_closest( node.origin, node.barrier_chunks );
		if ( isDefined( chunk ) )
		{
			board_origin = chunk.origin;
			if ( isDefined( chunk.og_origin ) )
				board_origin = chunk.og_origin;
			forward = board_origin - node.origin;
			if ( isDefined( node.angles ) )
				forward = anglesToForward( node.angles );
			offset = self.origin - board_origin;
			if ( offset[ 0 ] * forward[ 0 ] + offset[ 1 ] * forward[ 1 ] >= 0 )
				continue;
			if ( isDefined( player ) && !self barrier_between_player( node, board_origin, forward, player ) )
				continue;
		}
		// An upstairs window can be within 256 units in 3D of a zombie
		// downstairs, yet none of its attack spots is reachable from this
		// floor.  Prototype traces showed that selection leaves the actor
		// stopped below the window with no path to its attack spot.
		delta_z = node.origin[ 2 ] - self.origin[ 2 ];
		if ( delta_z > 64 || delta_z < -64 )
			continue;

		d = distanceSquared( self.origin, node.origin );
		if ( d > 65536 )
			continue;

		if ( !isDefined( best ) || d < best_dist )
		{
			best = node;
			best_dist = d;
		}
	}

	return best;
}

barrier_between_player( node, board_origin, forward, player )
{
	outside = self.origin - board_origin;
	inside = player.origin - board_origin;
	from_side = outside[ 0 ] * forward[ 0 ] + outside[ 1 ] * forward[ 1 ];
	to_side = inside[ 0 ] * forward[ 0 ] + inside[ 1 ] * forward[ 1 ];
	if ( from_side >= 0 || to_side <= 0 )
		return false;

	fraction = ( 0 - from_side ) / ( to_side - from_side );
	crossing = self.origin + ( player.origin - self.origin ) * fraction;
	if ( isDefined( node.clip ) )
	{
		mins = node.clip getAbsMins();
		maxs = node.clip getAbsMaxs();
		// Include the native actor's 15-unit capsule beside the opening.
		return crossing[ 0 ] >= mins[ 0 ] - 15 && crossing[ 0 ] <= maxs[ 0 ] + 15 &&
			crossing[ 1 ] >= mins[ 1 ] - 15 && crossing[ 1 ] <= maxs[ 1 ] + 15;
	}

	// A map without a clip still has the three tear spots, 28 units apart,
	// and their 36-unit reach to the boards.
	delta = crossing - board_origin;
	return delta[ 0 ] * delta[ 0 ] + delta[ 1 ] * delta[ 1 ] <= 64 * 64;
}
