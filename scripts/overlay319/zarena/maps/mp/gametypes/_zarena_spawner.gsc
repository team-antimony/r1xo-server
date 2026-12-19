// Clean-room Zarena actor spawner, wave bookkeeping, and stuck-actor forceTeleport rescue.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_spawner()
{
	level.za_active_actors = [];
	level.za_wave_spawned = 0;
	level.za_wave_killed = 0;
	level.za_wave_total = 0;
	level.za_wave_spawner_finished = false;

	level.za_spawn_structs = common_scripts\utility::getstructarray( "zombie_spawn", "targetname" );
	if ( !isDefined( level.za_spawn_structs ) )
	{
		level.za_spawn_structs = [];
	}

	level.za_spawner_ent = spawnactorspawner( "actor_enemy_zombie_zm", ( 0, 0, 0 ) );
	if ( isDefined( level.za_spawner_ent ) )
	{
		level.za_spawner_ent setSpawnerTeam( "axis" );
		za_log( "Zarena spawner ready (" + level.za_spawn_structs.size + " lane points)." );
	}
	else
	{
		za_log( "WARNING: spawnactorspawner(actor_enemy_zombie_zm) returned undefined." );
	}
}

alive_count()
{
	alive = [];
	for ( i = 0; i < level.za_active_actors.size; i++ )
	{
		a = level.za_active_actors[ i ];
		if ( isDefined( a ) && isAlive( a ) )
		{
			alive[ alive.size ] = a;
		}
	}
	level.za_active_actors = alive;
	return alive.size;
}

run_wave_spawning( waveNum, totalWaves )
{
	level endon( "game_ended" );
	count = codol_host_wave_count( waveNum );
	if ( count <= 0 )
	{
		count = 4 + waveNum * 2;
	}
	interval = codol_host_wave_interval( waveNum );
	if ( interval <= 0 )
	{
		interval = 1;
	}
	hp = codol_host_wave_health( waveNum );
	if ( hp <= 0 )
	{
		hp = 120 + waveNum * 40;
	}

	level.za_wave_total = count;
	level.za_wave_spawned = 0;
	level.za_wave_killed = 0;
	level.za_wave_spawner_finished = false;
	za_log( "Wave " + waveNum + "/" + totalWaves + " start: count=" + count + " hp=" + hp + " interval=" + interval );

	while ( level.za_wave_spawned < count )
	{
		if ( alive_count() >= 18 )
		{
			wait 0.25;
			continue;
		}
		actor = spawn_one_actor( hp, waveNum );
		if ( isDefined( actor ) )
		{
			level.za_wave_spawned = level.za_wave_spawned + 1;
		}
		rem = ( count - level.za_wave_spawned ) + alive_count();
		za_set_hud_dvars( 0, waveNum, totalWaves, 0, rem );
		wait interval;
	}
	level.za_wave_spawner_finished = true;
	za_log( "Wave " + waveNum + " spawner finished: spawned=" + level.za_wave_spawned );
}

wait_for_wave_clear( waveNum, totalWaves )
{
	level endon( "game_ended" );
	for ( ;; )
	{
		alive = alive_count();
		rem = ( level.za_wave_total - level.za_wave_spawned ) + alive;
		if ( rem < 0 )
		{
			rem = 0;
		}
		za_set_hud_dvars( 0, waveNum, totalWaves, 0, rem );
		if ( level.za_wave_spawner_finished && alive == 0 )
		{
			za_log( "Wave " + waveNum + " cleared (killed=" + level.za_wave_killed + ")." );
			return;
		}
		if ( getDvarInt( "sv_cheats" ) == 1 && getDvarInt( "za_dev_kill_wave" ) == 1 && alive > 0 )
		{
			dev_cull_active_actors();
		}
		wait 0.25;
	}
}

dev_cull_active_actors()
{
	for ( i = 0; i < level.za_active_actors.size; i++ )
	{
		a = level.za_active_actors[ i ];
		if ( isDefined( a ) && isAlive( a ) )
		{
			a doDamage( a.health + 1000, a.origin );
		}
	}
}

