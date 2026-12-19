// Clean-room ZM actor spawner, round budget, and actor lifecycle.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_zones;
#include maps\mp\gametypes\_zm_score;
#include maps\mp\gametypes\_zm_special;

resolve_melee_weapon()
{
	candidates = [];
	candidates[ 0 ] = "zombie_melee";
	candidates[ 1 ] = "dog_bite_zm";
	for ( i = 0; i < candidates.size; i++ )
	{
		name = candidates[ i ];
		precacheItem( name );
		if ( getWeaponIndexFromName( name ) > 0 )
		{
			level.zm_melee_weapon = name;
			zm_log( "zombie melee weapon " + name );
			return name;
		}
	}
	zm_log( "no zombie melee WeaponDef found; zombies cannot damage players" );
	level.zm_melee_weapon = undefined;
	return undefined;
}

init_spawner()
{
	level.zm_zombies = [];
	level.zm_round_budget = 0;
	level.zm_round_spawned = 0;
	level.zm_round_killed = 0;
	level.zombie_total = 0;
	level.zombie_ai_limit = int( zm_get_var( "zombie_max_ai", 24 ) );
	level.zombie_health = int( zm_get_var( "zombie_health_start", 150 ) );
	level.zombie_move_speed = 8;
	level.zm_round_spawner_ready = false;
	level.zm_round_spawner_finished = false;
	level.zm_last_spawn_point = undefined;
	maps\mp\gametypes\_zombie_anims::zombie_anims_init();

	if ( !isDefined( level.zm_melee_weapon ) )
	{
		resolve_melee_weapon();
	}

	level.zm_spawner_ent = spawnactorspawner( "actor_enemy_zombie_zm", ( 0, 0, 0 ) );
	if ( isDefined( level.zm_spawner_ent ) )
	{
		level.zm_spawner_ent setSpawnerTeam( "axis" );
		level.zm_spawner_ent.targetname = "zombie_spawner";
		zm_log( "zombie spawner ready" );
	}
	else
	{
		zm_log( "spawnactorspawner produced no zombie spawner; no enemies this match" );
		level.no_zombies = true;
	}
}

compute_round_health( roundNum )
{
	hp = int( zm_get_var( "zombie_health_start", 150 ) );
	inc = int( zm_get_var( "zombie_health_increase", 100 ) );
	mult = zm_get_var( "zombie_health_increase_multiplier", 0.1 );
	for ( r = 2; r <= roundNum; r++ )
	{
		if ( r >= 10 )
		{
			hp = hp + int( hp * mult );
		}
		else
		{
			hp = hp + inc;
		}
	}
	return hp;
}

default_max_zombie_func( maxNum, roundNum )
{
	if ( roundNum == 1 )
	{
		return int( maxNum * 0.25 );
	}
	if ( roundNum < 3 )
	{
		return int( maxNum * 0.3 );
	}
	if ( roundNum < 4 )
	{
		return int( maxNum * 0.5 );
	}
	if ( roundNum < 5 )
	{
		return int( maxNum * 0.7 );
	}
	if ( roundNum < 6 )
	{
		return int( maxNum * 0.9 );
	}
	return maxNum;
}

compute_round_total( roundNum )
{
	max = int( zm_get_var( "zombie_max_ai", 24 ) );
	perPlayer = int( zm_get_var( "zombie_ai_per_player", 6 ) );
	multiplier = int( roundNum / 5 );
	if ( multiplier < 1 )
	{
		multiplier = 1;
	}
	if ( roundNum >= 10 )
	{
		multiplier = multiplier * ( roundNum * 0.15 );
	}
	playerCount = zm_get_players().size;
	if ( playerCount < 1 )
	{
		playerCount = 1;
	}
	if ( playerCount == 1 )
	{
		max = max + int( 0.5 * perPlayer * multiplier );
	}
	else
	{
		max = max + int( ( playerCount - 1 ) * perPlayer * multiplier );
	}
	total = default_max_zombie_func( max, roundNum );
	if ( total < 1 )
	{
		total = 1;
	}
	return total;
}

get_alive_zombie_count()
{
	alive = [];
	if ( !isDefined( level.zm_zombies ) )
	{
		return 0;
	}
	for ( i = 0; i < level.zm_zombies.size; i++ )
	{
		z = level.zm_zombies[ i ];
		if ( isDefined( z ) && isAlive( z ) )
		{
			alive[ alive.size ] = z;
		}
	}
	level.zm_zombies = alive;
	return alive.size;
}

zombie_count()
{
	return get_alive_zombie_count();
}

