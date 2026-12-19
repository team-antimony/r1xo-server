// Clean-room ZM core gamemode controller for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_zones;
#include maps\mp\gametypes\_zm_score;
#include maps\mp\gametypes\_zm_laststand;
#include maps\mp\gametypes\_zm_spawner;
#include maps\mp\gametypes\_zm_world;
#include maps\mp\gametypes\_zm_equipment;
#include maps\mp\gametypes\_zm_special;
#include maps\mp\gametypes\_zm_audio;
#include maps\mp\gametypes\_zm_barricades;

init()
{
	if ( isDefined( level.zm_initialized ) )
	{
		return;
	}
	level.zm_initialized = true;
	level.zm_mode = true;
	level.teamBased = false;
	level.zm_round = 1;
	level.zm_game_ended = false;
	level.zm_zones_list = [];

	init_weapon_pools();

	level.zm_powerup_model = "com_plasticcase_ammorefill_open";
	zm_precache_safe_model( level.zm_powerup_model );

	precacheMenu( "changeclass" );
	precacheMenu( "changeclass_marines" );

	level.zm_hitmarker_shader = "damage_feedback";
	zm_precache_safe_shader( level.zm_hitmarker_shader );

	init_vars();
	init_laststand();

	level.zm_spawn_points = getEntArray( "info_player_start", "classname" );
	if ( level.zm_spawn_points.size == 0 )
	{
		sp = common_scripts\utility::getstructarray( "initial_spawn_points", "targetname" );
		if ( isDefined( sp ) )
		{
			level.zm_spawn_points = sp;
		}
	}

	// Required for 3.19 snapshot entity/actor replication (CS 16).
	level.mapCenter = zm_compute_map_center();
	setMapCenter( level.mapCenter );
}

init_weapon_pools()
{
	level.zm_starter_pistols = [];
	level.zm_starter_pistols[ 0 ] = "m9_mp";
	level.zm_starter_pistols[ 1 ] = "usp_mp";
	level.zm_starter_pistols[ 2 ] = "m1911_mp";

	candidates = [];
	candidates[ candidates.size ] = "m9_mp";
	candidates[ candidates.size ] = "ak47_mp";
	candidates[ candidates.size ] = "m4_mp";
	candidates[ candidates.size ] = "mp5_mp";
	candidates[ candidates.size ] = "aa12zombie_mp";
	candidates[ candidates.size ] = "m4a1techzombie_mp";
	candidates[ candidates.size ] = "scarsaprtesla_mp";
	candidates[ candidates.size ] = "fragzombie_grenade_mp";
	candidates[ candidates.size ] = "flashzombie_grenade_mp";
	candidates[ candidates.size ] = "zombie_cymbal_monkey";
	candidates[ candidates.size ] = "monkeybomb_mp";

	level.zm_box_weapons = [];
	for ( i = 0; i < candidates.size; i++ )
	{
		if ( !zm_precache_safe_weapon( candidates[ i ] ) )
		{
			continue;
		}
		if ( candidates[ i ] != "fragzombie_grenade_mp" && candidates[ i ] != "flashzombie_grenade_mp" )
		{
			level.zm_box_weapons[ level.zm_box_weapons.size ] = candidates[ i ];
		}
	}
	zm_precache_safe_weapon( "m9_mp" );
}

main_start()
{
	init_hud();
	init_zones( level.zm_initial_zone );
	init_audio_fx();
	init_barricades();
	init_spawner();
	init_world();
	init_equipment();
	init_special();
	level thread round_loop();
	level thread watch_all_players_down();
}

player_connect()
{
	self endon( "disconnect" );
	self.pers["team"] = "allies";
	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.zm_downed = false;
	self.zm_bleedout_dead = false;
	self.zm_perks = [];
	self.zm_solo_revives_used = 0;

	spawn_player();
}

spawn_player()
{
	org = ( 0, 0, 32 );
	ang = ( 0, 0, 0 );
	if ( isDefined( level.zm_spawn_points ) && level.zm_spawn_points.size > 0 )
	{
		idx = self getEntityNumber() % level.zm_spawn_points.size;
		pt = level.zm_spawn_points[ idx ];
		org = pt.origin;
		if ( isDefined( pt.angles ) )
		{
			ang = pt.angles;
		}
	}
	self spawn( org, ang );
	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.maxhealth = 100;
	self.health = 100;
	self.zm_downed = false;
	self.zm_bleedout_dead = false;

	self takeAllWeapons();
	primary = self codol_getLoadoutWeapon( 0, 0 );
	if ( !zm_safe_weapon( primary ) )
	{
		primary = zm_pick_mounted_weapon( level.zm_starter_pistols, "m9_mp" );
	}
	else
	{
		precacheItem( primary );
	}
	self giveWeapon( primary );
	self giveMaxAmmo( primary );
	self setSpawnWeapon( primary );
	self switchToWeapon( primary );

	// Apply profile character when available; fail soft otherwise.
	self codol_applyProfileCharacter( "zm", primary );

	self init_player_score();
	self notify( "spawned_player" );
}

player_disconnect()
{
	self destroy_player_hud();
}

player_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( isDefined( eAttacker ) && isPlayer( eAttacker ) && eAttacker != self )
	{
		// No friendly fire in ZM.
		return;
	}
	if ( isDefined( self.zm_downed ) && self.zm_downed )
	{
		return;
	}
	if ( iDamage >= self.health )
	{
		self player_laststand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, 0 );
		return;
	}
	self finishPlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

player_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self destroy_player_hud();
	self.sessionstate = "spectator";
	self.zm_downed = false;
	self.zm_bleedout_dead = true;
}

round_loop()
{
	level endon( "game_ended" );
	wait 2.0;

	for ( ;; )
	{
		level.zm_powerup_drops_this_round = 0;
		reset_round_repair_caps();
		level thread pulse_round_banner( level.zm_round );
		players = zm_get_players();
		for ( i = 0; i < players.size; i++ )
		{
			players[ i ] iprintlnbold( "Round " + level.zm_round );
			// Respawn spectators at round start.
			if ( isDefined( players[ i ].zm_bleedout_dead ) && players[ i ].zm_bleedout_dead )
			{
				players[ i ] spawn_player();
			}
		}

		run_round_spawning( level.zm_round );
		wait_for_round_clear( level.zm_round );

		level notify( "end_of_round" );
		level.zm_round = level.zm_round + 1;
		intermission = zm_get_var( "zombie_intermission_time", 10.0 );
		zm_log( "Intermission " + intermission + "s before round " + level.zm_round );
		wait intermission;
	}
}

watch_all_players_down()
{
	level endon( "game_ended" );
	seenPlayer = false;
	for ( ;; )
	{
		wait 1.0;
		players = zm_get_players();
		if ( players.size > 0 )
		{
			seenPlayer = true;
		}
		if ( !seenPlayer )
		{
			continue;
		}
		alive = zm_get_alive_players();
		if ( players.size > 0 && alive.size == 0 )
		{
			zm_log( "All players downed/eliminated on round " + level.zm_round + "." );
			end_game();
			return;
		}
	}
}

end_game()
{
	if ( isDefined( level.zm_game_ended ) && level.zm_game_ended )
	{
		return;
	}
	level.zm_game_ended = true;
	level notify( "game_ended" );
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] iprintlnbold( "GAME OVER — Survived to Round " + level.zm_round );
	}
	wait 5.0;
	exitLevel( false );
}
