// Clean-room Zarena core gamemode controller for za_island (r1xo-server 3.19).
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;
#include maps\mp\gametypes\_zarena_skills;
#include maps\mp\gametypes\_zarena_spawner;
#include maps\mp\gametypes\_zarena_events;
#include maps\mp\gametypes\_zarena_hud;

init()
{
	if ( isDefined( level.za_initialized ) )
	{
		return;
	}
	level.za_initialized = true;
	level.za_mode = true;
	level.teamBased = false;
	level.za_wave = 0;
	level.za_game_ended = false;
	level.za_total_waves = codol_host_wave_total();
	if ( level.za_total_waves <= 0 )
	{
		level.za_total_waves = 6;
	}

	precacheMenu( "changeclass" );
	precacheMenu( "changeclass_marines" );
	precacheItem( "m9_mp" );

	// Retail 3.19 configstring 16 map center (required for actor/entity replication).
	level.mapCenter = za_compute_map_center();
	setMapCenter( level.mapCenter );

	level.za_starts = getEntArray( "info_player_start", "classname" );
	za_set_hud_dvars( 0, 0, level.za_total_waves, 0, 0 );
	za_log( "Zarena init complete (total_waves=" + level.za_total_waves + ", mapCenter=" + level.mapCenter + ")." );
}

main_start()
{
	init_announcer();
	init_spawner();
	init_events();
	level thread wave_loop();
}

player_connect()
{
	self endon( "disconnect" );
	self.pers["team"] = "allies";
	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.za_points = 500;
	self.za_downed = false;
	self.kills = 0;
	self.pers["kills"] = 0;
	self.pers["score"] = 500;

	spawn_player();
	self init_player_skills();
}

spawn_player()
{
	org = ( -9192, -408, 184 );
	ang = ( 0, 45, 0 );
	if ( isDefined( level.za_starts ) && level.za_starts.size > 0 )
	{
		pt = level.za_starts[ self getEntityNumber() % level.za_starts.size ];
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
	self.za_downed = false;

	self takeAllWeapons();
	primary = self codol_getLoadoutWeapon( 0, 0 );
	if ( !za_safe_weapon( primary ) )
	{
		primary = "m9_mp";
	}
	else
	{
		precacheItem( primary );
	}
	self giveWeapon( primary );
	self giveMaxAmmo( primary );
	self setSpawnWeapon( primary );
	self switchToWeapon( primary );
	self notify( "spawned_player" );
}

player_disconnect()
{
}

player_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( isDefined( eAttacker ) && isPlayer( eAttacker ) && eAttacker != self )
	{
		return;
	}
	if ( isDefined( self.za_downed ) && self.za_downed )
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

player_laststand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self endon( "disconnect" );
	if ( isDefined( self.za_downed ) && self.za_downed )
	{
		return;
	}
	self.za_downed = true;
	self.health = 100;
	self iprintlnbold( "DOWNED! Recovering in 6s..." );
	wait 6.0;
	if ( isDefined( self ) && isDefined( self.za_downed ) && self.za_downed )
	{
		self.za_downed = false;
		self.health = self.maxhealth;
		self iprintlnbold( "Back in the fight!" );
	}
}

player_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self.za_downed = false;
	self spawn_player();
}

wave_loop()
{
	level endon( "game_ended" );
	// Note: za_island_zombieboss_kaiju has 134 bones > native 128 bone limit (C-side follow-up).
	for ( w = 1; w <= level.za_total_waves; w++ )
	{
		level.za_wave = w;
		nextMs = getTime() + 4000;
		za_set_hud_dvars( nextMs, w - 1, level.za_total_waves, 0, 0 );
		announce_countdown( 3 );
		wait 4.0;

		if ( w == level.za_total_waves )
		{
			announce( "za_m1_boss_intro1" );
		}
		run_wave_spawning( w, level.za_total_waves );
		wait_for_wave_clear( w, level.za_total_waves );

		codol_clearActorCorpses();
		present_wave_summary( w );
		award_wave_skills( w );
		za_set_hud_dvars( getTime() + 5000, w, level.za_total_waves, 1, 0 );
		wait 5.0;
	}
	announce( "za_m1_victory_recruit1" );
	za_log( "All waves cleared! Victory." );
	end_game();
}

end_game()
{
	if ( isDefined( level.za_game_ended ) && level.za_game_ended )
	{
		return;
	}
	level.za_game_ended = true;
	level notify( "game_ended" );
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] iprintlnbold( "ZARENA COMPLETE!" );
	}
	wait 5.0;
	exitLevel( false );
}
