// Clean-room Zarena gametype core: lifecycle, backpack, regen, melee swap, wave loop, and match end.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;
#include maps\mp\gametypes\_zarena_waves;
#include maps\mp\gametypes\_zarena_skills;
#include maps\mp\gametypes\_zarena_hud;
#include maps\mp\gametypes\_zarena_spawner;
#include maps\mp\gametypes\_zarena_events;

init()
{
	if ( isDefined( level.za_initialized ) && level.za_initialized )
	{
		return;
	}
	level.za_initialized = true;
	level.zarena_difficulty = getDvarInt( "g_difficulty", 0 );
	level.zarena_total_waves = total_waves( level.zarena_difficulty );
	level.zarena_current_wave = 0;
	level.zarena_wave_remaining = 0;
	level.zarena_wave_active = false;
	level.zarena_skill_hint = 0;
	level.zarena_region = "beach";
	if ( za_is_coliseum() )
	{
		level.zarena_region = "coliseum";
	}
	level.zarena_insertion_done = false;
	level.game_ended = false;
	level.zarena_game_ended = false;
	level.zarena_boss_alive = false;
	level.za_hide_remaining = false;
	level.za_bite_caps = maps\mp\gametypes\_zarena_hooks::hook_bite_caps();

	precache_core_assets();
	maps\mp\gametypes\_zarena_hud::init_boss_hud();
	za_set_hud_dvars( 0, 0, level.zarena_total_waves, 0, 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3454", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3445", 0 );
	for ( slot = 1; slot <= 4; slot++ )
	{
		SetDvar( "ui_zarena_skill_list_" + slot, "" );
	}
	maps\mp\gametypes\_zarena_waves::set_dvar( "ui_zarena_region", level.zarena_region );
	za_apply_map_center();
	za_log( "init complete waves=" + level.zarena_total_waves + " region=" + level.zarena_region );
}

precache_core_assets()
{
	precacheShader( "black" );
	precacheShader( "white" );
	precacheShader( "damage_feedback" );
	precacheShader( "kill_feedback" );
	precacheShader( "damage_feedback_headshot" );
	precacheShader( "kill_feedback_headshot" );
	precacheString( &"MP_PLUS" );
	precacheMenu( "changeclass_marines" );
	precacheMenu( "changeclass" );
	precacheMenu( "zombiearena_levelup" );
	maps\mp\gametypes\_zarena_laststand::init_laststand_assets();
	precache_pve_assets();
}

start_game()
{
	if ( level.game_ended )
	{
		return;
	}
	init_spawner();
	init_announcer();
	init_events();
	maps\mp\gametypes\_zarena_hooks::hook_map_init();
	maps\mp\gametypes\_zarena_intro::init_launch_system();
	maps\mp\gametypes\_zarena_scoreboard::init_scoreboard_world();
	maps\mp\gametypes\_zarena_hud::init_boss_hud();
	setDvar( "codol_zarenaSplash", 0 );
	level thread wait_for_first_player();
}

wait_for_first_player()
{
	level endon( "zarena_end_game" );
	while ( !( isDefined( level.zarena_insertion_done ) && level.zarena_insertion_done ) && !level.game_ended )
	{
		wait( 0.25 );
	}
	if ( level.game_ended )
	{
		return;
	}
	maps\mp\gametypes\_zarena_hooks::hook_run_intro();
	if ( level.game_ended )
	{
		return;
	}
	level thread wave_loop();
}

levelMain()
{
	level.isSP = false;
	level.gameEnded = false;
	ents = getEntArray( "boss_hitzone_hint", "targetname" );
	for ( i = 0; i < ents.size; i++ )
	{
		ents[ i ] hide();
	}
}