pick_spawn_point()
{
	points = get_active_spawner_points();
	if ( points.size < 1 )
	{
		refresh_zones();
		points = get_active_spawner_points();
	}
	if ( points.size < 1 )
	{
		return undefined;
	}
	pick = zm_pick_spawn_near_players( points );
	if ( !isDefined( pick ) )
	{
		pick = points[ randomInt( points.size ) ];
	}
	if ( isDefined( level.zm_last_spawn_point ) && points.size > 1 && pick == level.zm_last_spawn_point )
	{
		pick = points[ randomInt( points.size ) ];
	}
	level.zm_last_spawn_point = pick;
	return pick;
}

zm_pick_spawn_near_players( points )
{
	players = zm_get_valid_players();
	if ( players.size < 1 )
	{
		return undefined;
	}
	dists = [];
	minDist = undefined;
	for ( i = 0; i < points.size; i++ )
	{
		pt = points[ i ];
		if ( !isDefined( pt ) || !isDefined( pt.origin ) )
		{
			continue;
		}
		d = distanceSquared( pt.origin, players[ 0 ].origin );
		dists[ i ] = d;
		if ( !isDefined( minDist ) || d < minDist )
		{
			minDist = d;
		}
	}
	if ( !isDefined( minDist ) )
	{
		return undefined;
	}
	candidates = [];
	limit = minDist + 160000;
	for ( i = 0; i < points.size; i++ )
	{
		if ( isDefined( dists[ i ] ) && dists[ i ] <= limit )
		{
			candidates[ candidates.size ] = points[ i ];
		}
	}
	if ( candidates.size < 1 )
	{
		return undefined;
	}
	return candidates[ randomInt( candidates.size ) ];
}

pick_speed_bucket()
{
	base = level.zombie_move_speed;
	if ( !isDefined( base ) || base < 1 )
	{
		base = 8;
	}
	rand = randomIntRange( base, base + 35 );
	if ( rand <= 35 )
	{
		return "walk";
	}
	if ( rand <= 70 )
	{
		return "run";
	}
	return "sprint";
}

apply_speed( actor, speed )
{
	actor.zombie_move_speed = speed;
	actor.zombie_cached_speed = undefined;
	scale = 0.5;
	if ( speed == "walk" )
	{
		scale = 0.845;
	}
	else if ( speed == "run" )
	{
		scale = 0.63;
	}
	else if ( speed == "sprint" )
	{
		scale = 0.7;
	}
	base = 1.0;
	if ( isDefined( actor.animplaybackrate ) )
	{
		base = actor.animplaybackrate;
	}
	actor.moveplaybackrate = base * ( scale / 0.9 ) * 1.5;
}

spawn_one_zombie( spawnPoint, kind, roundNum )
{
	if ( !isDefined( level.zm_spawner_ent ) )
	{
		return undefined;
	}
	ai = level.zm_spawner_ent spawnActor();
	if ( !isDefined( ai ) )
	{
		return undefined;
	}
	ai hide();
	zm_configure_zombie( ai, spawnPoint, kind, roundNum );
	level.zm_zombies[ level.zm_zombies.size ] = ai;
	ai thread zombie_think();
	ai thread maps\mp\gametypes\_zm_barricades::zombie_enter( spawnPoint );
	return ai;
}

zm_configure_zombie( ai, spawnPoint, kind, roundNum )
{
	origin = spawnPoint.origin;
	angles = ( 0, 0, 0 );
	if ( isDefined( spawnPoint.angles ) )
	{
		angles = spawnPoint.angles;
	}
	ai forceTeleport( origin, angles );
	hp = level.zombie_health;
	if ( kind == "heavy" || kind == "heavy_armed" )
	{
		hp = hp * 8;
	}
	ai.targetname = "zombie";
	ai.animname = "zombie";
	ai.is_zombie = true;
	ai.zm_spawn_point = spawnPoint;
	ai.zm_special_kind = kind;
	ai.zm_spawn_round = roundNum;
	ai.maxhealth = hp;
	ai.health = hp;
	ai.ignoreSuppression = true;
	ai.suppressionThreshold = 1;
	ai.noDodgeMove = true;
	ai.disableArrivals = true;
	ai.disableExits = true;
	ai.grenadeawareness = 0;
	ai.badplaceawareness = 0;
	ai.dropweapon = false;
	ai.allowdeath = true;
	ai.allowpain = true;
	ai.ignoreall = true;
	ai.ignoreme = false;
	if ( isDefined( level.zm_melee_weapon ) )
	{
		ai.aiweapon = level.zm_melee_weapon;
	}
	ai.meleeattackdist = 64;
	ai.pathEnemyFightDist = 64;
	ai.stopanimdistsq = 1024;
	if ( isDefined( ai.has_legs ) )
	{
		ai.has_legs = true;
	}
	zm_apply_heavy_model( ai, kind );
	speed = pick_speed_bucket();
	apply_speed( ai, speed );
	ai.zombie_picked_round = roundNum;
	ai.deathanim = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death" );
	ai show();
}

