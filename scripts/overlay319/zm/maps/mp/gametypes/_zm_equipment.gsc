// Clean-room ZM wonder weapons, tacticals, and equipment hooks for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_equipment()
{
	level.zm_tesla_max_arcs = int( zm_get_var( "tesla_max_arcs", 5 ) );
	level.zm_tesla_radius_sq = 62500; // 250 units
	level.zm_attractors = [];
	level thread watch_player_grenades();
}

watch_player_grenades()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread player_grenade_watch();
	}
}

player_grenade_watch()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "grenade_fire", grenade, weaponName );
		if ( !isDefined( grenade ) || !isDefined( weaponName ) )
		{
			continue;
		}
		if ( weaponName == "zombie_cymbal_monkey" || weaponName == "monkeybomb_mp" )
		{
			grenade thread attractor_think( self, 8.0, 480, false );
		}
		else if ( weaponName == "zombie_black_hole_bomb" )
		{
			grenade thread attractor_think( self, 7.0, 520, true );
		}
		else if ( weaponName == "zombie_teleporter_zm" || weaponName == "zm_teleporter_grenade" )
		{
			grenade thread teleporter_grenade_think( self );
		}
		else if ( weaponName == "zombie_eel_zm" || weaponName == "zm_eel_bomb" )
		{
			grenade thread eel_shock_think( self );
		}
	}
}

teleporter_grenade_think( owner )
{
	self endon( "death" );
	level endon( "game_ended" );
	wait 1.2;
	if ( !isDefined( self ) || !isDefined( owner ) || !isAlive( owner ) )
	{
		return;
	}
	dest = zm_safe_ground( self.origin ) + ( 0, 0, 12 );
	maps\mp\gametypes\_zm_audio::zm_play_fx( "powerup_wave", dest );
	owner setOrigin( dest );
	owner iprintln( "Teleported!" );
}

eel_shock_think( owner )
{
	self endon( "death" );
	level endon( "game_ended" );
	wait 1.0;
	if ( !isDefined( self ) )
	{
		return;
	}
	origin = self.origin;
	maps\mp\gametypes\_zm_audio::zm_play_fx( "tesla_impact", origin );
	endTime = getTime() + 5000;
	while ( getTime() < endTime )
	{
		for ( i = 0; i < level.zm_active_zombies.size; i++ )
		{
			z = level.zm_active_zombies[ i ];
			if ( isDefined( z ) && isAlive( z ) && distanceSquared( z.origin, origin ) <= 40000 )
			{
				z doDamage( 60, origin, owner, owner, "MOD_PROJECTILE_SPLASH", "zombie_eel_zm" );
			}
		}
		wait 0.5;
	}
}

deploy_auto_turret( owner, origin )
{
	if ( !isDefined( owner ) )
	{
		return;
	}
	pos = zm_safe_ground( origin );
	owner iprintln( "Auto-turret active (15s)." );
	endTime = getTime() + 15000;
	while ( getTime() < endTime )
	{
		target = find_nearest_unhit_zombie( pos, [], 360000 );
		if ( isDefined( target ) )
		{
			target doDamage( 45, pos, owner, owner, "MOD_RIFLE_BULLET", "auto_turret_zm" );
		}
		wait 0.35;
	}
}

detonate_rc_bomb( owner, origin )
{
	if ( !isDefined( owner ) )
	{
		return;
	}
	pos = zm_safe_ground( origin );
	if ( !codol_rcBoundsWouldTelefrag( pos ) )
	{
		maps\mp\gametypes\_zm_audio::zm_play_fx( "brute_death", pos );
		codol_radiusdamage( pos, 260, 600, 150, owner, "MOD_EXPLOSIVE", "rcbomb_zm" );
	}
}

attractor_think( owner, duration, radius, pullKill )
{
	self endon( "death" );
	level endon( "game_ended" );
	wait 1.2;
	if ( !isDefined( self ) )
	{
		return;
	}
	point = zm_safe_ground( self.origin );
	node = spawnStruct();
	node.origin = point;
	node.owner = owner;
	level.zm_attractors[ level.zm_attractors.size ] = node;

	endTime = getTime() + int( duration * 1000 );
	radSq = radius * radius;
	while ( getTime() < endTime )
	{
		if ( pullKill )
		{
			black_hole_pull_step( point, radSq, owner );
		}
		wait 0.25;
	}

	level.zm_attractors = zm_load_array_remove( level.zm_attractors, node );
	if ( !pullKill )
	{
		codol_radiusdamage( point, 220, 400, 120, owner, "MOD_EXPLOSIVE", "monkeybomb_mp" );
	}
}

black_hole_pull_step( point, radSq, owner )
{
	if ( !isDefined( level.zm_active_zombies ) )
	{
		return;
	}
	for ( i = 0; i < level.zm_active_zombies.size; i++ )
	{
		z = level.zm_active_zombies[ i ];
		if ( !isDefined( z ) || !isAlive( z ) )
		{
			continue;
		}
		dSq = distanceSquared( z.origin, point );
		if ( dSq <= 4900 )
		{
			z doDamage( z.health + 1000, point, owner, owner, "MOD_EXPLOSIVE", "zombie_black_hole_bomb" );
		}
		else if ( dSq <= radSq )
		{
			z setGoalPos( point );
		}
	}
}

get_active_attractor( origin )
{
	if ( !isDefined( level.zm_attractors ) || level.zm_attractors.size == 0 )
	{
		return undefined;
	}
	return zm_get_closest_struct( origin, level.zm_attractors );
}

maybe_chain_tesla( startEnt, attacker, weaponName )
{
	if ( !isDefined( weaponName ) || !isDefined( attacker ) )
	{
		return;
	}
	if ( weaponName != "scarsaprtesla_mp" && weaponName != "tesla_gun_zm" && weaponName != "tesla_gun_upgraded" )
	{
		return;
	}
	if ( !isDefined( startEnt ) || !isDefined( level.zm_active_zombies ) )
	{
		return;
	}
	hit = [];
	hit[ hit.size ] = startEnt;
	cur = startEnt.origin;
	for ( arc = 0; arc < level.zm_tesla_max_arcs; arc++ )
	{
		next = find_nearest_unhit_zombie( cur, hit, level.zm_tesla_radius_sq );
		if ( !isDefined( next ) )
		{
			return;
		}
		hit[ hit.size ] = next;
		cur = next.origin;
		maps\mp\gametypes\_zm_audio::zm_play_fx( "tesla_impact", cur );
		next doDamage( next.health + 200, cur, attacker, attacker, "MOD_PROJECTILE_SPLASH", weaponName );
		maps\mp\gametypes\_zm_audio::zm_play_fx( "tesla_death", cur );
		attacker add_points( 40 );
	}
}

find_nearest_unhit_zombie( origin, hitList, maxDistSq )
{
	best = undefined;
	bestDistSq = maxDistSq;
	for ( i = 0; i < level.zm_active_zombies.size; i++ )
	{
		z = level.zm_active_zombies[ i ];
		if ( !isDefined( z ) || !isAlive( z ) || zm_array_contains( hitList, z ) )
		{
			continue;
		}
		dSq = distanceSquared( origin, z.origin );
		if ( dSq < bestDistSq )
		{
			bestDistSq = dSq;
			best = z;
		}
	}
	return best;
}