player_connect()
{
	self endon( "disconnect" );
	self.statusicon = "";
	self sync_connect_dvars();
	self.za_points = 500;
	self.score = 500;
	self.kills = 0;
	self.deaths = 0;
	self.downs = 0;
	self.revives = 0;
	self.za_downed = false;
	self.laststand = false;
	self.zm_bled_out = false;
	self.ignoreme = false;
	self.ignoreAttacker = undefined;
	self.za_immune_until = 0;
	self.za_tokens_spent = 0;
	self.zarena_backpack_bag = 0;
	self.zarena_engine_laststand = false;
	if ( !isDefined( self.pers ) )
	{
		self.pers = [];
	}
	self.pers[ "team" ] = "allies";
	self.pers[ "score" ] = self.score;
	self.pers[ "kills" ] = 0;
	self init_player_skills();
	self thread zarena_stats_sync();
	self thread zarena_menu_response_watch();
	self thread zarena_talent_summary_watch();
	self thread maps\mp\gametypes\_zarena_skill_procs::watch_ultimate_and_summaries();
	level notify( "connected", self );
	self thread delayed_initial_spawn();
}

sync_connect_dvars()
{
	self setClientDvar( "3440", GetDvar( "3440" ) );
	self setClientDvar( "3441", GetDvar( "3441" ) );
	self setClientDvar( "3442", GetDvar( "3442" ) );
	self setClientDvar( "3443", GetDvar( "3443" ) );
	self setClientDvar( "3444", GetDvar( "3444" ) );
	self setClientDvar( "3454", GetDvar( "3454" ) );
	self setClientDvar( "3445", "0" );
	self setClientDvar( "3448", GetDvar( "3448" ) );
	self setClientDvar( "3449", GetDvar( "3449" ) );
	self setClientDvar( "3450", GetDvar( "3450" ) );
	self setClientDvar( "ui_zarena_region", level.zarena_region );
	self setClientDvar( "ui_opensummary", 0 );
	self setClientDvar( "ui_eog_show", 0 );
	self setClientDvar( "ui_match_complete", 0 );
	for ( slot = 1; slot <= 4; slot++ )
	{
		self setClientDvar( "ui_zarena_skill_list_" + slot, GetDvar( "ui_zarena_skill_list_" + slot ) );
	}
}

zarena_begin_flag()
{
	self endon( "disconnect" );
	self waittill( "begin" );
	self.zarena_begin_seen = true;
}

delayed_initial_spawn()
{
	self endon( "disconnect" );
	self.zarena_begin_seen = false;
	self thread zarena_begin_flag();
	waited = 0;
	while ( waited < 20 )
	{
		if ( isDefined( self.zarena_begin_seen ) && self.zarena_begin_seen )
		{
			break;
		}
		wait( 0.25 );
		waited = waited + 0.25;
	}
	za_log( "initial spawn wait " + waited + "s begin=" + self.zarena_begin_seen );
	if ( level.game_ended )
	{
		return;
	}
	if ( !( isDefined( self.isbot ) && self.isbot ) && !( isDefined( level.za_intro_complete ) && level.za_intro_complete ) )
	{
		self prompt_initial_backpack();
	}
	if ( isDefined( self.zarena_spawn_in_progress ) && self.zarena_spawn_in_progress )
	{
		return;
	}
	self.zarena_spawn_in_progress = true;
	self spawn_player();
	self.zarena_spawn_in_progress = false;
}

prompt_initial_backpack()
{
	self endon( "disconnect" );
	self.za_bag_picked = false;
	self openMenuNoMouse( "changeclass_marines" );
	deadline = getTime() + 20000;
	while ( getTime() < deadline && !level.game_ended )
	{
		if ( isDefined( self.za_bag_picked ) && self.za_bag_picked )
		{
			break;
		}
		wait( 0.1 );
	}
	self closeMenu( "changeclass_marines" );
}

zarena_menu_response_watch()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		self waittill( "menuresponse", menu, response );
		if ( menu == "changeclass_marines" || menu == "changeclass" )
		{
			self handle_backpack_response( menu, response );
		}
		else if ( menu == "zombiearena_levelup" || menu == "35" )
		{
			self handle_levelup_response( response );
		}
	}
}

handle_backpack_response( menu, response )
{
	// B-key mid-match class changes are only allowed between waves.
	if ( isDefined( level.zarena_wave_active ) && level.zarena_wave_active && isDefined( self.za_bag_picked ) && self.za_bag_picked )
	{
		self closeMenu( menu );
		return;
	}
	bag = -1;
	if ( response == "custom1" || response == "CLASS_CUSTOM1" ) bag = 0;
	else if ( response == "custom2" || response == "CLASS_CUSTOM2" ) bag = 1;
	else if ( response == "custom3" || response == "CLASS_CUSTOM3" ) bag = 2;
	else if ( response == "custom4" || response == "CLASS_CUSTOM4" ) bag = 3;
	else if ( response == "custom5" || response == "CLASS_CUSTOM5" ) bag = 4;
	if ( bag >= 0 )
	{
		self.zarena_backpack_bag = bag;
		self.za_bag_picked = true;
		self closeMenu( menu );
		self reapply_loadout_and_perks();
	}
}

