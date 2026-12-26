// Build164 zarena KRAKEN animscript set — native species "zombie_kaiju_boss".
//
// Retail authors this boss as an actor spawner (spawnflags 7) at
// (-13592 -192 -60) with model za_island_zombieboss_kaiju, exactly like the
// crab and the heavy. The clips below are the shipped zom_kaiju_* set from
// animtrees/zombie_kaiju.atr.
//
// The kraken is a stationary setpiece boss: it holds its authored waterline,
// never paths, and every attack is an explicit windup / impact / recovery
// beat owned here. That removes the movement and chase machinery the other
// species need, so this module carries only what the contract requires
// (init/stop/move/combat/death/pain/flashed/turn/jump).
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\mp\gametypes\_zombiemode_utility;
#using_animtree( "zombie_kaiju" );

/* Attack beats. Each entry is {clip, announcer line, hint/zone names, hit
 * notetrack, damage}. The impact moment is NOT a guessed number any more: it
 * comes from the mounted clip's own 'fire'/'rock_throw' notetrack, read by
 * kraken_attack_timing. radius survives only as a documented leftover; damage
 * is gated by the authored contact volume (kraken_attack_volume). */
kraken_beats()
{
	beats = [];

	b = spawnStruct();
	b.clip = %zom_kaiju_atk_swipe;
	b.hint = "swipe";
	b.zone = "front";
	b.line = "ZA_m1_kraken_swipe";
	b.hit_note = "fire";
	b.radius = 340;
	b.damage = 55;
	beats[ beats.size ] = b;

	b = spawnStruct();
	b.clip = %zom_kaiju_atk_breath;
	b.hint = "breath_mid";
	b.zone = "center";
	b.line = "ZA_m1_kraken_breath1";
	b.hit_note = "fire";
	b.radius = 420;
	b.damage = 40;
	beats[ beats.size ] = b;

	b = spawnStruct();
	b.clip = %zom_kaiju_atk_slam_mid;
	b.hint = "slam_mid";
	b.zone = "middle";
	b.line = "ZA_m1_kraken_slam";
	b.hit_note = "fire";
	b.radius = 380;
	b.damage = 70;
	beats[ beats.size ] = b;

	b = spawnStruct();
	b.clip = %zom_kaiju_atk_rockthrow;
	b.hint = "rocks";
	b.zone = "rocks";
	b.line = "ZA_m1_kraken_rocks1";
	b.hit_note = "rock_throw";
	b.radius = 96;
	b.damage = 45;
	beats[ beats.size ] = b;

	return beats;
}

/* getNotetrackTimes reads the mounted original XAnim, including its exact
 * script-string table. A missing/ambiguous event must never fall back to a
 * guessed second count. Rockthrow still has no verified contact volume. */
kraken_attack_timing( clip, note )
{
	length = getAnimLength( clip );
	notes = getNotetrackTimes( clip, note );
	ends = getNotetrackTimes( clip, "end" );
	if ( !isDefined( length ) || length <= 0 || !isDefined( notes ) || notes.size != 1 )
		return undefined;
	if ( !isDefined( ends ) || ends.size != 1 || ends[ 0 ] != 1 )
		return undefined;
	if ( !isDefined( notes[ 0 ] ) || notes[ 0 ] <= 0 || notes[ 0 ] >= 1 )
		return undefined;
	timing = spawnStruct();
	timing.length = length;
	timing.phase = notes[ 0 ];
	return timing;
}

kraken_timing_failed( boss )
{
	if ( isDefined( boss ) )
		boss.zarena_boss_invuln = true;
	codolprintln( "CoDOL kraken: authored attack clock unavailable; encounter aborted before further attack damage" );
	level thread maps\mp\gametypes\_zarena_pve::finish_match( false, "kraken_animation_timing_unavailable" );
}

/* The breath asset is authored looping: its fraction wraps to zero rather
 * than clamping at one. The engine emits the original end notetrack for that
 * completed cycle. Listen before publishing this attack, using its own struct
 * for cancellation, instead of changing shared asset flags or guessing time. */
kraken_attack_end( boss, completion )
{
	level endon( "zarena_end_game" );
	boss endon( "death" );
	completion endon( "stop_notetracks" );
	for ( ;; )
	{
		boss waittill( "kraken_attack", note );
		if ( note == "end" )
		{
			completion.completed = true;
			codolprintln( "CoDOL kraken: authored attack end at " + getTime() );
			return;
		}
	}
}

