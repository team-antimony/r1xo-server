// Clean-room ZM actor spawner, round budget invariants, and chase AI for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_zones;
#include maps\mp\gametypes\_zm_score;

init_spawner()
{
	level.zm_active_zombies = [];
	level.zm_total_to_spawn = 0;
	level.zm_round_spawned = 0;
	level.zm_round_killed = 0;
	level.zm_round_spawner_finished = false;
	level.zm_zombie_health = int( zm_get_var( "zombie_health_start", 100 ) );
	level.zm_insta_kill_active = false;
	level.zm_spawner_ent = spawnactorspawner( "actor_enemy_zombie_zm", ( 0, 0, 0 ) );
	if ( isDefined( level.zm_spawner_ent ) )
	{
		level.zm_spawner_ent setSpawnerTeam( "axis" );
		zm_log( "Zombie spawner entity initialized (actor_enemy_zombie_zm)." );
	}
	else
	{
		zm_log( "WARNING: spawnactorspawner(actor_enemy_zombie_zm) returned undefined." );
	}
}

compute_round_health( roundNum )
{
	base = zm_get_var( "zombie_health_start", 100 );
	inc = zm_get_var( "zombie_health_increase", 15 );
	mult = zm_get_var( "zombie_health_increase_multiplier", 0.05 );
	if ( roundNum <= 1 )
	{
		return int( base );
	}
	hp = base;
	for ( r = 2; r <= roundNum; r++ )
	{
		if ( r < 10 )
		{
			hp = hp + inc * r;
		}
		else
		{
			hp = hp * ( 1.0 + mult );
		}
	}
	return int( hp );
}

compute_round_total( roundNum )
{
	players = zm_get_players();
	pCount = players.size;
	if ( pCount < 1 )
	{
		pCount = 1;
	}
	baseMax = int( zm_get_var( "zombie_max_ai", 24 ) );
	perPlayer = int( zm_get_var( "zombie_ai_per_player", 6 ) );
	total = 6 + ( roundNum * 2 ) + ( pCount * perPlayer );
	if ( total > baseMax * 4 )
	{
		total = baseMax * 4;
	}
	return total;
}

get_alive_zombie_count()
{
	alive = [];
	for ( i = 0; i < level.zm_active_zombies.size; i++ )
	{
		z = level.zm_active_zombies[ i ];
		if ( isDefined( z ) && isAlive( z ) )
		{
			alive[ alive.size ] = z;
		}
	}
	level.zm_active_zombies = alive;
	return alive.size;
}

run_round_spawning( roundNum )
{
	level endon( "game_ended" );
	level.zm_round_spawner_finished = false;
	level.zm_round_spawned = 0;
	level.zm_round_killed = 0;
	level.zm_zombie_health = compute_round_health( roundNum );
	level.zm_total_to_spawn = compute_round_total( roundNum );
	maxConcurrent = int( zm_get_var( "zombie_max_ai", 24 ) );
	spawnDelay = zm_get_var( "zombie_spawn_delay", 1.4 );
	if ( spawnDelay > 0.35 )
	{
		spawnDelay = spawnDelay - ( ( roundNum - 1 ) * 0.08 );
		if ( spawnDelay < 0.35 )
		{
			spawnDelay = 0.35;
		}
	}

	zm_log( "Round " + roundNum + " start: total=" + level.zm_total_to_spawn + " hp=" + level.zm_zombie_health + " delay=" + spawnDelay );
	update_round_hud( roundNum, level.zm_total_to_spawn );

	while ( level.zm_round_spawned < level.zm_total_to_spawn )
	{
		aliveCount = get_alive_zombie_count();
		if ( aliveCount >= maxConcurrent )
		{
			wait 0.25;
			continue;
		}
		spawned = spawn_one_zombie( roundNum );
		if ( isDefined( spawned ) )
		{
			level.zm_round_spawned = level.zm_round_spawned + 1;
		}
		remaining = ( level.zm_total_to_spawn - level.zm_round_spawned ) + get_alive_zombie_count();
		update_round_hud( roundNum, remaining );
		wait spawnDelay;
	}

	// INVARIANT: once this flag is set, failsafe kills and external events
	// MUST NOT increment level.zm_total_to_spawn or decrement level.zm_round_spawned.
	level.zm_round_spawner_finished = true;
	zm_log( "Round " + roundNum + " spawner finished: spawned=" + level.zm_round_spawned );
}