zarena_talent_summary_watch()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( 0.1 );
		if ( self useButtonPressed() && self meleeButtonPressed() )
		{
			wait( 0.4 );
			if ( self useButtonPressed() && self meleeButtonPressed() )
			{
				print_talent_summary( self, self );
			}
		}
	}
}

zarena_stats_sync()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		deaths = int_or_zero( self.deaths );
		downs = int_or_zero( self.downs );
		revives = int_or_zero( self.revives );
		if ( !isDefined( self.zarena_deaths_sent ) || self.zarena_deaths_sent != deaths )
		{
			self.zarena_deaths_sent = deaths;
			self codol_setzmdeaths( deaths );
		}
		if ( !isDefined( self.zarena_downs_sent ) || self.zarena_downs_sent != downs )
		{
			self.zarena_downs_sent = downs;
			self codol_setzmscorestat( 0, downs );
		}
		if ( !isDefined( self.zarena_revives_sent ) || self.zarena_revives_sent != revives )
		{
			self.zarena_revives_sent = revives;
			self codol_setzmscorestat( 1, revives );
		}
		wait( 0.1 );
	}
}

int_or_zero( val )
{
	if ( !isDefined( val ) )
	{
		return 0;
	}
	return int( val );
}

get_spawn_struct()
{
	pt = spawnStruct();
	if ( za_is_coliseum() )
	{
		starts = za_coliseum_start_positions();
		angles = za_coliseum_start_angles();
		slot = self getEntityNumber() % starts.size;
		pt.origin = starts[ slot ];
		pt.angles = angles[ slot ];
		return pt;
	}
	starts = za_region_starts( level.zarena_region );
	pt.origin = za_safe_ground( starts[ randomInt( starts.size ) ] + ( 0, 0, 16 ) );
	pt.angles = ( 0, 180, 0 );
	return pt;
}

spawn_player()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	if ( level.game_ended )
	{
		return;
	}
	self closeMenu();
	self closeInGameMenu();
	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.statusicon = "";
	self.laststand = false;
	self.za_downed = false;
	self.zm_bled_out = false;
	self.ignoreme = false;
	self.ignoreAttacker = undefined;
	self.zarena_engine_laststand = false;
	self.maxhealth = 100;
	if ( isDefined( self.za_skill_level ) && self.za_skill_level >= 6 )
	{
		self.maxhealth = 200;
	}
	else if ( isDefined( self.za_skill_level ) && self.za_skill_level >= 1 )
	{
		self.maxhealth = 150;
	}
	self.health = self.maxhealth;

	pt = get_spawn_struct();
	self spawn( pt.origin, pt.angles );
	self clearAbilityModifiers();
	self allowJump( true );
	self allowAds( true );
	self enableWeapons();
	self enableOffhandWeapons();
	self freezeControls( false );
	self setDontTarget( false );
	self reapply_loadout_and_perks();
	self.zarena_last_damage = getTime();
	self thread zarena_health_regen();
	self thread zarena_ammo_regen();
	self thread zarena_melee_blade_watch();
	self notify( "spawned_player" );
	if ( !( isDefined( level.zarena_insertion_done ) && level.zarena_insertion_done ) )
	{
		level.zarena_insertion_done = true;
		za_log( "insertion complete at " + pt.origin );
	}
}

reapply_loadout_and_perks()
{
	self give_loadout();
	self init_player_skills();
	self maps\mp\gametypes\_zarena_skills::reapply_skills_and_perks();
}

give_loadout()
{
	pair = resolve_loadout_pair();
	equip_loadout( pair[ 0 ], pair[ 1 ] );
	if ( !isDefined( self.isbot ) || !self.isbot )
	{
		self codol_applyProfileCharacter( "zm", pair[ 0 ] );
	}
}