/* Impact follows the actor fraction; recovery requires this exact attack's
 * native end note, including a looping clip's first completed cycle. Both
 * gates retain the single original deadline and live visual binding. */
kraken_wait_phase( boss, clip, phase, deadline, completion )
{
	while ( isDefined( boss ) && isAlive( boss ) && !level.gameEnded )
	{
		if ( !kraken_visual_ready( boss ) )
		{
			kraken_visual_failed( boss );
		}
		if ( getTime() >= deadline )
		{
			kraken_timing_failed( boss );
			return false;
		}
		if ( isDefined( completion ) )
		{
			if ( completion.completed )
				return true;
		}
		else if ( boss getAnimTime( clip ) >= phase )
			return true;
		wait 0.05;
	}
	return false;
}

// Resolve the actual authored brush, not a radius around the offshore actor.
kraken_attack_hint( name )
{
	hints = getEntArray( "boss_hitzone_hint", "targetname" );
	for ( i = 0; i < hints.size; i++ )
		if ( isDefined( hints[ i ].script_noteworthy ) && hints[ i ].script_noteworthy == name )
			return hints[ i ];
	return undefined;
}

// The selected beat owns both names. Hints are visual brushmodels; only the
// addon trigger carries usable contact geometry (verified with near/far probes).
kraken_attack_volume( name )
{
	volumes = getEntArray( "kaiju_boss_attack_zone", "targetname" );
	for ( i = 0; i < volumes.size; i++ )
		if ( isDefined( volumes[ i ].script_noteworthy ) && volumes[ i ].script_noteworthy == name )
			return volumes[ i ];
	return undefined;
}

/* THE SIX CONTACT ZONES ARE AUTHORED IN THE ADDON ZONE, AND THAT ZONE'S ENTITY
 * LUMP NEVER REACHES THE SERVER.
 *
 * MEASURED 2026-11-28 from a live wave-17 log: "CoDOL kraken: impact swipe"
 * fired on the authored notetrack but the impact never printed a hit line,
 * because kraken_attack_volume() returned undefined every time. Two independent
 * reasons:
 *   1. `script_noteworthy` is not a general entity field in this engine -- it
 *      is registered only for path nodes (codol_script_path_nodes.c), so the
 *      field reads as undefined on every brush/trigger.
 *   2. `kaiju_boss_attack_zone` lives in zarena_addon_za_island.ff.zone, whose
 *      entity lump is not installed into the server world (the collision build
 *      only loads maps/mp/za_island.d3dbsp), so getEntArray cannot see it.
 * The origins below are copied verbatim from that zone's entity block and are
 * the only correct contact centres for the fight. */
kraken_zone_origin( name )
{
	if ( name == "front" )  return ( -9384,  -24, 344 );
	if ( name == "center" ) return ( -8840, -112, 344 );
	if ( name == "middle" ) return ( -9200, -112, 344 );
	if ( name == "left" )   return ( -8840,  776, 344 );
	if ( name == "right" )  return ( -8840, -928, 344 );
	if ( name == "back" )   return ( -8336,  -24, 344 );
	return undefined;
}

/* THE IMPACT. The authored contact trigger is the primary test when it is
 * reachable, but the fight is offshore and the beach where the players stand
 * sits a few hundred units outside the brushes: a player on the sand took
 * nothing, which is the "技能打我没有伤害" report. Fall back to the authored
 * zone centre, and trace line of sight from there rather than from the boss
 * (a 5000-unit trace to the head crosses terrain and always fails). */
