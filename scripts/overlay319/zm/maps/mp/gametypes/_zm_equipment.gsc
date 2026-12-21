// Clean-room ZM elemental mine bombs (fire, ice, electric, black hole, shrink) and tesla chain.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_equipment()
{
	level.zm_tesla_max_arcs = int( zm_get_var( "tesla_max_arcs", 5 ) );
	level.zm_tesla_radius_sq = 62500;
	level.zm_attractors = [];
	level.zm_active_mines = [];
	level.zm_mine_fx = [];
	level.zm_mine_fx[ "fire" ] = loadFx( "env/fire/fx_fire_player_md" );
	level.zm_mine_fx[ "ice" ] = loadFx( "weapon/freeze_gun/fx_freezegun_crumple_ice" );
	level.zm_mine_fx[ "shock" ] = loadFx( "weapon/famasss/fx_wpn_electric_shock" );
	level.zm_mine_fx[ "vortex" ] = loadFx( "zombie/fx_kingpin_transform" );
	level.zm_mine_fx[ "shrink" ] = loadFx( "misc/fx_zombie_powerup_wave" );
	level.zm_mine_fx[ "kill" ] = loadFx( "weapon/tesla/fx_tesla_death" );
	level thread watch_player_grenades();
	level thread cleanup_mines_on_end();
}

cleanup_mines_on_end()
{
	level waittill( "game_ended" );
	if ( isDefined( level.zm_active_mines ) )
	{
		for ( i = 0; i < level.zm_active_mines.size; i++ )
		{
			if ( isDefined( level.zm_active_mines[ i ] ) )
			{
				level.zm_active_mines[ i ] delete();
			}
		}
		level.zm_active_mines = [];
	}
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
		self dispatch_mine_behavior( grenade, weaponName );
	}
}

dispatch_mine_behavior( grenade, weaponName )
{
	if ( weaponName == "trap_fire_zm" )
	{
		grenade thread fire_mine_think( self, 12.0, 140 );
	}
	else if ( weaponName == "trap_freeze_zm" )
	{
		grenade thread ice_mine_think( self, 8.0, 160 );
	}
	else if ( weaponName == "trap_shock_zm" )
	{
		grenade thread shock_mine_think( self, 10.0, 140 );
	}
	else if ( weaponName == "zombie_black_hole_bomb" )
	{
		grenade thread black_hole_mine_think( self, 7.0, 520 );
	}
	else if ( weaponName == "trap_shrink_zm" )
	{
		grenade thread shrink_mine_think( self, 6.0, 180 );
	}
	else if ( weaponName == "zombie_cymbal_monkey" || weaponName == "monkeybomb_mp" )
	{
		grenade thread monkey_attractor_think( self, 8.0, 480 );
	}
}

register_mine_fx( fxKey, origin, yaw )
{
	if ( !isDefined( level.zm_mine_fx ) || !isDefined( level.zm_mine_fx[ fxKey ] ) )
	{
		return undefined;
	}
	forward = anglesToForward( ( 0, yaw, 0 ) );
	ent = spawnFx( level.zm_mine_fx[ fxKey ], origin, forward, ( 0, 0, 1 ) );
	if ( isDefined( ent ) )
	{
		triggerFx( ent );
		level.zm_active_mines[ level.zm_active_mines.size ] = ent;
	}
	return ent;
}

remove_mine_fx( ent )
{
	if ( !isDefined( ent ) )
	{
		return;
	}
	level.zm_active_mines = zm_load_array_remove( level.zm_active_mines, ent );
	ent delete();
}

live_zombies()
{
	if ( isDefined( level.zm_zombies ) )
	{
		return level.zm_zombies;
	}
	return [];
}

fire_mine_think( owner, duration, radius )
{
	level endon( "game_ended" );
	wait( 1.0 );
	if ( !isDefined( self ) )
	{
		return;
	}
	origin = zm_safe_ground( self.origin ) + ( 0, 0, 8 );
	fxEnt = register_mine_fx( "fire", origin, 0 );
	endTime = getTime() + int( duration * 1000 );
	radSq = radius * radius;
	while ( getTime() < endTime )
	{
		zombies = live_zombies();
		snap = zm_copy_array( zombies );
		for ( i = 0; i < snap.size; i++ )
		{
			z = snap[ i ];
			if ( isDefined( z ) && isAlive( z ) && distanceSquared( z.origin, origin ) <= radSq )
			{
				z doDamage( 75, origin, owner, owner, 0, "MOD_UNKNOWN", 0, "trap_fire_zm" );
			}
		}
		wait( 0.4 );
	}
	remove_mine_fx( fxEnt );
}

