// Clean-room ZM actor spawner, dismemberment/crawlers, body-part FX, and find_flesh targeting.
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

init_actor_fx()
{
	level.zm_sever_fx = loadFx( "misc/fx_zombie_bloodspurt_codo" );
	level.zm_gib_burst_fx = loadFx( "weapon/bullet/fx_flesh_gib_fatal_01_blue" );
	level.zm_eye_fx = [];
	level.zm_eye_fx[ "blue" ] = loadFx( "maps/zombie/zm_eye_lensflare_blue" );
	level.zm_eye_fx[ "yellow" ] = loadFx( "maps/zombie/zm_eye_lensflare_yellow" );
	level.zm_eye_fx[ "orange" ] = loadFx( "maps/zombie/zm_eye_lensflare_orange" );
	level.zm_eye_fx[ "red" ] = loadFx( "maps/zombie/zm_eye_lensflare_red" );
	level.zm_eye_sprinter_fx = loadFx( "maps/zombie/zm_eye_sprinter_yellow" );
	level.zm_sprinter_trail_fx = loadFx( "maps/zombie/fx_zombie_sprinter_trail" );
	level.zm_mouth_fx = [];
	level.zm_mouth_fx[ "blue" ] = loadFx( "zombie/mouth_glow_blue_small" );
	level.zm_mouth_fx[ "yellow" ] = loadFx( "zombie/mouth_glow_yellow_small" );
	level.zm_mouth_fx[ "orange" ] = loadFx( "zombie/mouth_glow_orange_small" );
	level.zm_mouth_fx[ "red" ] = loadFx( "zombie/mouth_glow_red_small" );
	level.zm_jugg_eye_fx = [];
	level.zm_jugg_eye_fx[ "blue" ] = loadFx( "zombie/zm_eye_lensflare_blue_boss" );
	level.zm_jugg_eye_fx[ "yellow" ] = loadFx( "zombie/zm_eye_lensflare_yellow_boss" );
	level.zm_jugg_eye_fx[ "orange" ] = loadFx( "zombie/zm_eye_lensflare_orange_boss" );
	level.zm_jugg_eye_fx[ "red" ] = loadFx( "zombie/zm_eye_lensflare_red_boss" );
	level.zm_dog_fx = [];
	level.zm_dog_fx[ "spawn_build" ] = loadFx( "maps/zombie/fx_zombie_dog_lightning_buildup" );
	level.zm_dog_fx[ "spawn_bolt" ] = loadFx( "maps/zombie/fx_zombie_dog_lightning_spawn" );
	level.zm_dog_fx[ "eyes" ] = loadFx( "maps/zombie/fx_zombie_dog_eyes" );
	level.zm_dog_fx[ "light" ] = loadFx( "maps/zombie/fx_zombie_machinedog_light" );
	level.zm_dog_fx[ "fire_trail" ] = loadFx( "maps/zombie/fx_zombie_dog_fire_trail" );
	level.zm_dog_fx[ "death_blue" ] = loadFx( "maps/zombie/fx_zombie_dog_explosion_blue" );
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
	level.zm_last_gib_time = 0;
	level.zm_frame_gibs = 0;
	init_actor_fx();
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
		if ( lim < 6 )
		{
			lim = 6;
		}
		return lim;
	}
	playerCount = zm_get_players().size;
	if ( playerCount < 1 )
	{
		playerCount = 1;
	}
	baseCap = 6 + ( roundNum - 1 ) * 2;
	if ( diff == 1 )
	{
		baseCap = baseCap + 2;
	}
	limit = baseCap + ( playerCount - 1 ) * 2;
	ceiling = 20;
	if ( diff == 1 )
	{
		ceiling = 22;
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
	if ( limit < 6 )
	{
		limit = 6;
	}
	return limit;
}

