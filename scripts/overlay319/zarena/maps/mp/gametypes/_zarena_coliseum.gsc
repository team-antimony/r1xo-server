// Clean-room za_coliseum parity: pulse cannons, full roster, twin hammer revive, exo demon boss.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_coliseum_mechanics()
{
	if ( !za_is_coliseum() )
	{
		return;
	}
	if ( isDefined( level.za_coliseum_init ) && level.za_coliseum_init )
	{
		return;
	}
	level.za_coliseum_init = true;
	level.za_hammer_twins = [];
	if ( codol_isWeaponMounted( "warhammer_mp" ) )
	{
		precacheItem( "warhammer_mp" );
	}
	precacheString( &"ZARENA_TRAP_ACTIVATE" );
	precacheString( &"ZARENA_TRAP_COOLDOWN" );
	init_coliseum_pulse_cannons();
	init_coliseum_door_flames();
	level thread clear_coliseum_hints_on_end();
	za_log( "za_coliseum mechanics initialized (6 pulse cannons + door flames)" );
}

clear_coliseum_hints_on_end()
{
	level waittill( "zarena_end_game" );
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isDefined( p ) && isDefined( p.za_hint_owner ) )
		{
			p forceUseHintOff();
			p.za_hint_owner = undefined;
		}
	}
}

coliseum_turret_positions()
{
	pts = [];
	pts[ 0 ] = ( -605, -350, 192 );
	pts[ 1 ] = ( -605, 350, 192 );
	pts[ 2 ] = ( 0, 699, 192 );
	pts[ 3 ] = ( 0, -699, 192 );
	pts[ 4 ] = ( 605.5, -349.5, 192 );
	pts[ 5 ] = ( 605, 350, 192 );
	return pts;
}

init_coliseum_pulse_cannons()
{
	pts = coliseum_turret_positions();
	level.za_pulse_cannons = [];
	for ( i = 0; i < pts.size; i++ )
	{
		trig = spawn( "trigger_radius", pts[ i ], 0, 96, 128 );
		trig.za_cannon_id = i + 1;
		trig.za_cannon_origin = pts[ i ] + ( 0, 0, 72 );
		trig thread coliseum_pulse_cannon_think();
		level.za_pulse_cannons[ i ] = trig;
	}
}

coliseum_pulse_cannon_think()
{
	level endon( "zarena_end_game" );
	cooldownUntil = 0;
	for ( ;; )
	{
		wait( 0.2 );
		ready = getTime() >= cooldownUntil;
		update_cannon_prompts( self.origin, self.za_cannon_id, ready );
		if ( !ready )
		{
			continue;
		}
		shooter = find_cannon_user( self.origin );
		if ( !isDefined( shooter ) )
		{
			continue;
		}
		if ( !maps\mp\gametypes\_zarena::za_spend_points( shooter, 250 ) )
		{
			shooter iprintln( "Need 250 points to fire Pulse Cannon." );
			cooldownUntil = getTime() + 1000;
			continue;
		}
		fire_pulse_cannon( self.za_cannon_origin, shooter, self.za_cannon_id );
		cooldownUntil = getTime() + 6000;
	}
}

update_cannon_prompts( origin, cannonId, ready )
{
	ownerTag = "cannon_" + cannonId;
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		near = za_player_valid( p ) && distanceSquared( p.origin, origin ) <= 10000;
		if ( near && ( !isDefined( p.za_hint_owner ) || p.za_hint_owner == ownerTag ) )
		{
			show_cannon_hint( p, ownerTag, ready );
		}
		else if ( isDefined( p.za_hint_owner ) && p.za_hint_owner == ownerTag )
		{
			p forceUseHintOff();
			p.za_hint_owner = undefined;
			p.za_cannon_hint_ready = undefined;
		}
	}
}

show_cannon_hint( p, ownerTag, ready )
{
	if ( isDefined( p.za_hint_owner ) && p.za_hint_owner == ownerTag && isDefined( p.za_cannon_hint_ready ) && p.za_cannon_hint_ready == ready )
	{
		return;
	}
	if ( ready )
	{
		p forceUseHintOn( &"ZARENA_TRAP_ACTIVATE" );
	}
	else
	{
		p forceUseHintOn( &"ZARENA_TRAP_COOLDOWN" );
	}
	p.za_hint_owner = ownerTag;
	p.za_cannon_hint_ready = ready;
}