wait_for_round_clear( roundNum )
{
	level endon( "game_ended" );
	lastCheck = getTime();
	for ( ;; )
	{
		alive = get_alive_zombie_count();
		remaining = ( level.zm_total_to_spawn - level.zm_round_spawned ) + alive;
		if ( remaining < 0 )
		{
			remaining = 0;
		}
		update_round_hud( roundNum, remaining );
		if ( level.zm_round_spawner_finished && alive == 0 )
		{
			zm_log( "Round " + roundNum + " cleared (killed=" + level.zm_round_killed + ")." );
			return;
		}
		// Optional dev-only cull hook (sv_cheats + zm_dev_kill_round) for automated round-transition testing.
		if ( getDvarInt( "sv_cheats" ) == 1 && getDvarInt( "zm_dev_kill_round" ) == 1 && alive > 0 )
		{
			dev_cull_active_zombies();
		}
		// Safety pulse for stalled failsafes without touching round budget.
		if ( getTime() - lastCheck > 5000 )
		{
			lastCheck = getTime();
			prune_out_of_bounds_zombies();
		}
		wait 0.25;
	}
}

dev_cull_active_zombies()
{
	for ( i = 0; i < level.zm_active_zombies.size; i++ )
	{
		z = level.zm_active_zombies[ i ];
		if ( isDefined( z ) && isAlive( z ) )
		{
			z.zm_bookkeeping_death = true;
			z doDamage( z.health + 1000, z.origin );
		}
	}
}

prune_out_of_bounds_zombies()
{
	for ( i = 0; i < level.zm_active_zombies.size; i++ )
	{
		z = level.zm_active_zombies[ i ];
		if ( !isDefined( z ) || !isAlive( z ) )
		{
			continue;
		}
		if ( z.origin[ 2 ] < -4096 )
		{
			zm_log( "Failsafe culled below-world zombie (no budget mutation)." );
			z.zm_bookkeeping_death = true;
			z doDamage( z.health + 1000, z.origin );
		}
	}
}

spawn_one_zombie( roundNum )
{
	if ( !isDefined( level.zm_spawner_ent ) )
	{
		return undefined;
	}
	pts = get_active_spawner_points();
	if ( pts.size == 0 )
	{
		return undefined;
	}
	pick = pts[ randomInt( pts.size ) ];
	level.zm_spawner_ent.origin = pick.origin + ( 0, 0, 4 );
	if ( isDefined( pick.angles ) )
	{
		level.zm_spawner_ent.angles = pick.angles;
	}
	actor = level.zm_spawner_ent spawnactor();
	if ( !isDefined( actor ) )
	{
		return undefined;
	}
	actor.maxhealth = level.zm_zombie_health;
	actor.health = level.zm_zombie_health;
	actor.zm_round = roundNum;
	actor.zm_bookkeeping_death = false;
	actor.zm_spawn_time = getTime();
	actor.zm_last_pos = actor.origin;
	actor.zm_stuck_time = 0;
	actor.goalradius = 48;
	actor.goalheight = 96;
	actor.meleeattackdist = 64;
	actor.stopanimdistsq = 3600;
	actor setTalkToSpecies( "zombie" );
	if ( roundNum <= 2 )
	{
		actor.zm_speed_tier = "walk";
	}
	else if ( roundNum <= 4 )
	{
		actor.zm_speed_tier = "run";
	}
	else
	{
		actor.zm_speed_tier = "sprint";
	}

	maps\mp\gametypes\_zm_special::apply_special_variant( actor, roundNum );
	level.zm_active_zombies[ level.zm_active_zombies.size ] = actor;
	actor thread zombie_think();
	actor thread zombie_failsafe();
	return actor;
}