zm_copy_array( list )
{
	out = [];
	if ( !isDefined( list ) )
	{
		return out;
	}
	for ( i = 0; i < list.size; i++ )
	{
		out[ i ] = list[ i ];
	}
	return out;
}

apply_freeze_to_zombie( z, duration )
{
	if ( isDefined( z.zm_frozen ) && z.zm_frozen )
	{
		z.zm_frozen_until = getTime() + int( duration * 1000 );
		return;
	}
	z.zm_frozen = true;
	z.zm_saved_move_rate = z.moveplaybackrate;
	z.zm_saved_anim_rate = z.animplaybackrate;
	z.zm_frozen_until = getTime() + int( duration * 1000 );
	z.moveplaybackrate = 0.2;
	z.animplaybackrate = 0.2;
	z thread unfreeze_zombie_watch();
}

unfreeze_zombie_watch()
{
	self endon( "death" );
	level endon( "game_ended" );
	while ( isDefined( self ) && isAlive( self ) && getTime() < self.zm_frozen_until )
	{
		wait( 0.2 );
	}
	if ( isDefined( self ) && isAlive( self ) )
	{
		if ( isDefined( self.zm_saved_move_rate ) )
		{
			self.moveplaybackrate = self.zm_saved_move_rate;
		}
		if ( isDefined( self.zm_saved_anim_rate ) )
		{
			self.animplaybackrate = self.zm_saved_anim_rate;
		}
		self.zm_frozen = false;
	}
}

ice_mine_think( owner, duration, radius )
{
	level endon( "game_ended" );
	wait( 1.0 );
	if ( !isDefined( self ) )
	{
		return;
	}
	origin = zm_safe_ground( self.origin ) + ( 0, 0, 8 );
	fxEnt = register_mine_fx( "ice", origin, 0 );
	endTime = getTime() + int( duration * 1000 );
	radSq = radius * radius;
	while ( getTime() < endTime )
	{
		zombies = live_zombies();
		for ( i = 0; i < zombies.size; i++ )
		{
			z = zombies[ i ];
			if ( isDefined( z ) && isAlive( z ) && distanceSquared( z.origin, origin ) <= radSq )
			{
				apply_freeze_to_zombie( z, 4.0 );
			}
		}
		wait( 0.35 );
	}
	remove_mine_fx( fxEnt );
}

shock_mine_think( owner, duration, halfWidth )
{
	level endon( "game_ended" );
	wait( 1.0 );
	if ( !isDefined( self ) )
	{
		return;
	}
	yaw = 0;
	if ( isDefined( owner ) && isPlayer( owner ) )
	{
		yaw = owner getPlayerAngles()[ 1 ] + 90;
	}
	origin = zm_safe_ground( self.origin ) + ( 0, 0, 24 );
	axis = anglesToForward( ( 0, yaw, 0 ) );
	fxEnt = register_mine_fx( "shock", origin, yaw );
	endTime = getTime() + int( duration * 1000 );
	while ( getTime() < endTime )
	{
		shock_mine_pulse( origin, axis, halfWidth, owner );
		wait( 0.25 );
	}
	remove_mine_fx( fxEnt );
}

shock_mine_pulse( origin, axis, halfWidth, owner )
{
	snap = zm_copy_array( live_zombies() );
	for ( i = 0; i < snap.size; i++ )
	{
		z = snap[ i ];
		if ( !isDefined( z ) || !isAlive( z ) )
		{
			continue;
		}
		rel = z.origin - origin;
		along = rel[ 0 ] * axis[ 0 ] + rel[ 1 ] * axis[ 1 ];
		perp = rel[ 0 ] * ( 0 - axis[ 1 ] ) + rel[ 1 ] * axis[ 0 ];
		if ( abs( along ) <= halfWidth && abs( perp ) <= 42 && abs( rel[ 2 ] ) <= 64 )
		{
			if ( isDefined( level.zm_mine_fx[ "kill" ] ) )
			{
				playFx( level.zm_mine_fx[ "kill" ], z.origin + ( 0, 0, 36 ) );
			}
			z doDamage( z.health + 100, origin, owner, owner, 0, "MOD_PROJECTILE_SPLASH", 0, "trap_shock_zm" );
		}
	}
}

black_hole_mine_think( owner, duration, radius )
{
	level endon( "game_ended" );
	wait( 1.0 );
	if ( !isDefined( self ) )
	{
		return;
	}
	origin = zm_safe_ground( self.origin ) + ( 0, 0, 32 );
	fxEnt = register_mine_fx( "vortex", origin, 0 );
	node = spawnStruct();
	node.origin = origin;
	node.owner = owner;
	level.zm_attractors[ level.zm_attractors.size ] = node;
	endTime = getTime() + int( duration * 1000 );
	radSq = radius * radius;
	while ( getTime() < endTime )
	{
		black_hole_pull_step( origin, radSq, owner );
		wait( 0.2 );
	}
	level.zm_attractors = zm_load_array_remove( level.zm_attractors, node );
	remove_mine_fx( fxEnt );
}