find_cannon_user( origin )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( distanceSquared( p.origin, origin ) <= 10000 && p useButtonPressed() )
		{
			return p;
		}
	}
	return undefined;
}

fire_pulse_cannon( origin, attacker, cannonId )
{
	za_log( "pulse cannon " + cannonId + " fired by " + attacker.name );
	if ( isDefined( level._effect[ "za_lightning" ] ) )
	{
		playFX( level._effect[ "za_lightning" ], origin );
	}
	if ( isDefined( level._effect[ "za_shock" ] ) )
	{
		playFX( level._effect[ "za_shock" ], origin );
	}
	if ( !isDefined( level.zarena_enemies ) )
	{
		return;
	}
	snap = za_copy_array( level.zarena_enemies );
	hits = 0;
	for ( i = 0; i < snap.size; i++ )
	{
		ai = snap[ i ];
		if ( !isDefined( ai ) || !isAlive( ai ) )
		{
			continue;
		}
		if ( distanceSquared( ai.origin, origin ) <= 640000 )
		{
			if ( isDefined( level._effect[ "za_shock" ] ) )
			{
				playFX( level._effect[ "za_shock" ], ai.origin + ( 0, 0, 36 ) );
			}
			ai doDamage( 600, origin, attacker, attacker, 0, "MOD_EXPLOSIVE" );
			hits = hits + 1;
		}
	}
	attacker iprintln( "Pulse Cannon #" + cannonId + " hit " + hits + " enemies!" );
}

init_coliseum_door_flames()
{
	trigs = getEntArray( "door_flames", "targetname" );
	for ( i = 0; i < trigs.size; i++ )
	{
		trigs[ i ] thread door_flame_hazard_think();
	}
}

door_flame_hazard_think()
{
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( 8.0 + randomInt( 6 ) );
		if ( isDefined( level._effect[ "za_fire" ] ) )
		{
			playFX( level._effect[ "za_fire" ], self.origin );
		}
		players = za_get_alive_players();
		for ( i = 0; i < players.size; i++ )
		{
			if ( players[ i ] isTouching( self ) )
			{
				players[ i ] doDamage( 12, self.origin, self, self, 0, "MOD_UNKNOWN" );
			}
		}
	}
}

coliseum_wave_specials( wave )
{
	if ( wave <= 6 )
	{
		return coliseum_specials_early( wave );
	}
	if ( wave <= 12 )
	{
		return coliseum_specials_mid( wave );
	}
	return coliseum_specials_late( wave );
}

coliseum_specials_early( wave )
{
	s = [];
	if ( wave == 1 )
	{
		s[ 0 ] = "Crawler";
		s[ 1 ] = "Hazmat";
	}
	else if ( wave == 2 )
	{
		s[ 0 ] = "ColTank";
		s[ 1 ] = "Crawler";
		s[ 2 ] = "FireDog";
	}
	else if ( wave == 3 )
	{
		s[ 0 ] = "Flier";
		s[ 1 ] = "Hazmat";
		s[ 2 ] = "Devil";
	}
	else if ( wave == 4 )
	{
		s[ 0 ] = "FireDog";
		s[ 1 ] = "FireDog";
		s[ 2 ] = "ColTank";
		s[ 3 ] = "Flier";
	}
	else if ( wave == 5 )
	{
		s[ 0 ] = "Devil";
		s[ 1 ] = "Devil";
		s[ 2 ] = "Hazmat";
		s[ 3 ] = "Crawler";
	}
	else if ( wave == 6 )
	{
		s[ 0 ] = "ColTank";
		s[ 1 ] = "ColTank";
		s[ 2 ] = "FireDog";
		s[ 3 ] = "Flier";
		s[ 4 ] = "Hazmat";
	}
	return s;
}

