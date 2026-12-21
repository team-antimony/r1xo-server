// Clean-room Zarena gametype core: init, player flow, 17-wave campaign, regions, and match end.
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
	level.zarena_difficulty = 0;
	level.zarena_total_waves = 17;
	level.zarena_current_wave = 0;
	level.zarena_wave_remaining = 0;
	level.zarena_skill_hint = 0;
	level.zarena_region = "beach";
	level.zarena_insertion_done = false;
	level.game_ended = false;
	level.zarena_game_ended = false;
	level.zarena_boss_alive = false;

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
	precacheMenu( "respawnpopupmenurevive" );
	precache_pve_assets();

	maps\mp\gametypes\_zarena_hud::init_boss_hud();
	za_set_hud_dvars( 0, 0, level.zarena_total_waves, 0, 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3454", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3445", 0 );
	for ( slot = 1; slot <= 4; slot++ )
	{
		SetDvar( "ui_zarena_skill_list_" + slot, "" );
	}
	maps\mp\gametypes\_zarena_waves::set_dvar( "ui_zarena_region", "beach" );
	za_apply_map_center();
	level.zarena_melee_weapon = level.zarena_melee_weapon;
	za_log( "init complete (17 wave campaign)" );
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
	maps\mp\gametypes\_zarena_island::init_island_mechanics();
	maps\mp\gametypes\_zarena_coliseum::init_coliseum_mechanics();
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
	maps\mp\gametypes\_zarena_intro::run_match_intro_and_launch();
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
	names = [];
	names[ 0 ] = "boss_hitzone_hint";
	for ( i = 0; i < names.size; i++ )
	{
		ents = getEntArray( names[ i ], "targetname" );
		for ( j = 0; j < ents.size; j++ )
		{
			ents[ j ] hide();
		}
	}
}

player_connect()
{
	self endon( "disconnect" );
	self.statusicon = "";
	self setClientDvar( "3440", GetDvar( "3440" ) );
	self setClientDvar( "3441", GetDvar( "3441" ) );
	self setClientDvar( "3442", GetDvar( "3442" ) );
	self setClientDvar( "3443", GetDvar( "3443" ) );
	self setClientDvar( "3444", GetDvar( "3444" ) );
	self setClientDvar( "3454", GetDvar( "3454" ) );
	self setClientDvar( "3445", "0" );
	self setClientDvar( "3448", "0" );
	self setClientDvar( "3449", "0" );
	self setClientDvar( "ui_zarena_region", level.zarena_region );
	self setClientDvar( "ui_opensummary", 0 );
	self setClientDvar( "ui_eog_show", 0 );
	self setClientDvar( "ui_match_complete", 0 );
	for ( slot = 1; slot <= 4; slot++ )
	{
		self setClientDvar( "ui_zarena_skill_list_" + slot, "" );
	}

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
	level notify( "connected", self );
	self thread delayed_initial_spawn();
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
	if ( isDefined( self.zarena_spawn_in_progress ) && self.zarena_spawn_in_progress )
	{
		return;
	}
	self.zarena_spawn_in_progress = true;
	self spawn_player();
	self.zarena_spawn_in_progress = false;
}