zm_apply_heavy_model( ai, kind )
{
	if ( kind != "heavy" && kind != "heavy_armed" )
	{
		return;
	}
	if ( !codol_isModelMounted( "c_zom_juggernaut_body_red" ) )
	{
		return;
	}
	ai detachAll();
	ai setModel( "c_zom_juggernaut_body_red" );
	if ( codol_isModelMounted( "c_zom_juggernaut_head_red" ) )
	{
		ai attach( "c_zom_juggernaut_head_red", "", true );
		ai.headModel = "c_zom_juggernaut_head_red";
	}
	ai setModelScale( 1.3 );
}

run_round_spawning( roundNum )
{
	level endon( "game_ended" );
	level.zm_round_spawned = 0;
	level.zm_round_killed = 0;
	level.zm_round_spawner_ready = false;
	level.zm_round_spawner_finished = false;
	level.zombie_health = compute_round_health( roundNum );
	budget = compute_round_total( roundNum );
	level.zm_round_budget = budget;
	level.zombie_total = budget;
	level.zombie_ai_limit = int( zm_get_var( "zombie_max_ai", 24 ) );
	if ( !zm_wait_for_round_spawners( roundNum ) )
	{
		level.zm_round_spawner_finished = true;
		return;
	}
	spawnDelay = zm_get_var( "zombie_spawn_delay", 2.0 );
	zm_log( "round " + roundNum + " start: budget=" + budget + " health=" + level.zombie_health + " delay=" + spawnDelay );
	zm_spawn_round_loop( roundNum, spawnDelay );
	level.zm_round_spawner_finished = true;
	zm_log( "round " + roundNum + " spawner finished: spawned=" + level.zm_round_spawned );
}

zm_wait_for_round_spawners( roundNum )
{
	if ( isDefined( level.no_zombies ) && level.no_zombies )
	{
		zm_log( "no zombie spawner; round " + roundNum + " cannot spawn" );
		return false;
	}
	for ( waitTry = 0; waitTry < 100 && get_active_spawner_points().size < 1; waitTry++ )
	{
		refresh_zones();
		if ( get_active_spawner_points().size > 0 )
		{
			break;
		}
		wait( 0.1 );
	}
	if ( get_active_spawner_points().size < 1 )
	{
		zm_log( "no active spawners on round " + roundNum );
		return false;
	}
	level.zm_round_spawner_ready = true;
	return true;
}

zm_spawn_round_loop( roundNum, spawnDelay )
{
	while ( level.zombie_total > 0 )
	{
		while ( get_alive_zombie_count() >= level.zombie_ai_limit )
		{
			wait( 0.1 );
		}
		spawnPoint = pick_spawn_point();
		if ( !isDefined( spawnPoint ) )
		{
			wait( 0.5 );
			continue;
		}
		kind = maps\mp\gametypes\_zm_special::round_kind( roundNum, level.zm_round_spawned );
		ai = spawn_one_zombie( spawnPoint, kind, roundNum );
		if ( isDefined( ai ) )
		{
			level.zombie_total = level.zombie_total - 1;
			level.zm_round_spawned = level.zm_round_spawned + 1;
			zm_log_first_spawn( roundNum, ai );
		}
		if ( spawnDelay > 0 )
		{
			wait( spawnDelay );
		}
	}
}

zm_log_first_spawn( roundNum, ai )
{
	if ( isDefined( level.zm_first_spawn_logged ) && level.zm_first_spawn_logged == roundNum )
	{
		return;
	}
	level.zm_first_spawn_logged = roundNum;
	zm_log( "round " + roundNum + " first zombie ent " + ai getEntityNumber() + " at " + ai.origin + " hp " + ai.health );
}

zombie_think()
{
	self endon( "death" );
	level endon( "game_ended" );
	for ( ;; )
	{
		wait( 0.5 );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		if ( self.zombie_picked_round != level.round_number )
		{
			speed = pick_speed_bucket();
			apply_speed( self, speed );
			self.zombie_picked_round = level.round_number;
		}
		if ( self.origin[ 2 ] < zm_get_var( "below_world_check", -1000 ) )
		{
			self.zm_bookkeeping_death = true;
			self doDamage( self.health + 1000, self.origin );
			return;
		}
		if ( !isDefined( self.enemy ) && ( !isDefined( self.ignoreall ) || !self.ignoreall ) )
		{
			p = zm_get_closest_player( self.origin );
			if ( isDefined( p ) )
			{
				self setGoalPos( p.origin );
			}
		}
	}
}