coliseum_specials_mid( wave )
{
	s = [];
	if ( wave == 7 )
	{
		// Paired yellow hammer mini-boss wave (retail hero CSV miniboss wave 7).
		s[ 0 ] = "HammerTwin";
		s[ 1 ] = "HammerTwin";
		s[ 2 ] = "Hazmat";
		s[ 3 ] = "Devil";
	}
	else if ( wave == 8 || wave == 9 )
	{
		s[ 0 ] = "Flier";
		s[ 1 ] = "Flier";
		s[ 2 ] = "FireDog";
		s[ 3 ] = "ColTank";
		s[ 4 ] = "Devil";
	}
	else if ( wave == 10 || wave == 11 )
	{
		s[ 0 ] = "Hazmat";
		s[ 1 ] = "Hazmat";
		s[ 2 ] = "Devil";
		s[ 3 ] = "Devil";
		s[ 4 ] = "Crawler";
		s[ 5 ] = "FireDog";
	}
	else if ( wave == 12 )
	{
		s[ 0 ] = "HammerTwin";
		s[ 1 ] = "HammerTwin";
		s[ 2 ] = "Flier";
		s[ 3 ] = "ColTank";
	}
	return s;
}

coliseum_specials_late( wave )
{
	s = [];
	if ( wave == 13 || wave == 14 )
	{
		s[ 0 ] = "ColTank";
		s[ 1 ] = "FireDog";
		s[ 2 ] = "Flier";
		s[ 3 ] = "Hazmat";
		s[ 4 ] = "Devil";
	}
	else if ( wave == 15 )
	{
		s[ 0 ] = "HammerTwin";
		s[ 1 ] = "HammerTwin";
		s[ 2 ] = "FireDog";
		s[ 3 ] = "Flier";
		s[ 4 ] = "Devil";
	}
	else
	{
		s[ 0 ] = "ColTank";
		s[ 1 ] = "ColTank";
		s[ 2 ] = "Hazmat";
		s[ 3 ] = "Devil";
		s[ 4 ] = "Flier";
		s[ 5 ] = "FireDog";
	}
	return s;
}

configure_coliseum_species( ai, species )
{
	if ( species == "col_tank" )
	{
		ai.za_col_tank = true;
		ai setModelScale( 1.2 );
		ai thread za_col_fx_loop( "za_sparks", 0.9 );
	}
	else if ( species == "crawler" )
	{
		ai.za_crawler = true;
		ai setModelScale( 0.65 );
	}
	else if ( species == "hazmat" )
	{
		ai.za_hazmat = true;
		ai thread za_col_fx_loop( "za_nova_cloud", 1.5 );
	}
	else if ( species == "fire_dog" )
	{
		ai.za_fire_dog = true;
		ai thread za_col_fx_loop( "za_fire_body", 0.45 );
		ai thread col_fire_dog_spit_loop();
	}
	else if ( species == "flier" )
	{
		ai.za_flier = true;
		ai setModelScale( 0.78 );
		maps\mp\gametypes\_zarena_hud::announce_species_once( "flier" );
		ai thread flier_hover_loop();
	}
	else if ( species == "devil" )
	{
		ai.za_devil = true;
		ai setModelScale( 0.70 );
		ai thread devil_scream_explode_loop();
	}
	else if ( species == "hammer_twin" )
	{
		setup_hammer_twin( ai );
	}
}

za_col_fx_loop( fxKey, interval )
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

col_fire_dog_spit_loop()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( 3.2 );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		target = za_get_closest_player( self.origin );
		if ( !isDefined( target ) || distanceSquared( self.origin, target.origin ) > 360000 )
		{
			continue;
		}
		if ( isDefined( level._effect[ "za_fire_torso" ] ) )
		{
			playFX( level._effect[ "za_fire_torso" ], target.origin + ( 0, 0, 24 ) );
		}
		target doDamage( 12, self.origin, self, self, 0, "MOD_UNKNOWN" );
	}
}

flier_hover_loop()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( 0.6 );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		if ( isDefined( level._effect[ "za_sparks" ] ) )
		{
			playFX( level._effect[ "za_sparks" ], self.origin + ( 0, 0, 96 ) );
		}
		target = za_get_closest_player( self.origin );
		if ( isDefined( target ) && distanceSquared( self.origin, target.origin ) < 16384 )
		{
			target doDamage( 10, self.origin, self, self, 0, "MOD_MELEE" );
		}
	}
}