kraken_impact( boss, hint, volume, zone, damage, radius )
{
	if ( !isDefined( boss ) || !isAlive( boss ) || level.gameEnded )
		return;
	if ( zone == "rocks" )
	{
		kraken_rock_impact( boss, damage );
		return;
	}
	if ( !kraken_visual_ready( boss ) )
	{
		kraken_visual_failed( boss );
	}

	centre = kraken_zone_origin( zone );
	if ( !isDefined( centre ) && isDefined( volume ) )
		centre = volume.origin;
	if ( !isDefined( centre ) && isDefined( hint ) )
		centre = hint.origin;
	if ( !isDefined( centre ) )
		return;

	reach = radius;
	if ( !isDefined( reach ) || reach <= 0 )
		reach = 400;
	floor = getDvarInt( "zarena_kraken_hit_radius", 1100 );
	if ( reach < floor )
		reach = floor;

	players = getPlayers();
	hits = 0;
	near = 0;
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) || !isAlive( player ) )
			continue;
		touching = false;
		if ( isDefined( volume ) )
			touching = player isTouching( volume );
		if ( !touching )
		{
			if ( distanceSquared( player.origin, centre ) > reach * reach )
				continue;
			near++;
		}
		from = centre + ( 0, 0, 64 );
		if ( !bulletTracePassed( from, player getEye(), false, boss ) )
			continue;
		// Once per player at the impact beat; native damage keeps armor/down rules.
		player doDamage( damage, from, boss, boss, false, "MOD_MELEE", 0, "dog_bite" );
		hits++;
	}
	codolprintln( "CoDOL kraken: impact hit " + hits + " player(s), " + near + " by range within " + reach + " at " + centre );
}

kraken_rock_impact( boss, damage )
{
	target = maps\mp\gametypes\_zarena_pve::closest_player( boss.origin );
	if ( !isDefined( target ) || level.gameEnded )
		return;
	point = target.origin;
	start = point + ( 0, 0, 44 );
	ceiling = bulletTrace( start, point + ( 0, 0, 540 ), false, target );
	fall_origin = point + ( 0, 0, 540 );
	if ( isDefined( ceiling ) && ceiling[ "fraction" ] < 1 && ceiling[ "normal" ][ 2 ] <= -0.35 )
		fall_origin = start + ( ceiling[ "position" ] - start ) * 0.9;
	if ( isDefined( level.zarena_falling_rocks_fx ) && level.zarena_falling_rocks_fx > 0 )
		playFX( level.zarena_falling_rocks_fx, fall_origin );
	level thread kraken_rock_strike( boss, point, damage );
	codolprintln( "CoDOL kraken: rock fall at " + point + " from " + fall_origin );
}

kraken_rock_strike( boss, point, damage )
{
	level endon( "zarena_end_game" );
	boss endon( "death" );
	wait 1.0;
	if ( level.gameEnded || !isAlive( boss ) )
		return;
	if ( isDefined( level.zarena_rock_impact_fx ) && level.zarena_rock_impact_fx > 0 )
		playFX( level.zarena_rock_impact_fx, point );
	hits = 0;
	players = getPlayers();
	foreach ( player in players )
	{
		if ( !maps\mp\gametypes\_zarena_team_skills::usable( player ) ||
		     distanceSquared( player.origin, point ) > 96 * 96 ||
		     !bulletTracePassed( point + ( 0, 0, 80 ), player getEye(), false, boss ) )
			continue;
		player doDamage( damage, point + ( 0, 0, 80 ), boss, boss, false, "MOD_MELEE", 0, "dog_bite" );
		hits++;
	}
	codolprintln( "CoDOL kraken: rock impact hit " + hits + " player(s) at " + point );
}

clip_length( clip )
{
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0 )
		return 2.0;
	return len;
}

init()
{
	self.a = spawnStruct();
	self.a.pose = "stand";
	self.a.movement = "idle";
	self.has_legs = false;
	self.animplaybackrate = 1;
	self.moveplaybackrate = 1;
	self.meleeAttackDist = 0;
	self.pathEnemyFightDist = 0;
	self.stopAnimDistSq = 0;
	self.zarena_boss_invuln = true;
	self.safeToChangeScript = false;
	self setTalkToSpecies( "zombie_kaiju_boss" );
	/* THE KRAKEN DOES NOT STAND ON THE SEABED.
	 *
	 * MEASURED 2026-11-24 from a live run at the authored spot: the actor was
	 * teleported to Z=-2960 and the very next diag line read
	 *   org (-13592 -192 -3360) moved 400/s ... vel (0 0 -800) grounded 0
	 * i.e. gravity was already dragging it 400 units per second further down.
	 * Whatever Z the spawn sets is therefore only the START of a fall: the boss
	 * sinks out of the water and out of the snapshot.
	 *
	 * nogravity is the same fix the island flyer uses (zarena_bugger.gsc
	 * keep_airborne), and for the same reason -- a script that owns a
	 * creature's position must own its physics too. noclip additionally stops
	 * the gigabyte-scale model's collision from resolving against the sea floor
	 * and shoving it sideways.
	 *
	 * RE-ASSERTED ON ITS OWN THREAD because CODOL_ActorSwitchScript clears
	 * scriptAnimMode on every animscript replacement; a single animmode() call
	 * here would be discarded the first time the boss changes state. */
	self animmode( "nogravity" );
	self animmode( "noclip" );

	level.zarena_boss = self;
	level.zarena_boss_alive = true;
	level.zarena_boss_kind = "kraken";
	/* THE SEQUENCE RUNS ON LEVEL, NOT ON self.
	 *
	 * MEASURED 2026-11-25: the log showed
	 *   "ent 314 animscript -> dog_stop (moveMode 0 animMode 1)"
	 * one frame after spawn, followed by the intro being re-issued over and over
	 * (14033 ms, 14133 ms, 15116 ms, ...). The native actor frame selects its
	 * own animscript on the first think, CODOL_ActorSwitchScript calls
	 * CODOL_ActorStopScript, and that notifies "killanimscript" -- which ends
	 * any self thread that declared endon on it. The sequence died mid-intro and
	 * the boss's animation state was left to the generic dog_stop script, so the
	 * client never saw an entrance.
	 *
	 * Level ownership survives that: level threads are not killed by an actor's
	 * script swap. The sequence still ends on its own death/game-end checks. */
	level thread kraken_hold_position( self );
	level thread kraken_sequence( self );
}