actor_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( !isDefined( self ) || !isAlive( self ) || iDamage <= 0 )
	{
		return;
	}
	attacker = eAttacker;
	if ( isDefined( attacker ) && !isPlayer( attacker ) && isDefined( attacker.owner ) && isPlayer( attacker.owner ) )
	{
		attacker = attacker.owner;
	}
	dmg = iDamage;
	mod = sMeansOfDeath;
	if ( mod == "MOD_RIFLE_BULLET" || mod == "MOD_PISTOL_BULLET" || mod == "MOD_HEAD_SHOT" )
	{
		if ( sHitLoc == "head" || sHitLoc == "helmet" )
		{
			dmg = int( dmg * 1.2 );
			mod = "MOD_HEAD_SHOT";
		}
		else if ( sHitLoc == "left_arm_upper" || sHitLoc == "right_arm_upper" || sHitLoc == "left_arm_lower" || sHitLoc == "right_arm_lower" || sHitLoc == "left_leg_upper" || sHitLoc == "right_leg_upper" || sHitLoc == "left_leg_lower" || sHitLoc == "right_leg_lower" )
		{
			dmg = int( dmg * 0.7 );
		}
	}
	if ( isDefined( level.zm_insta_kill_active ) && level.zm_insta_kill_active && isPlayer( attacker ) )
	{
		dmg = self.health + 100;
	}
	if ( isDefined( sWeapon ) && maps\mp\gametypes\_zm_weapons::is_upgraded_weapon( sWeapon ) )
	{
		dmg = int( dmg * 1.2 );
	}
	if ( isPlayer( attacker ) && !( isDefined( self.zm_bookkeeping_death ) && self.zm_bookkeeping_death ) )
	{
		attacker maps\mp\gametypes\_zm_score::add_damage_energy( dmg );
		attacker maps\mp\gametypes\_zm_score::add_points( int( zm_get_var( "zombie_score_damage_normal", 10 ) ) );
		attacker show_hitmarker( false );
	}
	self finishActorDamage( eInflictor, eAttacker, dmg, iDFlags, mod, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

actor_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
	level.zm_round_killed = level.zm_round_killed + 1;
	level.zm_zombies = zm_load_array_remove( level.zm_zombies, self );
	maps\mp\gametypes\_zm_special::on_actor_killed( self );

	bookkeeping = isDefined( self.zm_bookkeeping_death ) && self.zm_bookkeeping_death;
	if ( bookkeeping )
	{
		return;
	}
	attacker = eAttacker;
	if ( isDefined( attacker ) && !isPlayer( attacker ) && isDefined( attacker.owner ) && isPlayer( attacker.owner ) )
	{
		attacker = attacker.owner;
	}
	if ( isPlayer( attacker ) )
	{
		pts = int( zm_get_var( "zombie_score_kill_1player", 50 ) );
		if ( sMeansOfDeath == "MOD_MELEE" )
		{
			pts = pts + int( zm_get_var( "zombie_score_bonus_melee", 80 ) );
		}
		else if ( sHitLoc == "head" || sHitLoc == "helmet" )
		{
			pts = pts + int( zm_get_var( "zombie_score_bonus_head", 50 ) );
			attacker.headshots = attacker.headshots + 1;
		}
		else if ( sHitLoc == "neck" )
		{
			pts = pts + int( zm_get_var( "zombie_score_bonus_neck", 20 ) );
		}
		attacker maps\mp\gametypes\_zm_score::add_points( pts );
		attacker show_hitmarker( true );
		if ( !isDefined( attacker.kills ) )
		{
			attacker.kills = 0;
		}
		attacker.kills = attacker.kills + 1;
		if ( isDefined( attacker.pers ) )
		{
			attacker.pers[ "kills" ] = attacker.kills;
			attacker.pers[ "score" ] = attacker.score;
		}
	}
	maps\mp\gametypes\_zm_world::maybe_drop_powerup( self.origin );
	level notify( "zombie_killed", self, attacker );
}

clear_zombies()
{
	if ( !isDefined( level.zm_zombies ) )
	{
		return;
	}
	for ( i = 0; i < level.zm_zombies.size; i++ )
	{
		z = level.zm_zombies[ i ];
		if ( isDefined( z ) && isAlive( z ) )
		{
			z.zm_bookkeeping_death = true;
			z doDamage( z.health + 1000, z.origin );
		}
	}
	level.zm_zombies = [];
}