spawn_one_actor( hp, waveNum )
{
	if ( !isDefined( level.za_spawner_ent ) )
	{
		return undefined;
	}
	org = ( -10715, -267, 0 );
	ang = ( 0, 0, 0 );
	if ( level.za_spawn_structs.size > 0 )
	{
		pick = level.za_spawn_structs[ randomInt( level.za_spawn_structs.size ) ];
		org = pick.origin + ( 0, 0, 12 );
		if ( isDefined( pick.angles ) )
		{
			ang = pick.angles;
		}
	}
	level.za_spawner_ent.origin = org;
	level.za_spawner_ent.angles = ang;
	actor = level.za_spawner_ent spawnactor();
	if ( !isDefined( actor ) )
	{
		return undefined;
	}
	actor.maxhealth = hp;
	actor.health = hp;
	actor.za_wave = waveNum;
	actor.za_spawn_origin = org;
	actor.za_last_pos = actor.origin;
	actor.za_stuck_sec = 0;
	actor.goalradius = 48;
	actor.goalheight = 96;
	actor.meleeattackdist = 64;
	actor.stopanimdistsq = 3600;
	actor setTalkToSpecies( "zombie" );
	level.za_active_actors[ level.za_active_actors.size ] = actor;
	actor thread actor_think();
	actor thread actor_rescue_watch();
	return actor;
}

actor_think()
{
	self endon( "death" );
	level endon( "game_ended" );
	for ( ;; )
	{
		target = za_get_closest_player( self.origin );
		if ( !isDefined( target ) )
		{
			wait 0.25;
			continue;
		}
		self setGoalPos( target.origin );
		if ( distanceSquared( self.origin, target.origin ) <= 4900 )
		{
			self try_actor_melee();
			wait 1.1;
			continue;
		}
		wait 0.25;
	}
}

try_actor_melee()
{
	hit = self melee();
	if ( isDefined( hit ) && isPlayer( hit ) && isAlive( hit ) && !( isDefined( hit.za_downed ) && hit.za_downed ) )
	{
		hit doDamage( 35, self.origin, self, self, "MOD_MELEE", "none" );
	}
}

actor_rescue_watch()
{
	self endon( "death" );
	level endon( "game_ended" );
	for ( ;; )
	{
		wait 3.0;
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		if ( self.origin[ 2 ] < -2048 )
		{
			self forceTeleport( self.za_spawn_origin, ( 0, 0, 0 ) );
			self.za_last_pos = self.origin;
			self.za_stuck_sec = 0;
			continue;
		}
		if ( distanceSquared( self.origin, self.za_last_pos ) < 100 )
		{
			self.za_stuck_sec = self.za_stuck_sec + 3.0;
			if ( self.za_stuck_sec >= 12.0 )
			{
				self forceTeleport( self.za_spawn_origin, ( 0, 0, 0 ) );
				self.za_last_pos = self.origin;
				self.za_stuck_sec = 0;
			}
		}
		else
		{
			self.za_last_pos = self.origin;
			self.za_stuck_sec = 0;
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
	if ( isDefined( sHitLoc ) && ( sHitLoc == "head" || sHitLoc == "helmet" ) )
	{
		dmg = int( dmg * 2.0 );
	}
	self finishActorDamage( eInflictor, eAttacker, dmg, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

actor_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
	level.za_wave_killed = level.za_wave_killed + 1;
	level.za_active_actors = za_remove_item( level.za_active_actors, self );
	if ( isDefined( eAttacker ) && isPlayer( eAttacker ) )
	{
		if ( !isDefined( eAttacker.za_points ) )
		{
			eAttacker.za_points = 0;
		}
		eAttacker.za_points = eAttacker.za_points + 100;
		eAttacker.kills = eAttacker.kills + 1;
		eAttacker.pers["kills"] = eAttacker.kills;
		eAttacker.pers["score"] = eAttacker.za_points;
	}
}