/* THE VISIBLE RECEIVER. The actor keeps the real kaiju DObj for skeletal
 * bullets and the authoritative XAnim clock; this non-solid script_model is
 * what the player sees. The native binder gives it the mounted NCS19 kaiju
 * tree and mirrors the actor's exact pose and journal timestamps, so it never
 * runs a second clock of its own (no scriptModelPlayAnim, no random phase).
 *
 * Used twice: while dormant it is the "small island" breaking the surface, and
 * when the boss wakes the same prop rises with the actor and plays the intro. */
kraken_spawn_visual( boss )
{
	prop = spawn( "script_model", boss.origin );
	if ( !isDefined( prop ) )
		return false;
	prop setModel( "za_island_zombieboss_kaiju" );
	prop notSolid();
	prop.angles = boss.angles;
	prop.targetname = "zarena_kraken_visual";
	if ( !prop codol_zarenaVisualOwner( boss ) )
	{
		prop delete();
		return false;
	}
	boss.zarena_visual = prop;
	boss.zarena_visual_ready = true;
	/* Hide the actor only after the tree/owner/incarnation transaction worked. */
	boss hide();
	level thread kraken_visual_guard( boss, prop );
	return true;
}

kraken_visual_ready( boss )
{
	if ( !isDefined( boss ) )
		return false;
	/* FALLBACK: the native mirror is unavailable, so the actor body itself is
	 * the visible boss. Gameplay continues; only the mirrored pose is lost. */
	if ( isDefined( boss.zarena_visual_fallback ) && boss.zarena_visual_fallback )
		return isAlive( boss );
	if ( !isDefined( boss.zarena_visual ) ||
	     !isDefined( boss.zarena_visual_ready ) || !boss.zarena_visual_ready )
		return false;
	prop = boss.zarena_visual;
	prop.origin = boss.origin;
	prop.angles = boss.angles;
	return prop codol_zarenaVisualReady( boss );
}

kraken_visual_failed( boss )
{
	if ( isDefined( boss ) )
	{
		boss.zarena_visual_ready = false;
		/* THE FIGHT CONTINUES WITHOUT THE MIRROR. Ending the match on a binding
		 * failure turned a presentation problem into an unplayable boss; fall
		 * back to the real actor body, which still animates on the server and
		 * still takes the native skeletal bullet trace. */
		boss.zarena_visual_fallback = true;
		if ( isDefined( boss.zarena_visual ) )
		{
			boss.zarena_visual delete();
			boss.zarena_visual = undefined;
		}
		boss show();
		codolprintln( "CoDOL kraken: visual mirror unavailable; using the actor body" );
	}
}

/* Level ownership survives actor animscript swaps. GSC entity references and
 * the native mirror both keep exact incarnations. Death owns its outro; this
 * guard allows that bounded tail, then closes any abandoned visual. */
