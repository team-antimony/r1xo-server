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
	level.zm_sever_fx = loadFx( "misc/fx_zombie_bloodspurt_codo" );
	level.zm_eye_fx = [];
	level.zm_eye_fx[ "blue" ] = loadFx( "maps/zombie/zm_eye_lensflare_blue" );
	level.zm_eye_fx[ "yellow" ] = loadFx( "maps/zombie/zm_eye_lensflare_yellow" );
	level.zm_eye_fx[ "orange" ] = loadFx( "maps/zombie/zm_eye_lensflare_orange" );
	level.zm_eye_fx[ "red" ] = loadFx( "maps/zombie/zm_eye_lensflare_red" );
	maps\mp\gametypes\_zombie_anims::zombie_anims_init();

	if ( !isDefined( level.zm_melee_weapon ) )
	{
		resolve_melee_weapon();
	}

	level.zm_spawner_ent = spawnActorSpawner( "actor_enemy_zombie_zm", ( 0, 0, 0 ) );
	if ( isDefined( level.zm_spawner_ent ) )
	{
		level.zm_spawner_ent setSpawnerTeam( "axis" );
		level.zm_spawner_ent.targetname = "zombie_spawner";
		zm_log( "zombie spawner ready" );
	}
	else
	{
		zm_log( "spawnActorSpawner produced no zombie spawner; no enemies this match" );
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

compute_active_ai_limit( roundNum )
{
	maxAi = int( zm_get_var( "zombie_max_ai", 24 ) );
	if ( maxAi > 24 )
	{
		maxAi = 24;
	}
	diff = 0;
	if ( isDefined( level.zm_difficulty ) )
	{
		diff = level.zm_difficulty;
	}
	if ( diff >= 2 )
	{
		lim = default_max_zombie_func( maxAi, roundNum );
		if ( lim < 4 )
		{
			lim = 4;
		}
		return lim;
	}
	playerCount = zm_get_players().size;
	if ( playerCount < 1 )
	{
		playerCount = 1;
	}
	baseCap = 4 + ( roundNum - 1 ) * 2;
	if ( diff == 1 )
	{
		baseCap = baseCap + 2;
	}
	limit = baseCap + ( playerCount - 1 ) * 2;
	ceiling = 18;
	if ( diff == 1 )
	{
		ceiling = 20;
	}
	ceiling = ceiling + ( playerCount - 1 ) * 2;
	if ( ceiling > maxAi )
	{
		ceiling = maxAi;
	}
	if ( limit > ceiling )
	{
		limit = ceiling;
	}
	if ( limit < 4 )
	{
		limit = 4;
	}
	return limit;
}

compute_round_total( roundNum )
{
	max = int( zm_get_var( "zombie_max_ai", 24 ) );
	if ( max > 24 )
	{
		max = 24;
	}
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

// BO:CW pacing curve (zm_round_logic.gsc): player-count multipliers + 0.95^round decay, floor 0.1s.
bocw_spawn_delay( roundNum )
{
	base = zm_get_var( "zombie_spawn_delay_base", zm_get_var( "zombie_spawn_delay", 2.0 ) );
	if ( !isDefined( level.zm_spawn_delay_base ) )
	{
		level.zm_spawn_delay_base = base;
	}
	base = level.zm_spawn_delay_base;
	if ( isDefined( level.zm_difficulty ) && level.zm_difficulty == 0 && base < 2.0 )
	{
		base = 2.0;
	}
	pCount = zm_get_players().size;
	mult = 1.0;
	if ( pCount == 2 )
	{
		mult = 0.75;
	}
	else if ( pCount == 3 )
	{
		mult = 0.445;
	}
	else if ( pCount == 4 )
	{
		mult = 0.335;
	}
	else if ( pCount >= 5 )
	{
		mult = 0.275;
	}
	delay = base * mult;
	for ( r = 1; r < roundNum; r++ )
	{
		delay = delay * 0.95;
		if ( delay <= 0.1 )
		{
			return 0.1;
		}
	}
	return delay;
}

zm_min_barrier_dist( origin )
{
	if ( !isDefined( level.zm_barriers ) || level.zm_barriers.size < 1 )
	{
		return 9999;
	}
	bestSq = 999999999;
	for ( i = 0; i < level.zm_barriers.size; i++ )
	{
		dSq = distanceSquared( origin, level.zm_barriers[ i ].origin );
		if ( dSq < bestSq )
		{
			bestSq = dSq;
		}
	}
	return sqrt( bestSq );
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
	// Prefer outer retail 3.19 spawners well back from exterior_goal windows (>= 250u).
	outer = [];
	for ( i = 0; i < points.size; i++ )
	{
		if ( zm_min_barrier_dist( points[ i ].origin ) >= 250 )
		{
			outer[ outer.size ] = points[ i ];
		}
	}
	pool = points;
	if ( outer.size > 0 )
	{
		pool = outer;
	}
	pick = zm_pick_spawn_far_from_windows( pool );
	if ( !isDefined( pick ) )
	{
		pick = pool[ randomInt( pool.size ) ];
	}
	if ( isDefined( level.zm_last_spawn_point ) && pool.size > 1 && pick == level.zm_last_spawn_point )
	{
		pick = pool[ randomInt( pool.size ) ];
	}
	level.zm_last_spawn_point = pick;
	return pick;
}

zm_pick_spawn_far_from_windows( points )
{
	players = zm_get_valid_players();
	if ( players.size < 1 )
	{
		return points[ randomInt( points.size ) ];
	}
	candidates = [];
	for ( i = 0; i < points.size; i++ )
	{
		pt = points[ i ];
		if ( !isDefined( pt ) || !isDefined( pt.origin ) )
		{
			continue;
		}
		if ( distanceSquared( pt.origin, players[ 0 ].origin ) >= 160000 )
		{
			candidates[ candidates.size ] = pt;
		}
	}
	if ( candidates.size > 0 )
	{
		return candidates[ randomInt( candidates.size ) ];
	}
	return points[ randomInt( points.size ) ];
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
	special = kind == "dog" || kind == "heavy" || kind == "heavy_armed";
	spawner = level.zm_spawner_ent;
	if ( special && isDefined( level.zm_special_spawners ) &&
	     isDefined( level.zm_special_spawners[ kind ] ) )
	{
		spawner = level.zm_special_spawners[ kind ];
	}
	if ( !isDefined( spawner ) )
	{
		return undefined;
	}
	ai = spawner spawnActor();
	if ( !isDefined( ai ) && special )
	{
		ai = level.zm_spawner_ent spawnActor();
	}
	if ( !isDefined( ai ) )
	{
		return undefined;
	}
	ai hide();
	zm_configure_zombie( ai, spawnPoint, kind, roundNum );
	level.zm_zombies[ level.zm_zombies.size ] = ai;
	ai thread zombie_think();
	if ( special )
	{
		ai.goalradius = 32;
		ai.ignoreall = false;
		ai.ignoreme = false;
		ai.safetochangescript = true;
		p = zm_get_closest_player( ai.origin );
		if ( isDefined( p ) )
		{
			ai setGoalPos( p.origin );
		}
		maps\mp\gametypes\_zm_audio::announce_special( kind, roundNum );
	}
	else
	{
		ai thread maps\mp\gametypes\_zm_barricades::zombie_enter( spawnPoint );
	}
	return ai;
}

spawn_final_enemy( kind )
{
	points = get_active_spawner_points();
	if ( !isDefined( points ) || points.size < 1 )
	{
		refresh_zones();
		points = get_active_spawner_points();
	}
	if ( !isDefined( points ) || points.size < 1 )
	{
		return undefined;
	}
	point = points[ randomInt( points.size ) ];
	return spawn_one_zombie( point, kind, level.round_number );
}

zm_configure_actor_identity( ai, spawnPoint, roundNum, hp, special )
{
	ai.targetname = "zombie";
	if ( !special )
	{
		ai.animname = "zombie";
	}
	ai.is_zombie = true;
	ai.zm_spawn_point = spawnPoint;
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
	ai.ignoreall = !special;
	ai.ignoreme = false;
	ai.goalradius = 32;
	ai.meleeattackdist = 64;
	ai.pathEnemyFightDist = 64;
	ai.stopanimdistsq = 1024;
	if ( isDefined( ai.has_legs ) )
	{
		ai.has_legs = true;
	}
}

zm_configure_zombie( ai, spawnPoint, kind, roundNum )
{
	origin = spawnPoint.origin;
	angles = ( 0, 0, 0 );
	if ( isDefined( spawnPoint.angles ) )
	{
		angles = spawnPoint.angles;
	}
	special = kind == "dog" || kind == "heavy" || kind == "heavy_armed";
	ai forceTeleport( origin, angles );
	ai.zm_special_kind = kind;
	hp = level.zombie_health;
	if ( kind == "heavy" || kind == "heavy_armed" )
	{
		hp = hp * 8;
	}
	zm_configure_actor_identity( ai, spawnPoint, roundNum, hp, special );
	if ( isDefined( level.zm_melee_weapon ) )
	{
		ai.aiweapon = level.zm_melee_weapon;
	}
	if ( kind == "dog" && codol_isWeaponMounted( "dog_bite_zm" ) )
	{
		ai.aiweapon = "dog_bite_zm";
	}
	if ( !special )
	{
		zm_apply_heavy_model( ai, kind );
		ai.deathanim = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death" );
	}
	apply_speed( ai, pick_speed_bucket() );
	ai.zombie_picked_round = roundNum;
	ai show();
	if ( !special )
	{
		ai thread zombie_eye_glow_start();
	}
}

zombie_eye_glow_color()
{
	if ( isDefined( self.zm_eye_variant ) )
	{
		if ( self.zm_eye_variant == "c_zom_ger_body_YEL" )
		{
			return "yellow";
		}
		if ( self.zm_eye_variant == "c_zom_ger_body_ORANGE" )
		{
			return "orange";
		}
		if ( self.zm_eye_variant == "c_zom_ger_body_RED" )
		{
			return "red";
		}
	}
	if ( isDefined( level.round_number ) && level.round_number >= 10 )
	{
		return "red";
	}
	if ( isDefined( level.round_number ) && level.round_number >= 6 )
	{
		return "orange";
	}
	if ( isDefined( level.zm_difficulty ) && level.zm_difficulty >= 2 )
	{
		return "yellow";
	}
	return "blue";
}

zombie_eye_glow_start()
{
	self endon( "death" );
	wait( 0.05 );
	if ( !isDefined( self ) || !isAlive( self ) || !isDefined( level.zm_eye_fx ) )
	{
		return;
	}
	if ( isDefined( self.zm_spray_head ) && self.zm_spray_head )
	{
		return;
	}
	color = self zombie_eye_glow_color();
	fx = level.zm_eye_fx[ color ];
	if ( !isDefined( fx ) )
	{
		fx = level.zm_eye_fx[ "blue" ];
	}
	if ( !isDefined( fx ) || !isDefined( self.headModel ) || self.headModel == "" )
	{
		return;
	}
	self zombie_eye_glow_stop();
	playFxOnTag( fx, self, "j_eyeball_le" );
	self.zm_eye_glow_fx = fx;
}

zombie_eye_glow_stop()
{
	if ( !isDefined( self ) || !isDefined( self.zm_eye_glow_fx ) )
	{
		return;
	}
	if ( isDefined( self.headModel ) && self.headModel != "" )
	{
		stopFxOnTag( self.zm_eye_glow_fx, self, "j_eyeball_le" );
	}
	self.zm_eye_glow_fx = undefined;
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
	level.zombie_ai_limit = compute_active_ai_limit( roundNum );
	if ( !zm_wait_for_round_spawners( roundNum ) )
	{
		level.zm_round_spawner_finished = true;
		return;
	}
	spawnDelay = bocw_spawn_delay( roundNum );
	zm_set_var( "zombie_spawn_delay", spawnDelay );
	zm_log( "round " + roundNum + " start: budget=" + budget + " max_alive=" + level.zombie_ai_limit + " health=" + level.zombie_health + " delay=" + spawnDelay );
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
			wait( spawnDelay * 1.0 );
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

zombie_update_target()
{
	if ( isDefined( self.zm_special_kind ) && self.zm_special_kind != "zombie" )
	{
		self.ignoreall = false;
		self.ignoreme = false;
	}
	if ( isDefined( self.ignoreall ) && self.ignoreall )
	{
		return;
	}
	attractor = maps\mp\gametypes\_zm_equipment::get_active_attractor( self.origin );
	if ( isDefined( attractor ) && isDefined( attractor.origin ) )
	{
		self.goalradius = 32;
		self setGoalPos( attractor.origin );
		return;
	}
	p = zm_get_closest_player( self.origin );
	if ( !isDefined( p ) )
	{
		return;
	}
	if ( !isDefined( self.enemy ) || distanceSquared( self.origin, p.origin ) <= 10000 )
	{
		self.goalradius = 32;
		self setGoalPos( p.origin );
	}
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
		self zombie_update_target();
		now = getTime();
		if ( !isDefined( self.zm_failsafe_origin ) ||
		     distanceSquared( self.origin, self.zm_failsafe_origin ) > 576 )
		{
			self.zm_failsafe_origin = self.origin;
			self.zm_failsafe_time = now;
			continue;
		}
		exempt = ( isDefined( self.ignoreall ) && self.ignoreall ) ||
			( isDefined( self.trap_frozen ) && self.trap_frozen ) ||
			( isDefined( self.zm_smoke_suppressed ) && self.zm_smoke_suppressed ) ||
			( isDefined( self.zm_special_kind ) && self.zm_special_kind != "" && self.zm_special_kind != "zombie" ) ||
			self zm_any_player_near_or_all_down( 262144 );
		if ( exempt )
		{
			self.zm_failsafe_time = now;
			continue;
		}
		if ( now - self.zm_failsafe_time >= 30000 )
		{
			self zm_recycle_zombie();
			return;
		}
	}
}

zm_any_player_near_or_all_down( distSq )
{
	players = getEntArray( "player", "classname" );
	if ( !isDefined( players ) || players.size < 1 )
	{
		return true;
	}
	standing = 0;
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( !isDefined( p ) || !isAlive( p ) )
		{
			continue;
		}
		if ( distanceSquared( self.origin, p.origin ) <= distSq )
		{
			return true;
		}
		if ( !( isDefined( p.laststand ) && p.laststand ) )
		{
			standing = standing + 1;
		}
	}
	return standing == 0;
}

zm_recycle_zombie()
{
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return;
	}
	if ( isDefined( self.zm_recycled ) && self.zm_recycled )
	{
		return;
	}
	self.zm_recycled = true;
	self.zm_bookkeeping_death = true;
	self.no_powerup_drop = true;
	if ( isDefined( level.zombie_total ) )
	{
		level.zombie_total = level.zombie_total + 1;
	}
	if ( isDefined( level.zm_round_spawned ) && level.zm_round_spawned > 0 )
	{
		level.zm_round_spawned = level.zm_round_spawned - 1;
	}
	self doDamage( self.health + 1000, self.origin );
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
		attacker maps\mp\gametypes\_zm_score::add_damage_energy( dmg, sWeapon, mod );
		attacker maps\mp\gametypes\_zm_score::add_points( int( zm_get_var( "zombie_score_damage_normal", 10 ) ) );
		attacker show_hitmarker( false, sHitLoc == "head" || sHitLoc == "helmet" );
	}
	self zm_damage_spray( dmg, mod, sWeapon, sHitLoc );
	self finishActorDamage( eInflictor, eAttacker, dmg, iDFlags, mod, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

zm_spray_at( tag )
{
	if ( !isDefined( level.zm_sever_fx ) || !isDefined( self ) )
	{
		return;
	}
	if ( isDefined( tag ) && tag != "" )
	{
		playFxOnTag( level.zm_sever_fx, self, tag );
		return;
	}
	playFx( level.zm_sever_fx, self.origin + ( 0, 0, 48 ) );
}

zm_limb_for_location( location )
{
	if ( location == "left_arm" || location == "left_arm_upper" || location == "left_arm_lower" || location == "left_hand" )
	{
		return "left_arm";
	}
	if ( location == "right_arm" || location == "right_arm_upper" || location == "right_arm_lower" || location == "right_hand" )
	{
		return "right_arm";
	}
	if ( location == "left_leg" || location == "left_leg_upper" || location == "left_leg_lower" || location == "left_foot" )
	{
		return "left_leg";
	}
	if ( location == "right_leg" || location == "right_leg_upper" || location == "right_leg_lower" || location == "right_foot" )
	{
		return "right_leg";
	}
	if ( location == "legs" )
	{
		return "legs";
	}
	return undefined;
}

zm_spray_limb( amount, lethal, location )
{
	limb = zm_limb_for_location( location );
	if ( !isDefined( limb ) )
	{
		return;
	}
	if ( !isDefined( self.zm_limb_damage ) )
	{
		self.zm_limb_damage = [];
	}
	if ( !isDefined( self.zm_limb_damage[ limb ] ) )
	{
		self.zm_limb_damage[ limb ] = 0;
	}
	self.zm_limb_damage[ limb ] = self.zm_limb_damage[ limb ] + amount;
	if ( !lethal && self.zm_limb_damage[ limb ] < 100 )
	{
		return;
	}
	if ( !isDefined( self.zm_sprayed_limbs ) )
	{
		self.zm_sprayed_limbs = [];
	}
	if ( isDefined( self.zm_sprayed_limbs[ limb ] ) )
	{
		return;
	}
	self.zm_sprayed_limbs[ limb ] = true;
	self zm_spray_at( "j_mainroot" );
}

zm_damage_spray( amount, mod, weapon, location )
{
	if ( isDefined( self.zm_special_kind ) && self.zm_special_kind != "" )
	{
		return;
	}
	if ( isDefined( weapon ) && isSubStr( weapon, "tesla" ) )
	{
		return;
	}
	lethal = amount >= self.health;
	if ( lethal && ( mod == "MOD_HEAD_SHOT" || location == "head" || location == "helmet" ) )
	{
		if ( !( isDefined( self.zm_spray_head ) && self.zm_spray_head ) )
		{
			self.zm_spray_head = true;
			self zombie_eye_glow_stop();
			self zm_spray_at( "j_neck" );
		}
		return;
	}
	explosive = mod == "MOD_GRENADE" || mod == "MOD_GRENADE_SPLASH" ||
		mod == "MOD_PROJECTILE" || mod == "MOD_PROJECTILE_SPLASH" || mod == "MOD_EXPLOSIVE";
	if ( explosive && amount >= 40 )
	{
		if ( !( isDefined( self.zm_spray_blast ) && self.zm_spray_blast ) )
		{
			self.zm_spray_blast = true;
			self zm_spray_at( "j_mainroot" );
		}
		return;
	}
	self zm_spray_limb( amount, lethal, location );
}

actor_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
	self zombie_eye_glow_stop();
	if ( isDefined( self.zm_recycled ) && self.zm_recycled )
	{
		level.zm_zombies = zm_load_array_remove( level.zm_zombies, self );
		return;
	}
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
		zm_reward_zombie_kill( attacker, sMeansOfDeath, sWeapon, sHitLoc );
	}
	if ( isDefined( self.zm_special_kind ) && self.zm_special_kind == "dog" )
	{
		maps\mp\gametypes\_zm_world::drop_blue_battery( self.origin );
	}
	else
	{
		maps\mp\gametypes\_zm_world::maybe_drop_powerup( self.origin );
	}
	level notify( "zombie_killed", self, attacker );
}

