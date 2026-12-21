// Clean-room za_island gameplay parity: warps, crabs, cicadas, cannon/pirate, kaiju boss.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_island_mechanics()
{
	if ( za_is_coliseum() )
	{
		return;
	}
	if ( isDefined( level.za_island_init ) && level.za_island_init )
	{
		return;
	}
	level.za_island_init = true;
	init_island_cannon_trigs();
	za_log( "za_island mechanics initialized" );
}

init_island_cannon_trigs()
{
	names = [];
	names[ 0 ] = "cannons_left_trig";
	names[ 1 ] = "cannons_center_trig";
	names[ 2 ] = "cannons_right_trig";
	for ( i = 0; i < names.size; i++ )
	{
		trigs = getEntArray( names[ i ], "targetname" );
		for ( j = 0; j < trigs.size; j++ )
		{
			trigs[ j ] thread island_cannon_use_think();
		}
	}
}

island_cannon_use_think()
{
	level endon( "zarena_end_game" );
	za_set_hint( self, "Hold Use to fire Cannon (200 pts)" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) )
		{
			continue;
		}
		if ( !isDefined( player.za_points ) || player.za_points < 200 )
		{
			player iprintln( "Need 200 points to fire cannon." );
			wait 0.4;
			continue;
		}
		player.za_points = player.za_points - 200;
		island_fire_cannon_barrage( self.origin, player );
		wait 4.0;
	}
}

island_fire_cannon_barrage( fromOrigin, attacker )
{
	maps\mp\gametypes\_zarena_hud::announce( "za_m1_kraken_cannons" );
	if ( isDefined( level._effect[ "za_aerial_exp" ] ) )
	{
		playFX( level._effect[ "za_aerial_exp" ], fromOrigin + ( 0, 0, 40 ) );
	}
	targetPos = fromOrigin - ( 1200, 0, 120 );
	if ( isDefined( level.zarena_boss_actor ) && isAlive( level.zarena_boss_actor ) )
	{
		targetPos = level.zarena_boss_actor.origin;
		level.zarena_boss_actor doDamage( 750, targetPos, attacker, attacker, "MOD_EXPLOSIVE", "none" );
	}
	else
	{
		island_cannon_splash( targetPos, attacker );
	}
	if ( isDefined( level._effect[ "za_explosion" ] ) )
	{
		playFX( level._effect[ "za_explosion" ], targetPos );
	}
}

island_cannon_splash( targetPos, attacker )
{
	if ( !isDefined( level.zarena_enemies ) )
	{
		return;
	}
	for ( i = 0; i < level.zarena_enemies.size; i++ )
	{
		ai = level.zarena_enemies[ i ];
		if ( isDefined( ai ) && isAlive( ai ) && distanceSquared( ai.origin, targetPos ) < 490000 )
		{
			ai doDamage( 400, targetPos, attacker, attacker, "MOD_EXPLOSIVE", "none" );
		}
	}
}

on_island_region_warp( wave, region )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( level._effect[ "za_transform" ] ) )
		{
			playFX( level._effect[ "za_transform" ], players[ i ].origin );
		}
	}
	if ( wave == 5 )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_pirate_intro1" );
		za_log( "first warp wave: pirate wraiths active" );
	}
	else if ( region == "cavern" )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_area_transition_cavern" );
	}
	else if ( region == "fortress" )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_area_transition_fort" );
	}
}

configure_island_species( ai, species )
{
	if ( species == "crab" )
	{
		ai.za_crab_armored = true;
		ai.za_crab_stunned = false;
		ai.za_crab_stun_accum = 0;
		ai.za_crab_stun_thresh = int( ai.maxhealth * 0.35 );
		if ( ai.za_crab_stun_thresh < 60 )
		{
			ai.za_crab_stun_thresh = 60;
		}
		ai setModelScale( 0.85 );
	}
	else if ( species == "bugger" )
	{
		ai.za_is_cicada = true;
		ai setModelScale( 0.72 );
		ai thread za_fx_aura_loop( "za_sparks", 0.55 );
	}
	else if ( species == "stop_sign" )
	{
		ai.za_stop_sign = true;
		ai setModelScale( 1.22 );
		ai thread za_fx_aura_loop( "za_sparks", 0.8 );
	}
	else if ( species == "dog" )
	{
		ai.za_fire_dog = true;
		ai thread za_fx_aura_loop( "za_fire_body", 0.45 );
		ai thread island_fire_dog_burn_loop();
	}
	else if ( species == "teleporter" )
	{
		ai.za_teleporter = true;
		ai thread island_teleporter_loop();
	}
	else if ( species == "pirate_wraith" )
	{
		ai.za_pirate_wraith = true;
		ai thread za_fx_aura_loop( "za_transform", 1.2 );
		ai thread island_teleporter_loop();
	}
	else if ( species == "cannon" )
	{
		ai thread island_cannoneer_attack_loop();
	}
}

za_fx_aura_loop( fxKey, interval )
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( interval );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		if ( isDefined( level._effect[ fxKey ] ) )
		{
			playFX( level._effect[ fxKey ], self.origin + ( 0, 0, 32 ) );
		}
	}
}