zombie_think()
{
	self endon( "death" );
	level endon( "game_ended" );

	for ( ;; )
	{
		attractor = maps\mp\gametypes\_zm_equipment::get_active_attractor( self.origin );
		if ( isDefined( attractor ) )
		{
			self setGoalPos( attractor.origin );
			wait 0.25;
			continue;
		}
		target = zm_get_closest_player( self.origin );
		if ( !isDefined( target ) )
		{
			wait 0.25;
			continue;
		}
		self setGoalPos( target.origin );
		if ( maps\mp\gametypes\_zm_barricades::try_tear_nearby_barricade( self.origin ) )
		{
			wait 1.0;
			continue;
		}
		if ( distanceSquared( self.origin, target.origin ) <= 4900 )
		{
			self try_melee_target();
			wait 1.1;
			continue;
		}
		wait 0.25;
	}
}

try_melee_target()
{
	hit = self melee();
	if ( isDefined( hit ) && isPlayer( hit ) && isAlive( hit ) && !( isDefined( hit.zm_downed ) && hit.zm_downed ) )
	{
		hit doDamage( 45, self.origin, self, self, "MOD_MELEE", "none" );
	}
}

zombie_failsafe()
{
	self endon( "death" );
	level endon( "game_ended" );

	for ( ;; )
	{
		wait 2.0;
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		if ( self.origin[ 2 ] < -4096 )
		{
			self.zm_bookkeeping_death = true;
			self doDamage( self.health + 1000, self.origin );
			return;
		}
		movedSq = distanceSquared( self.origin, self.zm_last_pos );
		if ( movedSq < 100 )
		{
			self.zm_stuck_time = self.zm_stuck_time + 2.0;
			if ( self.zm_stuck_time >= 30.0 )
			{
				// Kill silently without mutating round budget (prevents round-end softlock).
				zm_log( "Failsafe culled stationary zombie (no budget mutation)." );
				self.zm_bookkeeping_death = true;
				self doDamage( self.health + 1000, self.origin );
				return;
			}
		}
		else
		{
			self.zm_last_pos = self.origin;
			self.zm_stuck_time = 0;
		}
	}
}

actor_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return;
	}
	dmg = iDamage;
	if ( isDefined( level.zm_insta_kill_active ) && level.zm_insta_kill_active && isDefined( eAttacker ) && isPlayer( eAttacker ) )
	{
		dmg = self.health + 100;
	}
	else if ( isDefined( sHitLoc ) && ( sHitLoc == "head" || sHitLoc == "helmet" ) )
	{
		dmg = int( dmg * 2.0 );
	}
	willKill = dmg >= self.health;
	if ( isDefined( eAttacker ) && isPlayer( eAttacker ) && !( isDefined( self.zm_bookkeeping_death ) && self.zm_bookkeeping_death ) )
	{
		if ( !willKill )
		{
			eAttacker add_points( int( zm_get_var( "zombie_score_hit", 10 ) ) );
		}
		eAttacker show_hitmarker( willKill );
	}
	self finishActorDamage( eInflictor, eAttacker, dmg, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
	if ( willKill && isDefined( eAttacker ) && isPlayer( eAttacker ) )
	{
		maps\mp\gametypes\_zm_equipment::maybe_chain_tesla( self, eAttacker, sWeapon );
	}
}

actor_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
	level.zm_round_killed = level.zm_round_killed + 1;
	level.zm_active_zombies = zm_load_array_remove( level.zm_active_zombies, self );

	bookkeeping = isDefined( self.zm_bookkeeping_death ) && self.zm_bookkeeping_death;
	if ( !bookkeeping )
	{
		if ( isDefined( eAttacker ) && isPlayer( eAttacker ) )
		{
			pts = int( zm_get_var( "zombie_score_kill", 60 ) );
			if ( isDefined( sHitLoc ) && ( sHitLoc == "head" || sHitLoc == "helmet" ) )
			{
				pts = pts + int( zm_get_var( "zombie_score_bonus_head", 40 ) );
				eAttacker.headshots = eAttacker.headshots + 1;
			}
			else if ( isDefined( sMeansOfDeath ) && sMeansOfDeath == "MOD_MELEE" )
			{
				pts = pts + int( zm_get_var( "zombie_score_bonus_melee", 70 ) );
			}
			eAttacker.kills = eAttacker.kills + 1;
			eAttacker.pers["kills"] = eAttacker.kills;
			eAttacker add_points( pts );
		}
		maps\mp\gametypes\_zm_world::maybe_drop_powerup( self.origin );
	}
}