resolve_loadout_pair()
{
	primary = undefined;
	secondary = undefined;
	if ( !isDefined( self.isbot ) || !self.isbot )
	{
		character = self getPlayerData( "currentCharacterIndex" );
		if ( isDefined( character ) )
		{
			index = character * 5 + int_or_zero( self.zarena_backpack_bag );
			if ( index >= 0 && index < 60 )
			{
				primary = self codol_getLoadoutWeapon( index, 0 );
				secondary = self codol_getLoadoutWeapon( index, 1 );
			}
		}
		if ( !za_safe_weapon( primary ) && !za_safe_weapon( secondary ) )
		{
			primary = self codol_getLoadoutWeapon( 0, 0 );
			secondary = self codol_getLoadoutWeapon( 0, 1 );
		}
	}
	if ( !za_safe_weapon( primary ) )
	{
		if ( za_safe_weapon( secondary ) )
		{
			primary = secondary;
			secondary = undefined;
		}
		else
		{
			primary = "m9_mp";
		}
	}
	pair = [];
	pair[ 0 ] = primary;
	pair[ 1 ] = secondary;
	return pair;
}

equip_loadout( primary, secondary )
{
	self takeAllWeapons();
	self.zarena_loadout_weapons = [];
	if ( za_safe_weapon( secondary ) && secondary != primary )
	{
		self giveWeapon( secondary );
		self giveStartAmmo( secondary );
		self.zarena_loadout_weapons[ self.zarena_loadout_weapons.size ] = secondary;
	}
	self giveWeapon( primary );
	self giveStartAmmo( primary );
	self setSpawnWeapon( primary );
	self switchToWeapon( primary );
	self.zarena_loadout_weapons[ self.zarena_loadout_weapons.size ] = primary;
	self.zarena_start_weapon = primary;
}

player_disconnect()
{
	self cameraUnlink();
	self unlink();
	self maps\mp\gametypes\_zarena_laststand::destroy_downed_waypoint();
	za_destroy_player_huds( self );
	self notify( "disconnect" );
}

zarena_health_regen()
{
	level endon( "zarena_end_game" );
	self endon( "death" );
	self endon( "disconnect" );
	self notify( "za_health_regen_restart" );
	self endon( "za_health_regen_restart" );
	for ( ;; )
	{
		wait( 0.1 );
		if ( !za_player_valid( self ) || self.health >= self.maxhealth )
		{
			continue;
		}
		delayMs = 5000;
		gain = 10;
		if ( self has_skill( 105 ) )
		{
			delayMs = 3500;
			gain = 15;
		}
		if ( getTime() - self.zarena_last_damage < delayMs )
		{
			continue;
		}
		self.health = self.health + gain;
		if ( self.health > self.maxhealth )
		{
			self.health = self.maxhealth;
		}
	}
}

zarena_ammo_regen()
{
	level endon( "zarena_end_game" );
	self endon( "death" );
	self endon( "disconnect" );
	for ( ;; )
	{
		wait( 1.0 );
		if ( !za_player_valid( self ) )
		{
			continue;
		}
		w = self getCurrentWeapon();
		if ( !za_safe_weapon( w ) )
		{
			continue;
		}
		maxStock = weaponMaxAmmo( w );
		curStock = self getWeaponAmmoStock( w );
		if ( isDefined( maxStock ) && isDefined( curStock ) && curStock < maxStock )
		{
			nextStock = curStock + 10;
			if ( nextStock > maxStock )
			{
				nextStock = maxStock;
			}
			self setWeaponAmmoStock( w, nextStock );
			self setClientDvar( "3445", "1" );
			self thread clear_ammo_pulse_soon();
		}
	}
}

clear_ammo_pulse_soon()
{
	self endon( "disconnect" );
	wait( 0.6 );
	self setClientDvar( "3445", "0" );
}

zarena_melee_blade_watch()
{
	level endon( "zarena_end_game" );
	self endon( "death" );
	self endon( "disconnect" );
	self notify( "za_melee_watch_restart" );
	self endon( "za_melee_watch_restart" );
	holdStart = 0;
	for ( ;; )
	{
		wait( 0.05 );
		if ( !za_player_valid( self ) || !self meleeButtonPressed() )
		{
			holdStart = 0;
			continue;
		}
		if ( holdStart == 0 )
		{
			holdStart = getTime();
		}
		if ( getTime() - holdStart >= 500 )
		{
			holdStart = 0;
			self try_switch_melee_blade();
			wait( 0.5 );
		}
	}
}