island_fire_dog_burn_loop()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( 1.2 );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		players = za_get_alive_players();
		for ( i = 0; i < players.size; i++ )
		{
			if ( distanceSquared( players[ i ].origin, self.origin ) < 12100 )
			{
				players[ i ] doDamage( 8, self.origin, self, self, "MOD_BURNED", "none" );
			}
		}
	}
}

island_teleporter_loop()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( 4.5 );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		target = za_get_closest_player( self.origin );
		if ( !isDefined( target ) )
		{
			continue;
		}
		if ( distanceSquared( self.origin, target.origin ) < 62500 )
		{
			continue;
		}
		island_blink_toward( target );
	}
}

island_blink_toward( target )
{
	if ( isDefined( level._effect[ "za_transform" ] ) )
	{
		playFX( level._effect[ "za_transform" ], self.origin + ( 0, 0, 24 ) );
	}
	dir = vectorNormalize( target.origin - self.origin );
	dest = za_safe_ground( target.origin - dir * 130 );
	self forceTeleport( dest, ( 0, vectortoangles( dir )[ 1 ], 0 ) );
	if ( isDefined( level._effect[ "za_transform" ] ) )
	{
		playFX( level._effect[ "za_transform" ], dest + ( 0, 0, 24 ) );
	}
}

island_cannoneer_attack_loop()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( 5.0 );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		target = za_get_closest_player( self.origin );
		if ( !isDefined( target ) || distanceSquared( self.origin, target.origin ) > 640000 )
		{
			continue;
		}
		spot = target.origin;
		if ( isDefined( level._effect[ "za_sparks" ] ) )
		{
			playFX( level._effect[ "za_sparks" ], self.origin + ( 0, 0, 56 ) );
		}
		wait( 0.8 );
		if ( isDefined( level._effect[ "za_explosion" ] ) )
		{
			playFX( level._effect[ "za_explosion" ], spot );
		}
		island_splash_players( spot, 16900, 22, self );
	}
}

island_splash_players( spot, radSq, dmg, attacker )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( distanceSquared( players[ i ].origin, spot ) < radSq )
		{
			players[ i ] doDamage( dmg, spot, attacker, attacker, "MOD_EXPLOSIVE", "none" );
		}
	}
}

crab_adjust_damage( ai, dmg, mod )
{
	if ( !isDefined( ai.za_crab_armored ) || !ai.za_crab_armored )
	{
		return dmg;
	}
	if ( isDefined( ai.za_crab_stunned ) && ai.za_crab_stunned )
	{
		return int( dmg * 3.0 );
	}
	stunBoost = dmg;
	if ( mod == "MOD_GRENADE_SPLASH" || mod == "MOD_EXPLOSIVE" || mod == "MOD_MELEE" )
	{
		stunBoost = int( dmg * 2.5 );
	}
	ai.za_crab_stun_accum = ai.za_crab_stun_accum + stunBoost;
	if ( ai.za_crab_stun_accum >= ai.za_crab_stun_thresh )
	{
		ai thread crab_enter_stun();
	}
	reduced = int( dmg * 0.25 );
	if ( reduced < 1 )
	{
		reduced = 1;
	}
	return reduced;
}

crab_enter_stun()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	if ( isDefined( self.za_crab_stunned ) && self.za_crab_stunned )
	{
		return;
	}
	self.za_crab_stunned = true;
	self.za_crab_stun_accum = 0;
	self setModelScale( 0.65 );
	self.angles = ( self.angles[ 0 ], self.angles[ 1 ], 180 );
	if ( isDefined( level._effect[ "za_ice" ] ) )
	{
		playFX( level._effect[ "za_ice" ], self.origin + ( 0, 0, 18 ) );
	}
	za_log( "crab stunned: belly weak-point exposed" );
	wait( 6.0 );
	if ( isDefined( self ) && isAlive( self ) )
	{
		self.za_crab_stunned = false;
		self setModelScale( 0.85 );
		self.angles = ( self.angles[ 0 ], self.angles[ 1 ], 0 );
	}
}

kaiju_attack_zones()
{
	zones = [];
	zones[ 0 ] = ( -9319, 454, 57 );
	zones[ 1 ] = ( -9223, -193, 65 );
	zones[ 2 ] = ( -9331, -675, 43 );
	zones[ 3 ] = ( -9000, 777, 139 );
	zones[ 4 ] = ( -8858, -119, 152 );
	zones[ 5 ] = ( -8956, -981, 152 );
	return zones;
}

run_island_boss_wave( wave )
{
	level endon( "zarena_end_game" );
	maps\mp\gametypes\_zarena_spawner::publish_region( wave );
	level.zarena_target_total = 1;
	level.zarena_killed = 0;
	level.zarena_spawned = 0;
	level.zarena_alive = 0;
	level.zarena_enemies = [];
	level.zarena_wave_active = true;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 1 );

	oceanPos = ( -9820, -112, 48 );
	hp = getDvarInt( "zarena_kraken_hp", 12000 );
	boss = maps\mp\gametypes\_zarena_spawner::spawn_enemy( oceanPos, hp, "kraken", "walk" );
	if ( !isDefined( boss ) )
	{
		za_log( "kaiju boss spawn failed" );
		level.zarena_wave_active = false;
		maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
		return;
	}
	setup_kaiju_boss( boss, hp );
	boss thread kaiju_combat_loop( hp );
	boss thread maps\mp\gametypes\_zarena_spawner::boss_hud_watch( boss, hp );
	wait_kaiju_finish( boss, hp );
}