zarena_stats_sync()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		deaths = 0;
		if ( isDefined( self.deaths ) )
		{
			deaths = int( self.deaths );
		}
		downs = 0;
		if ( isDefined( self.downs ) )
		{
			downs = int( self.downs );
		}
		revives = 0;
		if ( isDefined( self.revives ) )
		{
			revives = int( self.revives );
		}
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
	region = level.zarena_region;
	if ( region != "beach" )
	{
		starts = za_region_starts( region );
		org = za_safe_ground( starts[ randomInt( starts.size ) ] + ( 0, 0, 16 ) );
		pt.origin = org;
		pt.angles = ( 0, 180, 0 );
		return pt;
	}
	names = [];
	names[ 0 ] = "mp_tdm_spawn_allies_start";
	names[ 1 ] = "mp_dm_spawn";
	names[ 2 ] = "mp_tdm_spawn";
	names[ 3 ] = "info_player_start";
	for ( i = 0; i < names.size; i++ )
	{
		points = getEntArray( names[ i ], "classname" );
		if ( isDefined( points ) && points.size > 0 )
		{
			ent = points[ randomInt( points.size ) ];
			pt.origin = za_safe_ground( ent.origin + ( 0, 0, 16 ) );
			if ( isDefined( ent.angles ) )
			{
				pt.angles = ent.angles;
			}
			else
			{
				pt.angles = ( 0, 180, 0 );
			}
			return pt;
		}
	}
	starts = za_region_starts( "beach" );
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
	maxhp = 100;
	if ( isDefined( self.za_skill_level ) )
	{
		if ( self.za_skill_level >= 6 )
		{
			maxhp = 200;
		}
		else if ( self.za_skill_level >= 1 )
		{
			maxhp = 150;
		}
	}
	self.maxhealth = maxhp;
	self.health = maxhp;

	pt = get_spawn_struct();
	self spawn( pt.origin, pt.angles );
	self clearAbilityModifiers();
	self allowJump( true );
	self allowAds( true );
	self enableWeapons();
	self enableOffhandWeapons();
	self freezeControls( false );
	self setDontTarget( false );
	self give_loadout();
	self init_player_skills();
	maps\mp\gametypes\_zarena_skills::publish_skill_slots();
	self.zarena_last_damage = getTime();
	self thread zarena_health_regen();
	self notify( "spawned_player" );
	if ( !( isDefined( level.zarena_insertion_done ) && level.zarena_insertion_done ) )
	{
		level.zarena_insertion_done = true;
		za_log( "insertion complete at " + pt.origin );
	}
}

give_loadout()
{
	pair = resolve_loadout_pair();
	primary = pair[ 0 ];
	secondary = pair[ 1 ];
	equip_loadout( primary, secondary );
	if ( !isDefined( self.isbot ) || !self.isbot )
	{
		self codol_applyProfileCharacter( "zm", primary );
	}
	secLog = "none";
	if ( isDefined( secondary ) && secondary != "" )
	{
		secLog = secondary;
	}
	za_log( "spawn player " + self.name + " weapon " + primary + " secondary " + secLog );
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
			bag = 0;
			if ( isDefined( self.zarena_backpack_bag ) )
			{
				bag = self.zarena_backpack_bag;
			}
			index = character * 5 + bag;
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
	self notify( "disconnect" );
}

zarena_health_regen()
{
	level endon( "zarena_end_game" );
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "player_downed" );
	for ( ;; )
	{
		wait( 0.1 );
		if ( self.health <= 0 || ( isDefined( self.za_downed ) && self.za_downed ) || self.health >= self.maxhealth )
		{
			continue;
		}
		if ( getTime() - self.zarena_last_damage < 5000 )
		{
			continue;
		}
		self.health = self.health + 10;
		if ( self.health > self.maxhealth )
		{
			self.health = self.maxhealth;
		}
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
	switch ( sMeansOfDeath )
	{
	case "MOD_GRENADE_SPLASH":
	case "MOD_GRENADE":
	case "MOD_EXPLOSIVE":
	case "MOD_PROJECTILE":
	case "MOD_PROJECTILE_SPLASH":
	case "MOD_BURNED":
	case "MOD_SUICIDE":
		return false;
	}
	return true;
}

is_placeable_mine( sWeapon )
{
	return sWeapon == "claymore_mp" || sWeapon == "bouncingbetty_mp" || sWeapon == "claymore_zm" || sWeapon == "bouncingbetty_zm";
}