zm_reward_zombie_kill( attacker, sMeansOfDeath, sWeapon, sHitLoc )
{
	pts = int( zm_get_var( "zombie_score_kill_1player", 50 ) );
	if ( sMeansOfDeath == "MOD_MELEE" )
	{
		pts = pts + int( zm_get_var( "zombie_score_bonus_melee", 80 ) );
	}
	else if ( sHitLoc == "head" || sHitLoc == "helmet" )
	{
		pts = pts + int( zm_get_var( "zombie_score_bonus_head", 50 ) );
		if ( !isDefined( attacker.headshots ) )
		{
			attacker.headshots = 0;
		}
		attacker.headshots = attacker.headshots + 1;
	}
	else if ( sHitLoc == "neck" )
	{
		pts = pts + int( zm_get_var( "zombie_score_bonus_neck", 20 ) );
	}
	awarded = attacker maps\mp\gametypes\_zm_score::add_points( pts );
	attacker maps\mp\gametypes\_zm_score::add_kill_energy( sWeapon, sMeansOfDeath );
	attacker show_hitmarker( true, sHitLoc == "head" || sHitLoc == "helmet" );
	attacker maps\mp\gametypes\_zm_score::show_score_popup( awarded );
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

clear_zombies()
{
	if ( !isDefined( level.zm_zombies ) )
	{
		return;
	}
	snap = maps\mp\gametypes\_zm_equipment::zm_copy_array( level.zm_zombies );
	for ( i = 0; i < snap.size; i++ )
	{
		z = snap[ i ];
		if ( isDefined( z ) && isAlive( z ) )
		{
			z.zm_bookkeeping_death = true;
			z doDamage( z.health + 1000, z.origin );
		}
	}
	level.zm_zombies = [];
}