devil_scream_explode_loop()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	screamed = false;
	for ( ;; )
	{
		wait( 0.25 );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		target = za_get_closest_player( self.origin );
		if ( !isDefined( target ) )
		{
			continue;
		}
		dSq = distanceSquared( self.origin, target.origin );
		if ( !screamed && dSq < 62500 )
		{
			screamed = true;
			maps\mp\gametypes\_zarena_hud::announce( "za_m1_zombie_blow_1" );
		}
		if ( dSq <= 10000 )
		{
			self devil_detonate();
			self doDamage( self.health + 1000, self.origin );
			return;
		}
	}
}

devil_detonate()
{
	if ( isDefined( self.za_devil_exploded ) && self.za_devil_exploded )
	{
		return;
	}
	self.za_devil_exploded = true;
	origin = self.origin + ( 0, 0, 24 );
	if ( isDefined( level._effect[ "za_explosion" ] ) )
	{
		playFX( level._effect[ "za_explosion" ], origin );
	}
	if ( isDefined( level._effect[ "za_nova_cloud" ] ) )
	{
		playFX( level._effect[ "za_nova_cloud" ], origin );
	}
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( distanceSquared( players[ i ].origin, origin ) < 25600 )
		{
			players[ i ] doDamage( 45, origin, self, self, 0, "MOD_GRENADE_SPLASH" );
		}
	}
}

on_coliseum_actor_killed( actor )
{
	if ( isDefined( actor.za_devil ) && actor.za_devil )
	{
		actor devil_detonate();
	}
	if ( isDefined( actor.za_hazmat ) && actor.za_hazmat )
	{
		level thread spawn_nova_gas_cloud( actor.origin );
	}
	if ( isDefined( actor.za_hammer_twin ) && actor.za_hammer_twin )
	{
		level.za_hammer_twins = za_remove_item( level.za_hammer_twins, actor );
	}
}

spawn_nova_gas_cloud( origin )
{
	level endon( "zarena_end_game" );
	if ( isDefined( level._effect[ "za_nova_cloud" ] ) )
	{
		playFX( level._effect[ "za_nova_cloud" ], origin + ( 0, 0, 24 ) );
	}
	for ( tick = 0; tick < 6; tick++ )
	{
		players = za_get_alive_players();
		for ( i = 0; i < players.size; i++ )
		{
			if ( distanceSquared( players[ i ].origin, origin ) < 22500 )
			{
				players[ i ] doDamage( 8, origin, undefined, undefined, 0, "MOD_GAS" );
			}
		}
		wait( 0.8 );
	}
}

setup_hammer_twin( ai )
{
	ai.za_hammer_twin = true;
	ai.zarena_boss_kind = "hammer_twin";
	ai.za_twin_downed = false;
	ai.za_twin_maxhp = ai.maxhealth;
	ai setModelScale( 1.45 );
	if ( !isDefined( level.za_hammer_twins ) )
	{
		level.za_hammer_twins = [];
	}
	level.za_hammer_twins[ level.za_hammer_twins.size ] = ai;
	ai thread za_col_fx_loop( "za_fire", 1.0 );
	if ( level.za_hammer_twins.size == 1 )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_hammer_twins" );
	}
	za_log( "hammer twin spawned active=" + level.za_hammer_twins.size );
}

hammer_twin_intercept_lethal( ai, dmg )
{
	if ( !isDefined( ai.za_hammer_twin ) || !ai.za_hammer_twin )
	{
		return false;
	}
	if ( isDefined( ai.za_bookkeeping_death ) && ai.za_bookkeeping_death )
	{
		return false;
	}
	if ( dmg < ai.health )
	{
		return false;
	}
	if ( all_other_twins_downed( ai ) )
	{
		level thread finalize_all_hammer_twins();
		return false;
	}
	if ( !( isDefined( ai.za_twin_downed ) && ai.za_twin_downed ) )
	{
		ai thread hammer_twin_downed_window();
	}
	return true;
}