player_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( level.game_ended )
	{
		return;
	}
	if ( player_damage_blocked( eAttacker, sMeansOfDeath ) )
	{
		return;
	}
	if ( is_placeable_mine( sWeapon ) )
	{
		return;
	}
	if ( ( isDefined( self.za_downed ) && self.za_downed ) || ( isDefined( self.laststand ) && self.laststand ) )
	{
		return;
	}
	if ( !isDefined( iDamage ) || iDamage <= 0 )
	{
		return;
	}
	if ( isDefined( eAttacker ) && isDefined( eAttacker.is_zombie ) && eAttacker.is_zombie )
	{
		now = getTime();
		if ( isDefined( self.ignoreAttacker ) && self.ignoreAttacker == eAttacker )
		{
			return;
		}
		if ( isDefined( self.za_last_zombie_hit_ms ) && now - self.za_last_zombie_hit_ms < 120 )
		{
			return;
		}
		self.za_last_zombie_hit_ms = now;
		self.ignoreAttacker = eAttacker;
		self thread za_clear_ignore_attacker();
		if ( sMeansOfDeath == "MOD_MELEE" || sMeansOfDeath == "MOD_PISTOL_BULLET" || sMeansOfDeath == "MOD_RIFLE_BULLET" )
		{
			iDamage = clamp_zarena_melee_damage( eAttacker );
		}
	}
	self.zarena_last_damage = getTime();
	if ( iDamage >= self.health )
	{
		self.za_engine_laststand = false;
		self begin_down();
		return;
	}
	self finishPlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

clamp_zarena_melee_damage( attacker )
{
	// Retail dog_bite/zombie_melee inherit lethal MP melee damage (>=100); tune to fair multi-hit TTK.
	if ( isDefined( attacker.zarena_boss_kind ) )
	{
		return 55;
	}
	spec = "";
	if ( isDefined( attacker.zarena_species ) )
	{
		spec = attacker.zarena_species;
	}
	if ( spec == "dog" || spec == "fire_dog" )
	{
		return 30;
	}
	if ( spec == "hammer_twin" )
	{
		return 55;
	}
	if ( spec == "heavy" || spec == "cannon" || spec == "col_tank" || spec == "stop_sign" || spec == "pirate_wraith" )
	{
		return 50;
	}
	return 40;
}

za_clear_ignore_attacker()
{
	self notify( "za_new_ignore_attacker" );
	self endon( "za_new_ignore_attacker" );
	self endon( "disconnect" );
	wait( 0.35 );
	self.ignoreAttacker = undefined;
}

begin_down()
{
	if ( ( isDefined( self.za_downed ) && self.za_downed ) || level.game_ended )
	{
		return;
	}
	self.za_downed = true;
	self.laststand = true;
	self.health = 1;
	if ( !isDefined( self.downs ) )
	{
		self.downs = 0;
	}
	self.downs = self.downs + 1;
	self setDontTarget( true );
	self disableOffhandWeapons();
	self allowAds( false );
	self setStance( "prone" );
	self notify( "player_downed" );
	players = za_get_players();
	za_log( "player downed " + self.name + " team=" + players.size );
	if ( players.size <= 1 )
	{
		self iprintlnbold( "You are down! Bleedout imminent." );
		self thread zarena_bleedout( 12.0 );
		self thread zarena_self_revive_token_watch();
	}
	else
	{
		self iprintlnbold( "You are down! A teammate can revive you." );
		self thread zarena_bleedout( 30.0 );
		self thread zarena_revive_watch();
		self thread zarena_self_revive_token_watch();
	}
}

zarena_self_revive_token_watch()
{
	self endon( "player_revived" );
	self endon( "za_downed_over" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	if ( !isDefined( self codol_getTokenCount( 50000 ) ) || self codol_getTokenCount( 50000 ) <= 0 )
	{
		return;
	}
	self iprintln( "Hold USE to consume a Revive Token (" + self codol_getTokenCount( 50000 ) + " left)" );
	held = 0.0;
	for ( ;; )
	{
		wait( 0.1 );
		if ( !( isDefined( self.za_downed ) && self.za_downed ) )
		{
			return;
		}
		if ( !self useButtonPressed() )
		{
			held = 0.0;
			continue;
		}
		held = held + 0.1;
		if ( held < 1.5 )
		{
			continue;
		}
		req_id = self codol_consumeToken( 50000, 1, "za_self_revive" );
		if ( !isDefined( req_id ) || req_id <= 0 )
		{
			return;
		}
		for ( ;; )
		{
			self waittill( "codol_token_result", got_id, ok, remaining, tx_key );
			if ( got_id == req_id )
			{
				break;
			}
		}
		if ( !ok )
		{
			self iprintlnbold( "No Revive Token available." );
			return;
		}
		if ( !( isDefined( self.za_downed ) && self.za_downed ) )
		{
			self codol_refundToken( tx_key );
			return;
		}
		self iprintlnbold( "Revive Token used (" + remaining + " left)." );
		self revive_success( self );
		return;
	}
}

player_laststand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self.zarena_engine_laststand = true;
	self begin_down();
}