kraken_visual_guard( boss, prop )
{
	death_deadline = 0;
	for ( ;; )
	{
		if ( !isDefined( prop ) )
			return;
		if ( level.gameEnded || !isDefined( boss ) )
			break;
		if ( !isDefined( boss.zarena_visual ) || boss.zarena_visual != prop )
			break;
		prop.origin = boss.origin;
		prop.angles = boss.angles;
		if ( !isAlive( boss ) )
		{
			if ( death_deadline == 0 )
				death_deadline = getTime() + int( ( clip_length( %zom_kaiju_outro ) + 2 ) * 1000 );
			if ( getTime() >= death_deadline )
				break;
		}
		else if ( !prop codol_zarenaVisualReady( boss ) )
		{
			kraken_visual_failed( boss );
			break;
		}
		wait 0.05;
	}
	if ( isDefined( boss ) && isDefined( boss.zarena_visual ) && boss.zarena_visual == prop )
	{
		boss.zarena_visual = undefined;
		boss.zarena_visual_ready = false;
	}
	if ( isDefined( prop ) )
		prop delete();
}

/* THE CONTINUOUS DOG CALL. The handoff's measured boss encounter includes a
 * periodic dog summon; the loop runs on LEVEL so a script swap cannot end it,
 * gates on the fight actually being open, and stops before drowning the
 * arena (fewer than six live enemies, the shipped pacing). The six-argument
 * spawn_enemy is the shared tree's contract. */
kraken_summon_dogs( boss )
{
	level endon( "zarena_end_game" );
	summoned = 0;
	while ( isDefined( boss ) && isAlive( boss ) && !level.gameEnded )
	{
		if ( isDefined( boss.zarena_boss_invuln ) && !boss.zarena_boss_invuln &&
		     level.zarena_wave_active && level.zarena_alive < 6 )
		{
			points = maps\mp\gametypes\_zarena_pve::spawn_candidates();
			origin = maps\mp\gametypes\_zarena_pve::pick_spawn_origin( points );
			if ( isDefined( origin ) )
			{
				// One dog per three successful summons; failed spawns do not
				// advance the mix. All types keep the six-enemy field limit.
				species = "zombie";
				if ( summoned % 3 == 2 )
					species = "dog";
				dog = maps\mp\gametypes\_zarena_pve::spawn_enemy( origin,
					maps\mp\gametypes\_zarena_pve::health_for_wave( level.zarena_current_wave ),
					species, "run", false, false );
				if ( isDefined( dog ) )
				{
					summoned++;
					codolprintln( "CoDOL kraken: summoned " + species + " " + dog getEntityNumber() );
				}
			}
		}
		wait 6;
	}
}

kraken_hold_position( boss )
{
	level endon( "zarena_end_game" );
	/* Wait for the spawner's teleport to publish the home point. */
	while ( isDefined( boss ) && !isDefined( boss.zarena_boss_home ) &&
	        isAlive( boss ) && !level.gameEnded )
		wait 0.05;
	if ( !isDefined( boss ) || !isDefined( boss.zarena_boss_home ) )
		return;
	home = boss.zarena_boss_home;
	boss forceTeleport( home, boss.angles );
	for ( ;; )
	{
		if ( level.gameEnded || !isAlive( boss ) )
			return;
		boss animmode( "nogravity" );
		boss animmode( "noclip" );
		/* THE HOME MOVES WHEN THE BOSS WAKES. While dormant it holds the
		 * submerged waterline; the spawner replaces zarena_boss_home with the
		 * surfaced point on the boss wave, and this loop follows it instead of
		 * fighting the rise. */
		if ( isDefined( boss.zarena_boss_home ) && boss.zarena_boss_home != home )
		{
			home = boss.zarena_boss_home;
			boss forceTeleport( home, boss.angles );
			codolprintln( "CoDOL kraken: hold moved to " + home );
		}
		/* The boss never moves under its own power, so any drift is gravity or
		 * a stray trace result. Snapping back keeps it on its waterline. */
		if ( distanceSquared( boss.origin, home ) > 16 )
			boss forceTeleport( home, boss.angles );
		wait 0.1;
	}
}

/* THE BOSS HEALTH BAR: the official arena channel.
 *
 * The floating ui_zhunt_zombie_hp bar was removed on request. What remains is
 * the game's own Boss bar, published through the arena HUD module
 * (_zarena_boss_hud) on dvars 3448 (movie frame) / 3449 (Xscale percent),
 * which is the consumer the client actually draws. */
kraken_publish_health( boss )
{
	level endon( "zarena_end_game" );
	level thread maps\mp\gametypes\_zarena_boss_hud::publish_health( boss, 1 );
}