all_other_twins_downed( selfTwin )
{
	if ( !isDefined( level.za_hammer_twins ) )
	{
		return true;
	}
	for ( i = 0; i < level.za_hammer_twins.size; i++ )
	{
		other = level.za_hammer_twins[ i ];
		if ( !isDefined( other ) || !isAlive( other ) || other == selfTwin )
		{
			continue;
		}
		if ( !( isDefined( other.za_twin_downed ) && other.za_twin_downed ) )
		{
			return false;
		}
	}
	return true;
}

hammer_twin_downed_window()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	self.za_twin_downed = true;
	self.health = 10;
	self.ignoreall = true;
	za_log( "hammer twin downed; 10s window to kill partner!" );
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] iprintlnbold( "Hammer Twin downed! Kill the other within 10s!" );
	}
	for ( t = 0; t < 20; t++ )
	{
		wait( 0.5 );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		if ( all_other_twins_downed( self ) )
		{
			level thread finalize_all_hammer_twins();
			return;
		}
	}
	// Partner survived the window -> revive fallen twin at 50% HP.
	self.za_twin_downed = false;
	self.ignoreall = false;
	self.health = int( self.za_twin_maxhp * 0.5 );
	za_log( "hammer twin revived by partner at hp=" + self.health );
	if ( isDefined( level._effect[ "za_transform" ] ) )
	{
		playFX( level._effect[ "za_transform" ], self.origin + ( 0, 0, 32 ) );
	}
}

finalize_all_hammer_twins()
{
	if ( !isDefined( level.za_hammer_twins ) )
	{
		return;
	}
	list = level.za_hammer_twins;
	level.za_hammer_twins = [];
	for ( i = 0; i < list.size; i++ )
	{
		t = list[ i ];
		if ( isDefined( t ) && isAlive( t ) )
		{
			t.za_bookkeeping_death = true;
			t doDamage( t.health + 1000, t.origin );
		}
	}
	za_log( "all hammer twins defeated together" );
}

coliseum_boss_points()
{
	pts = [];
	pts[ 0 ] = ( -704, 0, 360 );
	pts[ 1 ] = ( 0, -704, 360 );
	pts[ 2 ] = ( 704, 0, 360 );
	pts[ 3 ] = ( 0, 704, 360 );
	return pts;
}

run_coliseum_boss_wave( wave )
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

	spawn_exo_ring_entrance_fx();
	introPos = ( 0, 0, 448 );
	hp = getDvarInt( "zarena_exo_boss_hp", 15000 );
	boss = maps\mp\gametypes\_zarena_spawner::spawn_enemy( introPos, hp, "exo_boss", "sprint" );
	if ( !isDefined( boss ) )
	{
		za_log( "exo demon boss spawn failed" );
		level.zarena_wave_active = false;
		maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
		return;
	}
	setup_exo_boss( boss, hp );
	boss thread exo_boss_stage_loop( hp );
	boss thread maps\mp\gametypes\_zarena_spawner::boss_hud_watch( boss, hp );
	wait_exo_boss_finish( boss, hp );
}

spawn_exo_ring_entrance_fx()
{
	if ( isDefined( level._effect[ "za_transform" ] ) )
	{
		playFX( level._effect[ "za_transform" ], ( 0, 0, 191 ) );
		playFX( level._effect[ "za_transform" ], ( 0, 0, 448 ) );
	}
	if ( isDefined( level._effect[ "za_aerial_exp" ] ) )
	{
		playFX( level._effect[ "za_aerial_exp" ], ( -4, 10, 920 ) );
	}
	for ( a = 0; a < 360; a = a + 45 )
	{
		p = ( cos( a ) * 360, sin( a ) * 360, 420 );
		if ( isDefined( level._effect[ "za_fire" ] ) )
		{
			playFX( level._effect[ "za_fire" ], p );
		}
	}
}