// Round kill budget uses the per-map retail CSV zombie_max_ai (unclamped to 24) with BO:CW-style
// late-round horde scaling; concurrent live actors stay capped <=24 in compute_active_ai_limit().
compute_round_total( roundNum )
{
	max = int( zm_get_var( "zombie_max_ai", 30 ) );
	if ( max < 24 )
	{
		max = 24;
	}
	perPlayer = int( zm_get_var( "zombie_ai_per_player", 6 ) );
	if ( perPlayer < 6 )
	{
		perPlayer = 6;
	}
	multiplier = roundNum / 5.0;
	if ( multiplier < 1.0 )
	{
		multiplier = 1.0;
	}
	if ( roundNum >= 6 )
	{
		multiplier = multiplier * ( 1.0 + roundNum * 0.14 );
	}
	playerCount = zm_get_players().size;
	if ( playerCount < 1 )
	{
		playerCount = 1;
	}
	playerFactor = 1.0;
	if ( playerCount > 1 )
	{
		playerFactor = 0.5 + playerCount * 0.5;
	}
	max = max + int( playerFactor * perPlayer * multiplier );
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

// BO:CW pacing curve: player-count multipliers + 0.95^round decay, floor 0.1s.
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

zm_is_riser_spawn( sp )
{
	if ( !isDefined( sp ) )
	{
		return false;
	}
	if ( isDefined( sp.script_string ) && ( sp.script_string == "riser" || sp.script_string == "in_water" ) )
	{
		return true;
	}
	if ( isDefined( sp.script_noteworthy ) && sp.script_noteworthy == "riser_door" )
	{
		return true;
	}
	if ( isDefined( sp.targetname ) && isSubStr( sp.targetname, "_rise" ) )
	{
		return true;
	}
	return false;
}

zm_is_chaser_spawn( sp )
{
	if ( !isDefined( sp ) )
	{
		return false;
	}
	return isDefined( sp.script_string ) && sp.script_string == "zombie_chaser";
}

pick_spawn_point()
{
	rises = get_active_rise_spawner_points();
	if ( rises.size > 0 && randomInt( 4 ) == 0 )
	{
		pick = zm_pick_spawn_far_from_windows( rises );
		if ( isDefined( pick ) )
		{
			if ( isDefined( level.zm_last_spawn_point ) && rises.size > 1 && pick == level.zm_last_spawn_point )
			{
				pick = rises[ randomInt( rises.size ) ];
			}
			level.zm_last_spawn_point = pick;
			return pick;
		}
	}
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
	actor.needs_run_update = true;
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

pick_dog_spawn_point()
{
	points = get_active_dog_spawner_points();
	if ( points.size < 1 )
	{
		refresh_zones();
		points = get_active_dog_spawner_points();
	}
	if ( points.size < 1 )
	{
		return pick_spawn_point();
	}
	players = zm_get_valid_players();
	if ( players.size > 0 )
	{
		good = [];
		for ( i = 0; i < points.size; i++ )
		{
			pt = points[ i ];
			if ( !isDefined( pt ) || !isDefined( pt.origin ) )
			{
				continue;
			}
			dSq = distanceSquared( pt.origin, players[ 0 ].origin );
			if ( dSq >= 48400 && dSq <= 1440000 )
			{
				good[ good.size ] = pt;
			}
		}
		if ( good.size > 0 )
		{
			return good[ randomInt( good.size ) ];
		}
	}
	return points[ randomInt( points.size ) ];
}

zm_spawn_spot_is_clear( pos )
{
	trUp = bulletTrace( pos + ( 0, 0, 18 ), pos + ( 0, 0, 62 ), false, undefined );
	if ( trUp[ "fraction" ] < 1 || ( isDefined( trUp[ "startsolid" ] ) && trUp[ "startsolid" ] ) )
	{
		return false;
	}
	trCross = bulletTrace( pos + ( -12, 0, 36 ), pos + ( 12, 0, 36 ), false, undefined );
	if ( trCross[ "fraction" ] < 1 || ( isDefined( trCross[ "startsolid" ] ) && trCross[ "startsolid" ] ) )
	{
		return false;
	}
	return true;
}

zm_resolve_safe_spawn_origin( rawOrigin )
{
	base = zm_safe_ground( rawOrigin ) + ( 0, 0, 4 );
	if ( zm_spawn_spot_is_clear( base ) )
	{
		return base;
	}
	offsets = [];
	offsets[ 0 ] = ( 24, 0, 0 );
	offsets[ 1 ] = ( -24, 0, 0 );
	offsets[ 2 ] = ( 0, 24, 0 );
	offsets[ 3 ] = ( 0, -24, 0 );
	for ( i = 0; i < offsets.size; i++ )
	{
		cand = zm_safe_ground( rawOrigin + offsets[ i ] ) + ( 0, 0, 4 );
		if ( zm_spawn_spot_is_clear( cand ) )
		{
			return cand;
		}
	}
	return base;
}

spawn_one_zombie( spawnPoint, kind, roundNum )
{
	isDog = kind == "dog";
	isHeavy = kind == "heavy" || kind == "heavy_armed";
	special = isDog || isHeavy;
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
	if ( isDog )
	{
		ai zm_init_special_behavior( kind, roundNum );
	}
	else
	{
		if ( isHeavy )
		{
			ai thread maps\mp\animscripts\zm_juggernaut::spawn_roar();
			maps\mp\gametypes\_zm_audio::announce_special( kind, roundNum );
		}
		if ( zm_is_riser_spawn( spawnPoint ) || zm_is_chaser_spawn( spawnPoint ) )
		{
			ai.zm_is_riser = zm_is_riser_spawn( spawnPoint );
			ai.zm_is_chaser = zm_is_chaser_spawn( spawnPoint );
			ai thread zm_enter_direct_spawn( spawnPoint );
		}
		else
		{
			ai thread maps\mp\gametypes\_zm_barricades::zombie_enter( spawnPoint );
		}
	}
	return ai;
}

zm_enter_direct_spawn( spawnPoint )
{
	self endon( "death" );
	level endon( "game_ended" );
	if ( isDefined( self.zm_is_riser ) && self.zm_is_riser )
	{
		wait( 0.5 );
	}
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return;
	}
	self.goalradius = 32;
	self.ignoreall = false;
	self.ignoreme = false;
	self.safetochangescript = true;
	p = zm_get_closest_player( self.origin );
	if ( isDefined( p ) )
	{
		self.favoriteenemy = p;
		self setGoalPos( p.origin );
	}
}

zm_init_special_behavior( kind, roundNum )
{
	self.goalradius = 32;
	self.ignoreall = false;
	self.ignoreme = false;
	self.safetochangescript = true;
	p = zm_get_closest_player( self.origin );
	if ( isDefined( p ) )
	{
		self.favoriteenemy = p;
		self setGoalPos( p.origin );
	}
	if ( kind == "dog" )
	{
		self thread dog_spawn_and_body_fx();
	}
	maps\mp\gametypes\_zm_audio::announce_special( kind, roundNum );
}

spawn_final_enemy( kind )
{
	if ( kind == "dog" )
	{
		point = pick_dog_spawn_point();
	}
	else
	{
		point = pick_spawn_point();
	}
	if ( !isDefined( point ) )
	{
		return undefined;
	}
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
	ai.has_legs = true;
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
	ai.ignoreall = ( !isDefined( ai.zm_special_kind ) || ai.zm_special_kind != "dog" );
	ai.ignoreme = false;
	ai.goalradius = 32;
	ai.meleeattackdist = 64;
	ai.pathEnemyFightDist = 64;
	ai.stopanimdistsq = 1024;
}

zm_configure_zombie( ai, spawnPoint, kind, roundNum )
{
	origin = zm_resolve_safe_spawn_origin( spawnPoint.origin );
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
	if ( kind == "heavy" || kind == "heavy_armed" )
	{
		zm_apply_heavy_model( ai, kind );
	}
	else if ( !special )
	{
		ai.deathanim = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death" );
	}
	apply_speed( ai, pick_speed_bucket() );
	ai.zombie_picked_round = roundNum;
	ai show();
	ai.needs_run_update = true;
	if ( !special )
	{
		ai thread zombie_glow_lifecycle();
	}
}

zombie_eye_glow_color()
{
	if ( isDefined( self.zm_eye_color ) && self.zm_eye_color != "" )
	{
		return self.zm_eye_color;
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

zombie_attach_glow_now()
{
	if ( !isDefined( self ) || !isAlive( self ) || ( isDefined( self.zm_beheaded ) && self.zm_beheaded ) )
	{
		return;
	}
	if ( !isDefined( self.headModel ) || self.headModel == "" )
	{
		return;
	}
	self zombie_eye_glow_stop();
	color = self zombie_eye_glow_color();
	eyeFx = level.zm_eye_fx[ color ];
	if ( isDefined( self.zombie_move_speed ) && self.zombie_move_speed == "sprint" && isDefined( level.zm_eye_sprinter_fx ) )
	{
		eyeFx = level.zm_eye_sprinter_fx;
	}
	if ( isDefined( eyeFx ) )
	{
		playFxOnTag( eyeFx, self, "j_eyeball_le" );
		self.zm_eye_glow_fx = eyeFx;
	}
	mouthFx = level.zm_mouth_fx[ color ];
	if ( isDefined( mouthFx ) )
	{
		playFxOnTag( mouthFx, self, "j_head" );
		self.zm_mouth_glow_fx = mouthFx;
	}
	if ( isDefined( self.zombie_move_speed ) && self.zombie_move_speed == "sprint" && isDefined( level.zm_sprinter_trail_fx ) )
	{
		playFxOnTag( level.zm_sprinter_trail_fx, self, "j_spineupper" );
		self.zm_trail_fx = level.zm_sprinter_trail_fx;
	}
}

zombie_glow_lifecycle()
{
	self endon( "death" );
	level endon( "game_ended" );
	wait( 0.1 );
	self zombie_attach_glow_now();
	// Re-attach once when first entering close player PVS so clients who were out of PVS at spawn receive EV_PLAY_FX_ON_TAG.
	for ( ;; )
	{
		wait( 0.75 );
		if ( !isDefined( self ) || !isAlive( self ) || ( isDefined( self.zm_beheaded ) && self.zm_beheaded ) )
		{
			return;
		}
		near = zm_get_closest_player( self.origin );
		if ( isDefined( near ) && distanceSquared( self.origin, near.origin ) <= 722500 )
		{
			self zombie_attach_glow_now();
			return;
		}
	}
}

zombie_eye_glow_stop()
{
	if ( !isDefined( self ) )
	{
		return;
	}
	hasHead = isDefined( self.headModel ) && self.headModel != "";
	if ( isDefined( self.zm_eye_glow_fx ) )
	{
		if ( hasHead )
		{
			stopFxOnTag( self.zm_eye_glow_fx, self, "j_eyeball_le" );
		}
		self.zm_eye_glow_fx = undefined;
	}
	if ( isDefined( self.zm_mouth_glow_fx ) )
	{
		if ( hasHead )
		{
			stopFxOnTag( self.zm_mouth_glow_fx, self, "j_head" );
		}
		self.zm_mouth_glow_fx = undefined;
	}
	if ( isDefined( self.zm_trail_fx ) )
	{
		stopFxOnTag( self.zm_trail_fx, self, "j_spineupper" );
		self.zm_trail_fx = undefined;
	}
}

dog_spawn_and_body_fx()
{
	self endon( "death" );
	level endon( "game_ended" );
	if ( !isDefined( level.zm_dog_fx ) )
	{
		return;
	}
	if ( isDefined( level.zm_dog_fx[ "spawn_build" ] ) )
	{
		playFx( level.zm_dog_fx[ "spawn_build" ], self.origin );
	}
	wait( 0.15 );
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return;
	}
	if ( isDefined( level.zm_dog_fx[ "spawn_bolt" ] ) )
	{
		playFx( level.zm_dog_fx[ "spawn_bolt" ], self.origin );
	}
	if ( isDefined( level.zm_dog_fx[ "eyes" ] ) )
	{
		playFxOnTag( level.zm_dog_fx[ "eyes" ], self, "j_head" );
	}
	if ( isDefined( level.zm_dog_fx[ "light" ] ) )
	{
		playFxOnTag( level.zm_dog_fx[ "light" ], self, "tag_origin" );
	}
	if ( isDefined( level.zm_dog_fx[ "fire_trail" ] ) )
	{
		playFxOnTag( level.zm_dog_fx[ "fire_trail" ], self, "tag_origin" );
	}
}

zm_pick_jugg_color()
{
	cols = [];
	cols[ 0 ] = "blue";
	cols[ 1 ] = "yel";
	cols[ 2 ] = "orange";
	cols[ 3 ] = "red";
	return cols[ randomInt( cols.size ) ];
}

zm_apply_heavy_model( ai, kind )
{
	if ( kind != "heavy" && kind != "heavy_armed" )
	{
		return;
	}
	col = zm_pick_jugg_color();
	body = "c_zom_juggernaut_body_" + col;
	if ( !codol_isModelMounted( body ) )
	{
		body = "c_zom_juggernaut_body1";
	}
	if ( !codol_isModelMounted( body ) )
	{
		return;
	}
	ai detachAll();
	ai setModel( body );
	head = "c_zom_juggernaut_head_" + col;
	if ( !codol_isModelMounted( head ) )
	{
		head = "c_zom_juggernaut_head";
	}
	if ( codol_isModelMounted( head ) )
	{
		ai attach( head, "", true );
		ai.headModel = head;
	}
	eyeKey = col;
	if ( col == "yel" )
	{
		eyeKey = "yellow";
	}
	ai.zm_eye_color = eyeKey;
	ai thread jugg_eye_glow_attach( eyeKey );
}

jugg_eye_glow_attach( eyeKey )
{
	self endon( "death" );
	wait( 0.1 );
	if ( !isDefined( self ) || !isAlive( self ) || !isDefined( self.headModel ) )
	{
		return;
	}
	if ( isDefined( level.zm_jugg_eye_fx ) && isDefined( level.zm_jugg_eye_fx[ eyeKey ] ) )
	{
		playFxOnTag( level.zm_jugg_eye_fx[ eyeKey ], self, "j_eyeball_le" );
		self.zm_eye_glow_fx = level.zm_jugg_eye_fx[ eyeKey ];
	}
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
		kind = maps\mp\gametypes\_zm_special::round_kind( roundNum, level.zm_round_spawned );
		if ( kind == "dog" )
		{
			spawnPoint = pick_dog_spawn_point();
		}
		else
		{
			spawnPoint = pick_spawn_point();
		}
		if ( !isDefined( spawnPoint ) )
		{
			wait( 0.5 );
			continue;
		}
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

// BO1-style find_flesh refresh: update favoriteenemy on a 1.5-2.5s cadence instead of stomping CODOL_DogCombatGoal every 0.5s.
zombie_update_target()
{
	if ( isDefined( self.zm_special_kind ) && self.zm_special_kind == "dog" )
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
	now = getTime();
	if ( isDefined( self.zm_next_flesh_ms ) && now < self.zm_next_flesh_ms && isDefined( self.favoriteenemy ) && isAlive( self.favoriteenemy ) )
	{
		return;
	}
	self.zm_next_flesh_ms = now + 1500 + randomInt( 1000 );
	p = zm_get_closest_player( self.origin );
	if ( !isDefined( p ) )
	{
		return;
	}
	self.favoriteenemy = p;
	if ( !isDefined( self.enemy ) )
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
			apply_speed( self, pick_speed_bucket() );
			self.zombie_picked_round = level.round_number;
		}
		if ( self.origin[ 2 ] < zm_get_var( "below_world_check", -1000 ) )
		{
			self.zm_bookkeeping_death = true;
			self doDamage( self.health + 1000, self.origin );
			return;
		}
		self zombie_update_target();
		if ( self zombie_check_out_of_sight_stuck() )
		{
			self zm_recycle_zombie();
			return;
		}
	}
}

zombie_check_out_of_sight_stuck()
{
	now = getTime();
	if ( !isDefined( self.zm_failsafe_origin ) || distanceSquared( self.origin, self.zm_failsafe_origin ) > 576 )
	{
		self.zm_failsafe_origin = self.origin;
		self.zm_failsafe_time = now;
		return false;
	}
	exempt = ( isDefined( self.ignoreall ) && self.ignoreall ) ||
		( isDefined( self.zm_frozen ) && self.zm_frozen ) ||
		( isDefined( self.zm_special_kind ) && self.zm_special_kind != "" && self.zm_special_kind != "zombie" ) ||
		self zm_any_player_near_or_all_down( 360000 );
	if ( exempt )
	{
		self.zm_failsafe_time = now;
		return false;
	}
	return ( now - self.zm_failsafe_time ) >= 35000;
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

zm_tag_weapon_reaction( sWeapon, mod, lethal )
{
	if ( !isDefined( sWeapon ) )
	{
		return;
	}
	if ( isSubStr( sWeapon, "tesla" ) || sWeapon == "trap_shock_zm" )
	{
		self.zm_death_kind = "tesla";
		return;
	}
	if ( isSubStr( sWeapon, "freeze" ) || sWeapon == "trap_freeze_zm" )
	{
		self.zm_death_kind = "freeze";
		return;
	}
	if ( sWeapon == "zombie_black_hole_bomb" )
	{
		self.zm_death_kind = "blackhole";
		return;
	}
	if ( sWeapon == "trap_fire_zm" || mod == "MOD_BURNED" )
	{
		self.zm_death_kind = "napalm";
		return;
	}
	if ( isSubStr( sWeapon, "thundergun" ) )
	{
		self.zm_death_kind = "thundergun";
		if ( !lethal )
		{
			self.zm_thundergun_knockdown = true;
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
		else if ( isDefined( zm_limb_for_location( sHitLoc ) ) )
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
	lethal = dmg >= self.health;
	self zm_tag_weapon_reaction( sWeapon, mod, lethal );
	self zm_apply_dismemberment( dmg, lethal, mod, sWeapon, sHitLoc );
	self finishActorDamage( eInflictor, eAttacker, dmg, iDFlags, mod, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

zm_gib_budget_allow()
{
	now = getTime();
	if ( now - level.zm_last_gib_time > 100 )
	{
		level.zm_last_gib_time = now;
		level.zm_frame_gibs = 0;
	}
	if ( level.zm_frame_gibs >= 2 )
	{
		return false;
	}
	level.zm_frame_gibs = level.zm_frame_gibs + 1;
	return true;
}

zm_launch_severed_limb( limbModel, origin )
{
	if ( !isDefined( limbModel ) || !codol_isModelMounted( limbModel ) )
	{
		return;
	}
	prop = spawn( "script_model", origin );
	prop setModel( limbModel );
	prop.angles = ( randomInt( 360 ), randomInt( 360 ), randomInt( 360 ) );
	dest = zm_safe_ground( origin + ( randomInt( 90 ) - 45, randomInt( 90 ) - 45, 0 ) );
	prop moveTo( dest + ( 0, 0, 4 ), 0.45, 0.05, 0.15 );
	prop rotateTo( prop.angles + ( 120, 180, 90 ), 0.45 );
	prop thread zm_delete_limb_after( 8.0 );
}

zm_delete_limb_after( secs )
{
	level endon( "game_ended" );
	wait( secs );
	if ( isDefined( self ) )
	{
		self delete();
	}
}

zm_make_crawler()
{
	if ( isDefined( self.has_legs ) && !self.has_legs )
	{
		return;
	}
	self.has_legs = false;
	self.needs_run_update = true;
	self.zombie_cached_speed = undefined;
	self.moveplaybackrate = 0.85;
	prefix = self.zm_archetype;
	if ( isDefined( prefix ) )
	{
		crawlBody = prefix + "_body_legsoff_1";
		if ( codol_isModelMounted( crawlBody ) )
		{
			self setModel( crawlBody );
		}
		level thread zm_launch_severed_limb( prefix + "_body_llegspawn", self.origin + ( 0, 0, 20 ) );
	}
	if ( isDefined( level.zm_sever_fx ) )
	{
		playFxOnTag( level.zm_sever_fx, self, "j_mainroot" );
	}
}

zm_behead_zombie()
{
	if ( isDefined( self.zm_beheaded ) && self.zm_beheaded )
	{
		return;
	}
	self.zm_beheaded = true;
	self zombie_eye_glow_stop();
	if ( isDefined( self.headModel ) && self.headModel != "" )
	{
		self detach( self.headModel, "" );
		self.headModel = "";
	}
	prefix = self.zm_archetype;
	if ( isDefined( prefix ) )
	{
		beheadBody = prefix + "_body_behead";
		if ( codol_isModelMounted( beheadBody ) )
		{
			self setModel( beheadBody );
		}
	}
	if ( isDefined( level.zm_sever_fx ) )
	{
		playFxOnTag( level.zm_sever_fx, self, "j_neck" );
	}
	if ( isDefined( level.zm_gib_burst_fx ) )
	{
		playFxOnTag( level.zm_gib_burst_fx, self, "j_neck" );
	}
}

zm_sever_arm( limb )
{
	if ( isDefined( self.zm_arm_severed ) && self.zm_arm_severed )
	{
		return;
	}
	self.zm_arm_severed = true;
	prefix = self.zm_archetype;
	bodySuffix = "_body_larmoff_1";
	spawnSuffix = "_body_larmspawn";
	tag = "j_shoulder_le";
	if ( limb == "right_arm" )
	{
		bodySuffix = "_body_rarmoff_1";
		spawnSuffix = "_body_rarmspawn";
		tag = "j_shoulder_ri";
	}
	if ( isDefined( prefix ) )
	{
		if ( codol_isModelMounted( prefix + bodySuffix ) )
		{
			self setModel( prefix + bodySuffix );
			self.needs_run_update = true;
		}
		level thread zm_launch_severed_limb( prefix + spawnSuffix, self.origin + ( 0, 0, 44 ) );
	}
	if ( isDefined( level.zm_sever_fx ) )
	{
		playFxOnTag( level.zm_sever_fx, self, tag );
	}
}

zm_limb_for_location( location )
{
	if ( !isDefined( location ) )
	{
		return undefined;
	}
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

zm_apply_limb_sever( amount, lethal, location )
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
	if ( ( self.zm_limb_damage[ limb ] < 90 && !lethal ) || !zm_gib_budget_allow() )
	{
		return;
	}
	if ( limb == "left_arm" || limb == "right_arm" )
	{
		self zm_sever_arm( limb );
	}
	else if ( !lethal && ( limb == "left_leg" || limb == "right_leg" || limb == "legs" ) )
	{
		self zm_make_crawler();
	}
}

zm_apply_dismemberment( amount, lethal, mod, weapon, location )
{
	if ( isDefined( self.zm_special_kind ) && self.zm_special_kind != "" && self.zm_special_kind != "zombie" )
	{
		return;
	}
	if ( isDefined( weapon ) && isSubStr( weapon, "tesla" ) )
	{
		return;
	}
	if ( lethal && ( mod == "MOD_HEAD_SHOT" || location == "head" || location == "helmet" ) )
	{
		if ( zm_gib_budget_allow() )
		{
			self zm_behead_zombie();
		}
		return;
	}
	explosive = mod == "MOD_GRENADE" || mod == "MOD_GRENADE_SPLASH" ||
		mod == "MOD_PROJECTILE" || mod == "MOD_PROJECTILE_SPLASH" || mod == "MOD_EXPLOSIVE";
	if ( explosive && amount >= 40 )
	{
		if ( !lethal && zm_gib_budget_allow() )
		{
			self zm_make_crawler();
		}
		else if ( lethal && isDefined( level.zm_gib_burst_fx ) )
		{
			playFx( level.zm_gib_burst_fx, self.origin + ( 0, 0, 36 ) );
		}
		return;
	}
	self zm_apply_limb_sever( amount, lethal, location );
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
		if ( isDefined( level.zm_dog_fx ) && isDefined( level.zm_dog_fx[ "death_blue" ] ) )
		{
			playFx( level.zm_dog_fx[ "death_blue" ], self.origin + ( 0, 0, 24 ) );
		}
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
