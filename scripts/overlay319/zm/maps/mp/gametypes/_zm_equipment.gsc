// Clean-room ZM elemental mines using verified retail 3.19 common_gametype_zm models & FX.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_equipment()
{
	level.zm_tesla_max_arcs = int( zm_get_var( "tesla_max_arcs", 5 ) );
	level.zm_tesla_radius_sq = 62500;
	level.zm_attractors = [];
	level.zm_active_mines = [];
	precache_mine_models();
	init_mine_fx();
	level thread watch_player_grenades();
	level thread cleanup_mines_on_end();
}

precache_mine_models()
{
	models = [];
	models[ 0 ] = "t5_bh_bomb_sh";
	models[ 1 ] = "t5_tf_bomb_sh";
	models[ 2 ] = "t5_tk_bomb_sh";
	models[ 3 ] = "t5_tp_bomb_sh";
	models[ 4 ] = "t5_ts_bomb_sh";
	models[ 5 ] = "t5_tz_bomb_sh";
	for ( i = 0; i < models.size; i++ )
	{
		if ( codol_isModelMounted( models[ i ] ) )
		{
			precacheModel( models[ i ] );
		}
	}
}

init_mine_fx()
{
	level.zm_mine_fx = [];
	level.zm_mine_fx[ "fire" ] = loadFx( "maps/zombie/fx_zombie_fire_trap_med_sh" );
	level.zm_mine_fx[ "ice" ] = loadFx( "maps/zombie/fx_freeze_trap_active_loop" );
	level.zm_mine_fx[ "ice_torso" ] = loadFx( "maps/zombie/fx_zombie_freeze_torso" );
	level.zm_mine_fx[ "ice_shatter" ] = loadFx( "weapon/freeze_gun/fx_freezegun_shatter" );
	level.zm_mine_fx[ "shock" ] = loadFx( "maps/zombie/fx_electro_connect" );
	level.zm_mine_fx[ "shock_kill" ] = loadFx( "maps/zombie/fx_zombie_tesla_shock" );
	level.zm_mine_fx[ "vortex" ] = loadFx( "maps/zombie/fx_zmb_blackhole_looping" );
	level.zm_mine_fx[ "vortex_end" ] = loadFx( "maps/zombie/fx_zmb_blackhole_implode" );
	level.zm_mine_fx[ "vortex_kill" ] = loadFx( "maps/zombie/fx_blackhole_zombie_breakup" );
	level.zm_mine_fx[ "shrink" ] = loadFx( "maps/zombie/fx_zombie_shrink_trap_looping" );
	level.zm_mine_fx[ "shrink_hit" ] = loadFx( "weapon/shrink_ray/zombie_shrink" );
	level.zm_mine_fx[ "unshrink" ] = loadFx( "weapon/shrink_ray/zombie_unshrink" );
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

spawn_mine_prop( modelName, origin, yaw )
{
	if ( !codol_isModelMounted( modelName ) )
	{
		return undefined;
	}
	prop = spawn( "script_model", origin );
	prop setModel( modelName );
	prop.angles = ( 0, yaw, 0 );
	level.zm_active_mines[ level.zm_active_mines.size ] = prop;
	return prop;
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

remove_mine_ent( ent )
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
	origin = zm_safe_ground( self.origin ) + ( 0, 0, 4 );
	prop = spawn_mine_prop( "t5_tf_bomb_sh", origin, 0 );
	fxEnt = register_mine_fx( "fire", origin + ( 0, 0, 4 ), 0 );
	endTime = getTime() + int( duration * 1000 );
	radSq = radius * radius;
	while ( getTime() < endTime )
	{
		snap = zm_copy_array( live_zombies() );
		for ( i = 0; i < snap.size; i++ )
		{
			z = snap[ i ];
			if ( isDefined( z ) && isAlive( z ) && distanceSquared( z.origin, origin ) <= radSq )
			{
				z.zm_death_kind = "napalm";
				z doDamage( 75, origin, owner, owner, 0, "MOD_BURNED", 0, "trap_fire_zm" );
			}
		}
		wait( 0.4 );
	}
	remove_mine_ent( fxEnt );
	remove_mine_ent( prop );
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
	z.zm_death_kind = "freeze";
	z.zm_saved_move_rate = z.moveplaybackrate;
	z.zm_saved_anim_rate = z.animplaybackrate;
	z.zm_frozen_until = getTime() + int( duration * 1000 );
	z.moveplaybackrate = 0.2;
	z.animplaybackrate = 0.2;
	z.needs_run_update = true;
	if ( isDefined( level.zm_mine_fx[ "ice_torso" ] ) )
	{
		playFxOnTag( level.zm_mine_fx[ "ice_torso" ], z, "j_spineupper" );
	}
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
		if ( isDefined( level.zm_mine_fx[ "ice_torso" ] ) )
		{
			stopFxOnTag( level.zm_mine_fx[ "ice_torso" ], self, "j_spineupper" );
		}
		if ( isDefined( self.zm_saved_move_rate ) )
		{
			self.moveplaybackrate = self.zm_saved_move_rate;
		}
		if ( isDefined( self.zm_saved_anim_rate ) )
		{
			self.animplaybackrate = self.zm_saved_anim_rate;
		}
		self.zm_frozen = false;
		self.needs_run_update = true;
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
	origin = zm_safe_ground( self.origin ) + ( 0, 0, 4 );
	prop = spawn_mine_prop( "t5_tz_bomb_sh", origin, 0 );
	fxEnt = register_mine_fx( "ice", origin + ( 0, 0, 4 ), 0 );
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
	remove_mine_ent( fxEnt );
	remove_mine_ent( prop );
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
	origin = zm_safe_ground( self.origin ) + ( 0, 0, 4 );
	prop = spawn_mine_prop( "t5_tk_bomb_sh", origin, yaw );
	axis = anglesToForward( ( 0, yaw, 0 ) );
	fxEnt = register_mine_fx( "shock", origin + ( 0, 0, 20 ), yaw );
	endTime = getTime() + int( duration * 1000 );
	while ( getTime() < endTime )
	{
		shock_mine_pulse( origin + ( 0, 0, 20 ), axis, halfWidth, owner );
		wait( 0.25 );
	}
	remove_mine_ent( fxEnt );
	remove_mine_ent( prop );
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
			z.zm_death_kind = "tesla";
			if ( isDefined( level.zm_mine_fx[ "shock_kill" ] ) )
			{
				playFxOnTag( level.zm_mine_fx[ "shock_kill" ], z, "j_spineupper" );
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
	prop = spawn_mine_prop( "t5_bh_bomb_sh", origin - ( 0, 0, 28 ), 0 );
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
	if ( isDefined( level.zm_mine_fx[ "vortex_end" ] ) )
	{
		playFx( level.zm_mine_fx[ "vortex_end" ], origin );
	}
	remove_mine_ent( fxEnt );
	remove_mine_ent( prop );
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
			z.zm_death_kind = "blackhole";
			if ( isDefined( level.zm_mine_fx[ "vortex_kill" ] ) )
			{
				playFx( level.zm_mine_fx[ "vortex_kill" ], point );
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
	if ( isDefined( level.zm_mine_fx[ "shrink_hit" ] ) )
	{
		playFx( level.zm_mine_fx[ "shrink_hit" ], z.origin + ( 0, 0, 32 ) );
	}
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
		if ( isDefined( level.zm_mine_fx[ "unshrink" ] ) )
		{
			playFx( level.zm_mine_fx[ "unshrink" ], self.origin + ( 0, 0, 24 ) );
		}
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
	origin = zm_safe_ground( self.origin ) + ( 0, 0, 4 );
	prop = spawn_mine_prop( "t5_ts_bomb_sh", origin, 0 );
	fxEnt = register_mine_fx( "shrink", origin + ( 0, 0, 8 ), 0 );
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
	remove_mine_ent( fxEnt );
	remove_mine_ent( prop );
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