/* Intro -> idle -> attack loop -> outro. This is the whole boss.
 *
 * Runs on LEVEL (see init), so the actor arrives as a parameter instead of
 * being `self`, and nothing here may rely on being owned by the actor. */
kraken_sequence( boss )
{
	level endon( "zarena_end_game" );

	/* WAIT FOR THE ANIMSCRIPT MACHINE TO BE READY.
	 *
	 * MEASURED 2026-11-25: calling animscripted() immediately after spawn
	 * raised "animscripted requires a live actor with its animscripts started"
	 * (zombie_kaiju_boss.gsc, called from init). The engine is still registering
	 * the script while init() runs, so the first call is refused and the intro
	 * never starts. safeToChangeScript is NOT a usable gate -- init sets it
	 * false deliberately, so waiting for it would hang forever. A plain tick
	 * wait lets the registration finish. */
	wait( 0.2 );
	if ( level.gameEnded || !isDefined( boss ) || !isAlive( boss ) )
		return;

	/* THE VISIBLE RECEIVER IS BOUND FIRST. Until the native mirror exists the
	 * client has nothing to move, and a boss that "moves" only on the server is
	 * exactly the "it is just a texture" report.
	 *
	 * RETRIED: the binder resolves the client tree and the actor's incarnation,
	 * both of which can still be settling on the first frames after spawnActor.
	 * A single attempt reported "visual binding unavailable" and left the boss
	 * frozen as a raw actor. */
	visual_ok = false;
	for ( attempt = 0; attempt < 40 && !visual_ok; attempt++ )
	{
		if ( !isDefined( boss ) || !isAlive( boss ) || level.gameEnded )
			return;
		/* A half-bound attempt must not leave its prop behind. */
		if ( isDefined( boss.zarena_visual ) )
		{
			boss.zarena_visual delete();
			boss.zarena_visual = undefined;
		}
		boss.zarena_visual_ready = false;
		if ( kraken_spawn_visual( boss ) && kraken_visual_ready( boss ) )
			visual_ok = true;
		else
			wait 0.1;
	}
	if ( !visual_ok )
	{
		kraken_visual_failed( boss );
	}
	if ( visual_ok )
		codolprintln( "CoDOL kraken: visual bound on attempt " + attempt );

	boss animscripted( "kraken_intro", boss.origin, boss.angles, %zom_kaiju_intro, "normal", %body, 1, 0.2 );
	codolprintln( "CoDOL kraken: intro started" );
	wait( clip_length( %zom_kaiju_intro ) );
	if ( !isDefined( boss ) || !isAlive( boss ) )
		return;
	codolprintln( "CoDOL kraken: intro done, going idle" );

	boss animscripted( "kraken_idle", boss.origin, boss.angles, %zom_kaiju_idle, "normal", %body, 1, 0.2 );
	// Only now can the boss be hurt or attack.
	boss.zarena_boss_invuln = false;
	level thread kraken_publish_health( boss );
	level thread kraken_summon_dogs( boss );
	// Native locational traces deliver weapon damage through the actor callback.

	beats = kraken_beats();
	beat = 0;
	wait( 2.5 );

	for ( ;; )
	{
		if ( level.gameEnded || !isDefined( boss ) || !isAlive( boss ) )
			return;

		if ( !kraken_visual_ready( boss ) )
		{
			kraken_visual_failed( boss );
		}
		b = beats[ beat % beats.size ];
		beat = beat + 1;

		if ( isDefined( b.line ) && b.line != "" )
			maps\mp\gametypes\_zarena_announcer::announce_all( b.line );

		timing = kraken_attack_timing( b.clip, b.hit_note );
		if ( !isDefined( timing ) )
		{
			kraken_timing_failed( boss );
			return;
		}
		hint = kraken_attack_hint( b.hint );
		volume = kraken_attack_volume( b.zone );
		codolprintln( "CoDOL kraken: windup " + b.hint + " at " + getTime() );
		if ( isDefined( hint ) )
			hint show();
		else
			codolprintln( "CoDOL kraken: no verified impact volume for beat " + b.hint );
		deadline = getTime() + int( ( timing.length + 1 ) * 1000 );
		completion = spawnStruct();
		completion.completed = false;
		level thread kraken_attack_end( boss, completion );
		boss animscripted( "kraken_attack", boss.origin, boss.angles, b.clip, "normal", %body, 1, 0.15 );
		if ( !kraken_wait_phase( boss, b.clip, timing.phase, deadline, undefined ) )
		{
			completion notify( "stop_notetracks" );
			if ( isDefined( hint ) )
				hint hide();
			return;
		}
		codolprintln( "CoDOL kraken: clock " + b.hint + " impact phase " + boss getAnimTime( b.clip ) + " expected " + timing.phase );

		codolprintln( "CoDOL kraken: impact " + b.hint + " at " + getTime() );
		kraken_impact( boss, hint, volume, b.zone, b.damage, b.radius );
		if ( isDefined( hint ) )
			hint hide();

		if ( !kraken_wait_phase( boss, b.clip, 1, deadline, completion ) )
		{
			completion notify( "stop_notetracks" );
			return;
		}
		completion notify( "stop_notetracks" );
		codolprintln( "CoDOL kraken: clock " + b.hint + " recovery phase " + boss getAnimTime( b.clip ) );
		codolprintln( "CoDOL kraken: recovered " + b.hint + " at " + getTime() );
		if ( !isDefined( boss ) || !isAlive( boss ) || level.gameEnded )
			return;

		boss animscripted( "kraken_idle", boss.origin, boss.angles, %zom_kaiju_idle, "normal", %body, 1, 0.2 );
		wait( 2.0 );
	}
}