black_hole_pull_step( point, radSq, owner )
{
	snap = zm_copy_array( live_zombies() );
	for ( i = 0; i < snap.size; i++ )
	{
		z = snap[ i ];
		if ( !isDefined( z ) || !isAlive( z ) )
		{
			continue;
		}
		dSq = distanceSquared( z.origin, point );
		if ( dSq <= 4900 )
		{
			if ( isDefined( level.zm_mine_fx[ "kill" ] ) )
			{
				playFx( level.zm_mine_fx[ "kill" ], point );
			}
			z doDamage( z.health + 1000, point, owner, owner, 0, "MOD_EXPLOSIVE", 0, "zombie_black_hole_bomb" );
		}
		else if ( dSq <= radSq )
		{
			dir = vectorNormalize( point - z.origin );
			step = z.origin + ( dir[ 0 ] * 28, dir[ 1 ] * 28, 0 );
			z forceTeleport( zm_safe_ground( step ), z.angles );
			z setGoalPos( point );
		}
	}
}

apply_shrink_to_zombie( z, duration )
{
	if ( isDefined( z.zm_shrunk ) && z.zm_shrunk )
	{
		z.zm_shrink_until = getTime() + int( duration * 1000 );
		return;
	}
	z.zm_shrunk = true;
	z.zm_saved_shrink_hp = z.health;
	z.zm_saved_shrink_rate = z.moveplaybackrate;
	z.zm_shrink_until = getTime() + int( duration * 1000 );
	z setModelScale( 0.4 );
	z.health = 1;
	z.moveplaybackrate = 0.5;
	z thread unshrink_zombie_watch();
}

unshrink_zombie_watch()
{
	self endon( "death" );
	level endon( "game_ended" );
	while ( isDefined( self ) && isAlive( self ) && getTime() < self.zm_shrink_until )
	{
		players = zm_get_valid_players();
		for ( p = 0; p < players.size; p++ )
		{
			if ( distanceSquared( players[ p ].origin, self.origin ) <= 2304 )
			{
				self doDamage( self.health + 100, players[ p ].origin, players[ p ], players[ p ], 0, "MOD_MELEE", 0, "trap_shrink_zm" );
				return;
			}
		}
		wait( 0.15 );
	}
	if ( isDefined( self ) && isAlive( self ) )
	{
		self setModelScale( 1.0 );
		if ( isDefined( self.zm_saved_shrink_hp ) && self.zm_saved_shrink_hp > 0 )
		{
			self.health = self.zm_saved_shrink_hp;
		}
		if ( isDefined( self.zm_saved_shrink_rate ) )
		{
			self.moveplaybackrate = self.zm_saved_shrink_rate;
		}
		self.zm_shrunk = false;
	}
}

shrink_mine_think( owner, duration, radius )
{
	level endon( "game_ended" );
	wait( 0.9 );
	if ( !isDefined( self ) )
	{
		return;
	}
	origin = zm_safe_ground( self.origin ) + ( 0, 0, 12 );
	fxEnt = register_mine_fx( "shrink", origin, 0 );
	radSq = radius * radius;
	zombies = live_zombies();
	for ( i = 0; i < zombies.size; i++ )
	{
		z = zombies[ i ];
		if ( isDefined( z ) && isAlive( z ) && distanceSquared( z.origin, origin ) <= radSq )
		{
			apply_shrink_to_zombie( z, duration );
		}
	}
	wait( 1.5 );
	remove_mine_fx( fxEnt );
}

monkey_attractor_think( owner, duration, radius )
{
	level endon( "game_ended" );
	wait( 1.2 );
	if ( !isDefined( self ) )
	{
		return;
	}
	point = zm_safe_ground( self.origin );
	node = spawnStruct();
	node.origin = point;
	node.owner = owner;
	level.zm_attractors[ level.zm_attractors.size ] = node;
	wait( duration * 1.0 );
	level.zm_attractors = zm_load_array_remove( level.zm_attractors, node );
	codol_radiusdamage( point, 220, 400, 120, owner, "monkeybomb_mp", "MOD_EXPLOSIVE" );
}

get_active_attractor( origin )
{
	if ( !isDefined( level.zm_attractors ) || level.zm_attractors.size == 0 )
	{
		return undefined;
	}
	return zm_get_closest_struct( origin, level.zm_attractors );
}