setup_kaiju_boss( boss, hp )
{
	boss.targetname = "zarena_boss";
	boss.zarena_boss_kind = "kaiju";
	boss setModelScale( 2.4 );
	if ( codol_isModelMounted( "za_island_zombieboss_kaiju" ) )
	{
		// Retail model has 134 bones > native 128-part XAnimLoadFile cap (codol_sv_xanim.cpp:19).
		za_log( "kaiju model mounted; keeping safe base anim rig to avoid 128-part limit" );
	}
	level.zarena_boss = boss;
	level.zarena_boss_maxhp = hp;
	level.zarena_boss_alive = true;
	level.zarena_boss_actor = boss;
	maps\mp\gametypes\_zarena_hud::announce( "za_m1_kraken_intro1" );
	if ( isDefined( level._effect[ "za_aerial_exp" ] ) )
	{
		playFX( level._effect[ "za_aerial_exp" ], boss.origin + ( 0, 0, 64 ) );
	}
	za_log( "kaiju shark boss emerged hp=" + hp );
}

kaiju_combat_loop( maxhp )
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	zones = kaiju_attack_zones();
	submerged66 = false;
	submerged33 = false;
	for ( ;; )
	{
		wait( 3.5 );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		ratio = self.health / ( maxhp * 1.0 );
		if ( !submerged66 && ratio <= 0.66 )
		{
			submerged66 = true;
			self kaiju_submerge_and_minions();
			continue;
		}
		if ( !submerged33 && ratio <= 0.33 )
		{
			submerged33 = true;
			self kaiju_submerge_and_minions();
			continue;
		}
		self kaiju_pick_attack( zones );
	}
}

kaiju_pick_attack( zones )
{
	roll = randomInt( 4 );
	if ( roll == 0 )
	{
		spot = zones[ randomInt( 3 ) ];
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_kraken_slam" );
		self kaiju_telegraph_blast( spot, 62500, 35, "za_aerial_exp" );
	}
	else if ( roll == 1 )
	{
		spot = zones[ 3 + randomInt( 3 ) ];
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_kraken_breath1" );
		self kaiju_telegraph_blast( spot, 90000, 28, "za_fire" );
	}
	else if ( roll == 2 )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_kraken_swipe" );
		self kaiju_telegraph_blast( ( -9300, -68, 55 ), 122500, 30, "za_explosion" );
	}
	else
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_kraken_rocks1" );
		target = za_get_closest_player( self.origin );
		if ( isDefined( target ) )
		{
			self kaiju_telegraph_blast( target.origin, 48400, 24, "za_explosion" );
		}
	}
}

kaiju_telegraph_blast( spot, radSq, dmg, fxKey )
{
	if ( isDefined( level._effect[ "za_sparks" ] ) )
	{
		playFX( level._effect[ "za_sparks" ], spot + ( 0, 0, 20 ) );
	}
	wait( 1.2 );
	if ( isDefined( level._effect[ fxKey ] ) )
	{
		playFX( level._effect[ fxKey ], spot + ( 0, 0, 24 ) );
	}
	island_splash_players( spot, radSq, dmg, self );
}

kaiju_submerge_and_minions()
{
	maps\mp\gametypes\_zarena_hud::announce( "za_m1_kraken_minions" );
	self hide();
	self.ignoreme = true;
	wait( 2.0 );
	for ( i = 0; i < 3; i++ )
	{
		org = za_safe_ground( ( -9100 + randomInt( 300 ), -400 + randomInt( 800 ), 120 ) );
		maps\mp\gametypes\_zarena_spawner::spawn_enemy( org, 320, "crab", "run" );
	}
	wait( 2.5 );
	self show();
	self.ignoreme = false;
	if ( isDefined( level._effect[ "za_aerial_exp" ] ) )
	{
		playFX( level._effect[ "za_aerial_exp" ], self.origin + ( 0, 0, 64 ) );
	}
}

wait_kaiju_finish( boss, hp )
{
	deadline = getTime() + 300000;
	while ( level.zarena_boss_alive && getTime() < deadline && !level.game_ended )
	{
		wait( 0.25 );
	}
	if ( level.zarena_boss_alive && isDefined( boss ) && isAlive( boss ) )
	{
		boss.za_bookkeeping_death = true;
		boss doDamage( boss.health + 1000, boss.origin );
	}
	level.zarena_boss_alive = false;
	level.zarena_wave_active = false;
	level.zarena_alive = 0;
	level.zarena_enemies = [];
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
	maps\mp\gametypes\_zarena_hud::update_boss_hud( 0, hp );
	maps\mp\gametypes\_zarena_spawner::sweep_corpses();
}