setup_exo_boss( boss, hp )
{
	boss.targetname = "zarena_boss";
	boss.zarena_boss_kind = "exo_boss";
	boss setModelScale( 2.1 );
	level.zarena_boss = boss;
	level.zarena_boss_maxhp = hp;
	level.zarena_boss_alive = true;
	level.zarena_boss_actor = boss;
	boss thread za_col_fx_loop( "za_fire_body", 0.5 );
	za_log( "flying exosuit demon boss entered ring hp=" + hp );
}

exo_boss_stage_loop( maxhp )
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	pts = coliseum_boss_points();
	curStage = 0;
	for ( ;; )
	{
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		ratio = self.health / ( maxhp * 1.0 );
		stage = exo_stage_for_ratio( ratio );
		if ( stage != curStage )
		{
			curStage = stage;
			self exo_announce_stage( curStage );
		}
		self exo_execute_stage_attack( curStage, pts );
		wait( exo_stage_delay( curStage ) );
	}
}

exo_stage_for_ratio( ratio )
{
	if ( ratio > 0.80 )
	{
		return 1;
	}
	if ( ratio > 0.60 )
	{
		return 2;
	}
	if ( ratio > 0.40 )
	{
		return 3;
	}
	if ( ratio > 0.20 )
	{
		return 4;
	}
	return 5;
}

exo_stage_delay( stage )
{
	if ( stage >= 5 )
	{
		return 2.0;
	}
	if ( stage >= 4 )
	{
		return 2.6;
	}
	return 3.4;
}

exo_announce_stage( stage )
{
	za_log( "exo demon boss entered stage " + stage + "/5" );
	if ( stage == 2 )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_boss_firewave1" );
	}
	else if ( stage == 3 )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_boss_special_attack1" );
		exo_summon_adds();
	}
	else if ( stage == 4 )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_boss_firewave2" );
	}
	else if ( stage == 5 )
	{
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_boss_firewave3" );
	}
}

exo_execute_stage_attack( stage, pts )
{
	spot = pts[ randomInt( pts.size ) ];
	if ( stage == 1 || stage == 2 )
	{
		self forceTeleport( za_safe_ground( spot ), ( 0, randomInt( 360 ), 0 ) );
		if ( isDefined( level._effect[ "za_fire" ] ) )
		{
			playFX( level._effect[ "za_fire" ], self.origin + ( 0, 0, 48 ) );
		}
		target = za_get_closest_player( self.origin );
		if ( isDefined( target ) )
		{
			exo_fire_blast( target.origin, 22500, 18, self );
		}
	}
	else
	{
		if ( isDefined( level._effect[ "za_aerial_exp" ] ) )
		{
			playFX( level._effect[ "za_aerial_exp" ], ( 0, 0, 512 ) );
		}
		target = za_get_closest_player( self.origin );
		if ( isDefined( target ) )
		{
			exo_fire_blast( target.origin, 32400, 26, self );
		}
	}
}

exo_summon_adds()
{
	spawns = maps\mp\gametypes\_zarena_spawner::coliseum_spawn_points();
	for ( i = 0; i < 3; i++ )
	{
		org = za_safe_ground( spawns[ randomInt( spawns.size ) ] );
		spec = "crawler";
		if ( i == 1 )
		{
			spec = "devil";
		}
		else if ( i == 2 )
		{
			spec = "flier";
		}
		maps\mp\gametypes\_zarena_spawner::spawn_enemy( org, 320, spec, "run" );
	}
}

exo_fire_blast( spot, radSq, dmg, attacker )
{
	if ( isDefined( level._effect[ "za_explosion" ] ) )
	{
		playFX( level._effect[ "za_explosion" ], spot );
	}
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( distanceSquared( players[ i ].origin, spot ) < radSq )
		{
			players[ i ] doDamage( dmg, spot, attacker, attacker, 0, "MOD_EXPLOSIVE" );
		}
	}
}

wait_exo_boss_finish( boss, hp )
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
	maps\mp\gametypes\_zarena_spawner::cull_enemies();
	level.zarena_boss_alive = false;
	level.zarena_wave_active = false;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
	maps\mp\gametypes\_zarena_hud::update_boss_hud( 0, hp );
	maps\mp\gametypes\_zarena_spawner::sweep_corpses();
}