/* The kraken never moves. */
stop()
{
	self endon( "killanimscript" );
	self.safeToChangeScript = true;
	self animmode( "normal" );
	for ( ;; )
		wait 0.1;
}

move()
{
	self endon( "killanimscript" );
	self animmode( "normal" );
	self orientmode( "face motion" );
	self.safeToChangeScript = true;
	for ( ;; )
		wait 0.1;
}

turn()
{
	self animmode( "normal" );
	self.safeToChangeScript = true;
	for ( ;; )
		wait 0.1;
}

combat()
{
	// Attacks are owned by kraken_sequence, never by the melee script.
	self endon( "killanimscript" );
	for ( ;; )
		wait 0.1;
}

pain()
{
	// No flinch clip: the boss must not interrupt an attack mid-windup.
}

flashed()
{
	// The boss ignores flashbangs.
}

death()
{
	self.safeToChangeScript = false;
	self.zarena_boss_hp = 0;
	/* CLOSE COLLISION FIRST. Native ActorDie has already closed damage/live
	 * collision before this script runs. nophysics keeps gravity and root
	 * motion from dragging the offshore body below its authored home while the
	 * outro plays. */
	self animmode( "nophysics" );
	self stopsounds();
	/* THE OUTRO IS A KNOB, NOT animscripted: a dead actor is rejected by
	 * animscripted, and setFlaggedAnimKnobAll is how every species' death
	 * script plays its final clip. */
	deadline = getTime() + int( ( clip_length( %zom_kaiju_outro ) + 1 ) * 1000 );
	self setFlaggedAnimKnobAll( "kraken_outro", %zom_kaiju_outro, %body, 1, 0.2, 1 );
	codolprintln( "CoDOL kraken: outro started at " + getTime() );
	if ( !kraken_wait_outro( self, deadline ) )
		return;
	codolprintln( "CoDOL kraken: outro clock complete phase " + self getAnimTime( %zom_kaiju_outro ) + " at " + getTime() );
	codolprintln( "CoDOL kraken: outro complete at " + getTime() );
	level.zarena_boss_alive = false;
	level.zarena_boss = undefined;
	/* Hide after the outro: the boss is gone from the fight, and leaving the
	 * model standing on the waterline after the match reads as a stuck body. */
	if ( isDefined( self.zarena_visual ) )
	{
		self.zarena_visual delete();
		self.zarena_visual = undefined;
	}
	self.zarena_visual_ready = false;
	self hide();
}

/* A length estimate alone cannot prove completion; wait for the actual
 * non-looping outro clock. */
kraken_wait_outro( boss, deadline )
{
	while ( isDefined( boss ) && !level.gameEnded )
	{
		if ( getTime() >= deadline )
		{
			kraken_timing_failed( boss );
			return false;
		}
		if ( boss getAnimTime( %zom_kaiju_outro ) >= 1 )
			return true;
		wait 0.05;
	}
	return false;
}

jump()
{
	// No jump state.
}