zarena_bleedout( delay )
{
	self endon( "player_revived" );
	self endon( "za_downed_over" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	za_log( "bleedout timer " + delay + " " + self.name );
	wait( delay * 1.0 );
	za_log( "bleedout wait finished " + self.name );
	if ( !( isDefined( self.za_downed ) && self.za_downed ) )
	{
		za_log( "bleedout aborted: not downed " + self.name );
		return;
	}
	self notify( "bled_out" );
	self.za_downed = false;
	self.laststand = false;
	self.zm_bled_out = true;
	self setDontTarget( false );
	self zarena_laststand_cleanup();
	za_log( "player bled out " + self.name );
	if ( !check_team_alive() )
	{
		level thread finish_match( false, "team_wipe" );
		return;
	}
	self suicide();
	level notify( "player_bled_out", self );
	level thread check_team_wipe();
}

zarena_laststand_cleanup()
{
	if ( isDefined( self.zarena_engine_laststand ) && self.zarena_engine_laststand )
	{
		self laststandrevive();
		self.zarena_engine_laststand = false;
	}
}

zarena_revive_watch()
{
	self endon( "player_revived" );
	self endon( "za_downed_over" );
	self endon( "death" );
	self endon( "disconnect" );
	progress = 0;
	for ( ;; )
	{
		wait( 0.1 );
		if ( !( isDefined( self.za_downed ) && self.za_downed ) )
		{
			return;
		}
		players = za_get_alive_players();
		reviver = undefined;
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( p == self )
			{
				continue;
			}
			if ( distanceSquared( p.origin, self.origin ) > 8100 )
			{
				continue;
			}
			if ( !p useButtonPressed() )
			{
				continue;
			}
			reviver = p;
			break;
		}
		if ( !isDefined( reviver ) )
		{
			progress = 0;
			continue;
		}
		progress = progress + 0.1;
		if ( progress >= 2.5 )
		{
			self revive_success( reviver );
			return;
		}
	}
}

revive_success( reviver )
{
	if ( !( isDefined( self.za_downed ) && self.za_downed ) )
	{
		return;
	}
	self.za_downed = false;
	self.laststand = false;
	self.zm_bled_out = false;
	self enableOffhandWeapons();
	self allowAds( true );
	self setStance( "stand" );
	self setDontTarget( false );
	self.health = self.maxhealth;
	self zarena_laststand_cleanup();
	self notify( "za_downed_over" );
	self notify( "player_revived", reviver );
	za_log( "player revived " + self.name );
	if ( isDefined( reviver ) && reviver != self )
	{
		maps\mp\gametypes\_zarena::add_points( reviver, 500 );
		if ( !isDefined( reviver.revives ) )
		{
			reviver.revives = 0;
		}
		reviver.revives = reviver.revives + 1;
		reviver iprintlnbold( "Revived " + self.name );
	}
	self iprintlnbold( "You are back up!" );
}

player_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	if ( level.game_ended )
	{
		return;
	}
	self.za_downed = false;
	self.laststand = false;
	self.zm_bled_out = true;
	if ( !isDefined( self.deaths ) )
	{
		self.deaths = 0;
	}
	self.deaths = self.deaths + 1;
	if ( !check_team_alive() )
	{
		level thread finish_match( false, "team_wipe" );
		return;
	}
	self thread respawn_after_death();
}

check_team_alive()
{
	players = za_get_players();
	active = 0;
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isDefined( p.zm_bled_out ) && p.zm_bled_out && !( isDefined( p.za_downed ) && p.za_downed ) )
		{
			continue;
		}
		if ( isDefined( p.za_downed ) && p.za_downed )
		{
			active = active + 1;
			continue;
		}
		if ( isAlive( p ) && p.sessionstate != "dead" )
		{
			active = active + 1;
		}
	}
	return active > 0;
}