try_switch_melee_blade()
{
	blade = "defaultknife_mp";
	if ( self hasWeapon( "supercutlass_mp" ) )
	{
		blade = "supercutlass_mp";
	}
	if ( za_safe_weapon( blade ) )
	{
		if ( !self hasWeapon( blade ) )
		{
			self giveWeapon( blade );
		}
		self switchToWeapon( blade );
	}
}

player_damage_blocked( eAttacker, sMeansOfDeath )
{
	if ( !isDefined( eAttacker ) )
	{
		return false;
	}
	attacker = eAttacker;
	if ( !isPlayer( attacker ) && isDefined( attacker.owner ) && isPlayer( attacker.owner ) )
	{
		attacker = attacker.owner;
	}
	if ( !isPlayer( attacker ) )
	{
		return false;
	}
	if ( attacker != self )
	{
		return true;
	}
	return sMeansOfDeath != "MOD_GRENADE_SPLASH" && sMeansOfDeath != "MOD_GRENADE" && sMeansOfDeath != "MOD_EXPLOSIVE" && sMeansOfDeath != "MOD_PROJECTILE" && sMeansOfDeath != "MOD_PROJECTILE_SPLASH" && sMeansOfDeath != "MOD_SUICIDE";
}

player_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( level.game_ended || iDamage <= 0 )
	{
		return;
	}
	if ( isDefined( self.za_immune_until ) && getTime() < self.za_immune_until )
	{
		return;
	}
	if ( player_damage_blocked( eAttacker, sMeansOfDeath ) )
	{
		return;
	}
	if ( ( sMeansOfDeath == "MOD_GRENADE_SPLASH" || sMeansOfDeath == "MOD_PROJECTILE_SPLASH" || sMeansOfDeath == "MOD_EXPLOSIVE" ) && self has_skill( 407 ) )
	{
		return;
	}
	if ( isDefined( self.za_downed ) && self.za_downed )
	{
		return;
	}
	dmg = self filter_zombie_incoming( eAttacker, iDamage, sMeansOfDeath );
	if ( dmg <= 0 )
	{
		return;
	}
	if ( maps\mp\gametypes\_zarena_skill_procs::redirect_tank_absorb( self, eAttacker, dmg ) )
	{
		return;
	}
	dmg = maps\mp\gametypes\_zarena_skill_procs::absorb_player_armor( self, dmg );
	if ( dmg <= 0 )
	{
		return;
	}
	self.zarena_last_damage = getTime();
	// Let lethal hits flow through finishPlayerDamage so C1 modPistolDeath enters real PM_LASTSTAND (7).
	self finishPlayerDamage( eInflictor, eAttacker, dmg, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

filter_zombie_incoming( eAttacker, iDamage, sMeansOfDeath )
{
	if ( !isDefined( eAttacker ) || !( isDefined( eAttacker.is_zombie ) && eAttacker.is_zombie ) )
	{
		return iDamage;
	}
	caps = level.za_bite_caps;
	now = getTime();
	if ( isDefined( self.ignoreAttacker ) && self.ignoreAttacker == eAttacker )
	{
		return 0;
	}
	if ( isDefined( self.za_last_zombie_hit_ms ) && now - self.za_last_zombie_hit_ms < caps.global_cd_ms )
	{
		return 0;
	}
	self.za_last_zombie_hit_ms = now;
	self.ignoreAttacker = eAttacker;
	self thread za_clear_ignore_attacker( caps.attacker_cd_ms / 1000.0 );
	dmg = iDamage;
	if ( sMeansOfDeath == "MOD_MELEE" || sMeansOfDeath == "MOD_PISTOL_BULLET" || sMeansOfDeath == "MOD_RIFLE_BULLET" )
	{
		dmg = za_clamp_melee_damage( eAttacker );
	}
	if ( isDefined( eAttacker.zarena_elite ) && eAttacker.zarena_elite && self has_skill( 6 ) )
	{
		dmg = int( dmg * 0.75 );
	}
	return dmg;
}

za_clear_ignore_attacker( delaySec )
{
	self notify( "za_new_ignore_attacker" );
	self endon( "za_new_ignore_attacker" );
	self endon( "disconnect" );
	wait( delaySec );
	self.ignoreAttacker = undefined;
}

player_laststand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self.zarena_engine_laststand = true;
	self maps\mp\gametypes\_zarena_laststand::begin_down();
}