check_team_wipe()
{
	if ( !level.game_ended && !check_team_alive() )
	{
		finish_match( false, "team_wipe" );
	}
}

respawn_after_death()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	self closeMenu();
	self closeInGameMenu();
	self allowSpectateTeam( "allies", true );
	self allowSpectateTeam( "axis", false );
	self allowSpectateTeam( "none", false );
	self allowSpectateTeam( "freelook", false );
	self.sessionstate = "spectator";
	self.health = 0;
	wait( 4.0 );
	if ( level.game_ended )
	{
		return;
	}
	if ( !check_team_alive() )
	{
		finish_match( false, "team_wipe" );
		return;
	}
	self thread spawn_player();
}

add_points( player, points )
{
	if ( !isDefined( player ) || !isPlayer( player ) || !isDefined( points ) || points <= 0 )
	{
		return;
	}
	if ( !isDefined( player.za_points ) )
	{
		player.za_points = 500;
	}
	player.za_points = player.za_points + points;
	player.score = player.za_points;
	player.old_score = player.score;
	if ( isDefined( player.pers ) )
	{
		player.pers[ "score" ] = player.score;
	}
}

wave_loop()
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
	finalWave = level.zarena_total_waves;
	startWave = getDvarInt( "zarena_start_wave", 1 );
	if ( startWave < 1 )
	{
		startWave = 1;
	}
	if ( startWave > finalWave )
	{
		startWave = finalWave;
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
		if ( wave == 17 )
		{
			maps\mp\gametypes\_zarena_intro::run_boss_camera_intro( "boss" );
			run_boss_wave( wave, "kraken" );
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
	ready = maps\mp\gametypes\_zarena_waves::ready_seconds( wave );
	deadline = getTime() + ready * 1000;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3440", deadline );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3441", level.zarena_current_wave );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3454", 1 );
	za_log( "wave " + wave + " ready in " + ready + "s" );
	for ( left = ready; left > 0; left-- )
	{
		if ( left <= 5 )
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
	maps\mp\gametypes\_zarena_waves::set_dvar( "3454", 0 );
	level.zarena_current_wave = wave;
	level.zarena_wave_remaining = maps\mp\gametypes\_zarena_waves::wave_spawn_total( level.zarena_difficulty, wave );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3441", wave );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", level.zarena_wave_remaining );
	za_log( "wave " + wave + " start" );
}

zarena_finish_wave( wave )
{
	maps\mp\gametypes\_zarena_intro::set_match_state( "wave_summary" );
	level.zarena_wave_remaining = 0;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
	maps\mp\gametypes\_zarena_hud::present_wave_summary( wave );
	award_wave_skills( wave );
	if ( wave == 2 || wave == 4 || wave == 6 || wave == 8 || wave == 10 || wave == 12 || wave == 13 )
	{
		if ( !( isDefined( level.zarena_skill_hint ) && level.zarena_skill_hint ) )
		{
			level.zarena_skill_hint = 1;
			maps\mp\gametypes\_zarena_waves::set_dvar( "3443", 1 );
		}
	}
}

zarena_maybe_transition( wave )
{
	if ( za_is_coliseum() )
	{
		return;
	}
	nextWave = wave + 1;
	nextRegion = maps\mp\gametypes\_zarena_waves::region_for_wave( nextWave );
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
	publish_region( wave );
	players = za_get_alive_players();
	starts = za_region_starts( region );
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		org = za_safe_ground( starts[ randomInt( starts.size ) ] + ( 0, 0, 16 ) );
		p forceTeleport( org, ( 0, 180, 0 ) );
		p setClientDvar( "ui_zarena_region", region );
		p iprintlnbold( "Entering " + region );
	}
	maps\mp\gametypes\_zarena_island::on_island_region_warp( wave, region );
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
	if ( win )
	{
		maps\mp\gametypes\_zarena_intro::set_match_state( "victory" );
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_victory_hero1" );
	}
	else
	{
		maps\mp\gametypes\_zarena_intro::set_match_state( "defeat" );
		maps\mp\gametypes\_zarena_hud::announce( "za_m1_defeat1" );
	}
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
	level.game_ended = true;
	level notify( "zarena_end_game" );
}