player_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	if ( !isDefined( self.deaths ) )
	{
		self.deaths = 0;
	}
	self.deaths = self.deaths + 1;
	self.za_downed = false;
	self.laststand = false;
	self maps\mp\gametypes\_zarena_laststand::destroy_downed_waypoint();
	if ( isDefined( self.zm_bled_out ) && self.zm_bled_out )
	{
		self.zm_bled_out = false;
		level thread check_team_wipe();
		return;
	}
	if ( !check_team_alive() )
	{
		level thread maps\mp\gametypes\_zarena_laststand::start_team_wipe_window();
		return;
	}
	self thread respawn_after_death();
}

check_team_alive()
{
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( za_player_valid( players[ i ] ) )
		{
			return true;
		}
	}
	return false;
}

check_team_wipe()
{
	if ( !check_team_alive() && !level.game_ended )
	{
		level thread maps\mp\gametypes\_zarena_laststand::start_team_wipe_window();
	}
}

respawn_after_death()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	wait( 3.0 );
	if ( !level.game_ended && !isAlive( self ) )
	{
		self spawn_player();
	}
}

add_points( player, points )
{
	if ( !isDefined( player ) || !isPlayer( player ) || !isDefined( points ) || points <= 0 )
	{
		return;
	}
	if ( !isDefined( player.za_points ) )
	{
		player.za_points = 0;
	}
	player.za_points = player.za_points + points;
	player.score = player.za_points;
	if ( isDefined( player.pers ) )
	{
		player.pers[ "score" ] = player.score;
	}
	player za_score_popup( points );
}

za_spend_points( player, cost )
{
	if ( !isDefined( player ) || !isPlayer( player ) || !isDefined( cost ) || cost <= 0 )
	{
		return false;
	}
	if ( !isDefined( player.za_points ) || player.za_points < cost )
	{
		return false;
	}
	player.za_points = player.za_points - cost;
	player.score = player.za_points;
	if ( isDefined( player.pers ) )
	{
		player.pers[ "score" ] = player.score;
	}
	return true;
}

wave_loop()
{
	level endon( "zarena_end_game" );
	finalWave = level.zarena_total_waves;
	startWave = getDvarInt( "zarena_start_wave", 1 );
	if ( startWave < 1 )
	{
		startWave = 1;
	}
	for ( wave = startWave; wave <= finalWave; wave++ )
	{
		if ( wave >= 2 )
		{
			wait( 5.0 );
			if ( level.game_ended )
			{
				return;
			}
		}
		if ( !zarena_wait_wave_ready( wave ) )
		{
			return;
		}
		zarena_start_wave( wave );
		if ( is_boss_wave( level.zarena_difficulty, wave ) )
		{
			maps\mp\gametypes\_zarena_intro::run_boss_camera_intro( "boss" );
			run_boss_wave( wave, "boss" );
		}
		else
		{
			run_wave( wave, level.zarena_wave_remaining );
		}
		if ( level.game_ended )
		{
			return;
		}
		zarena_finish_wave( wave );
		if ( wave >= finalWave )
		{
			finish_match( true, "campaign_cleared" );
			return;
		}
		zarena_maybe_transition( wave );
		wait( 1.0 );
	}
}

zarena_wait_wave_ready( wave )
{
	maps\mp\gametypes\_zarena_intro::set_match_state( "wave_countdown" );
	ready = ready_seconds( wave );
	deadline = getTime() + ready * 1000;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3440", deadline );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3441", level.zarena_current_wave );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
	za_log( "wave " + wave + " ready in " + ready + "s" );
	for ( left = ready; left > 0; left-- )
	{
		if ( left == ready && wave >= 2 )
		{
			maps\mp\gametypes\_zarena_hud::announce_countdown( 1 + ( wave % 5 ) );
		}
		else if ( left == 5 || left == 2 )
		{
			maps\mp\gametypes\_zarena_hud::announce_countdown( left );
		}
		wait( 1.0 );
		if ( level.game_ended )
		{
			return false;
		}
	}
	return true;
}

zarena_start_wave( wave )
{
	maps\mp\gametypes\_zarena_intro::set_match_state( "wave_active" );
	maps\mp\gametypes\_zarena_scoreboard::set_scoreboard_wave( wave );
	level.zarena_current_wave = wave;
	level.zarena_wave_remaining = wave_spawn_total( level.zarena_difficulty, wave );
	level.za_hide_remaining = timed_spawn_window_seconds( level.zarena_difficulty, wave ) > 0;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3441", wave );
	if ( level.za_hide_remaining )
	{
		maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
	}
	else
	{
		maps\mp\gametypes\_zarena_waves::set_dvar( "3444", level.zarena_wave_remaining );
	}
	maps\mp\gametypes\_zarena_hud::show_wave_banner( true );
	maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_match_start4", true, 2500 );
	maps\mp\gametypes\_zarena_events::start_wave_random_event( wave, level.zarena_region );
	za_log( "wave " + wave + " start" );
}

zarena_finish_wave( wave )
{
	maps\mp\gametypes\_zarena_events::clear_wave_random_event();
	maps\mp\gametypes\_zarena_intro::set_match_state( "wave_summary" );
	level.zarena_wave_remaining = 0;
	level.za_hide_remaining = false;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
	maps\mp\gametypes\_zarena_hud::present_wave_summary( wave );
	award_wave_skills( wave );
	if ( wave < level.zarena_total_waves )
	{
		level thread maps\mp\gametypes\_zarena_hud::show_loadout_change_tip();
	}
	if ( is_skill_wave( wave ) && !( isDefined( level.zarena_skill_hint ) && level.zarena_skill_hint ) )
	{
		level.zarena_skill_hint = 1;
		maps\mp\gametypes\_zarena_waves::set_dvar( "3443", 1 );
	}
}

zarena_maybe_transition( wave )
{
	if ( za_is_coliseum() )
	{
		return;
	}
	nextWave = wave + 1;
	nextRegion = region_for_wave( nextWave );
	if ( nextRegion != level.zarena_region )
	{
		transition_region( nextWave, nextRegion );
	}
}

transition_region( wave, region )
{
	if ( level.game_ended )
	{
		return;
	}
	cull_enemies();
	publish_region( wave );
	players = za_get_alive_players();
	starts = za_region_starts( region );
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		p maps\mp\gametypes\_zarena_skill_procs::remove_gambler_loan_gun( false );
		org = za_safe_ground( starts[ randomInt( starts.size ) ] + ( 0, 0, 16 ) );
		p forceTeleport( org, ( 0, 180, 0 ) );
		p setClientDvar( "ui_zarena_region", region );
	}
	maps\mp\gametypes\_zarena_hooks::hook_on_region_warp( wave, region );
	maps\mp\gametypes\_zarena_intro::run_region_warp_intro( wave, region );
	za_log( "team transferred to " + region + " for wave " + wave );
}

finish_match( win, reason )
{
	if ( isDefined( level.game_ended ) && level.game_ended )
	{
		return;
	}
	level.game_ended = true;
	level.zarena_game_ended = true;
	setDvar( "scr_gameended", 1 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3454", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3440", 0 );
	maps\mp\gametypes\_zarena_hud::update_boss_hud( 0, 1 );
	maps\mp\gametypes\_zarena_hooks::hook_on_match_end( win, reason );
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( win )
		{
			players[ i ] iprintlnbold( "VICTORY!" );
		}
		else
		{
			players[ i ] iprintlnbold( "DEFEAT" );
		}
	}
	za_log( "result " + reason );
	level thread finish_match_exit();
	level notify( "zarena_end_game" );
}

finish_match_exit()
{
	wait( 2.0 );
	exitLevel( false );
}

code_end_game()
{
	if ( isDefined( level.game_ended ) && level.game_ended )
	{
		return;
	}
	finish_match( false, "code_end_game" );
}
