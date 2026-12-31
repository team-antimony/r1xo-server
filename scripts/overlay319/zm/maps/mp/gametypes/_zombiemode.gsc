// Clean-room ZM gametype core: initialization, player flow, rounds, and end game.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;
#include maps\mp\gametypes\_zm_zones;
#include maps\mp\gametypes\_zm_barricades;
#include maps\mp\gametypes\_zm_spawner;
#include maps\mp\gametypes\_zm_world;
#include maps\mp\gametypes\_zm_weapons;
#include maps\mp\gametypes\_zm_laststand;
#include maps\mp\gametypes\_zm_special;

zm_init_rule_profile()
{
	profile = spawnStruct();
	profile.rounds = level.zm_round_limit;
	profile.holdout_seconds = 15.0;
	profile.charge_seconds = 180.0;
	if ( level.zm_difficulty == 1 )
	{
		profile.holdout_seconds = 25.0;
	}
	else if ( level.zm_difficulty >= 2 )
	{
		profile.holdout_seconds = 45.0;
		profile.charge_seconds = 240.0;
	}
	profile.portal_seconds = 60.0;
	profile.boss_first_delay_sec = 15.0;
	profile.boss_interval_sec = 60.0;
	profile.bleedout_seconds = 40.0;
	level.zm_rule_profile = profile;
}

init()
{
	if ( isDefined( level.zm_initialized ) && level.zm_initialized )
	{
		return;
	}
	level.zm_initialized = true;
	level.zm_difficulty = getDvarInt( "g_difficulty", 0 );
	init_vars();
	init_flags();
	maps\mp\gametypes\_zm_weapons::init_weapons();
	maps\mp\gametypes\_zm_world::precache_world_assets();
	maps\mp\gametypes\_zm_audio::init_audio_fx();
	maps\mp\gametypes\_zm_equipment::init_equipment();
	maps\mp\gametypes\_zm_spawner::resolve_melee_weapon();
	maps\mp\gametypes\_zm_score::init_hud();
	maps\mp\gametypes\_zm_intro::init();

	level.players = [];
	level.round_number = 0;
	level.zm_rounds_completed = 0;
	level.game_ended = false;
	level.no_zombies = false;
	level.zm_expected_players = 1;
	level.zm_round_limit = 16;
	difficulty = getDvarInt( "g_difficulty", 0 );
	if ( difficulty == 0 )
	{
		level.zm_round_limit = 8;
	}
	else if ( difficulty == 1 )
	{
		level.zm_round_limit = 12;
	}
	else if ( difficulty == 2 )
	{
		level.zm_round_limit = 16;
	}
	level.zm_difficulty = difficulty;
	zm_init_rule_profile();

	resolve_start_weapon();
	resolve_lethal_grenade();
	zm_apply_map_center();
}

levelMain( visionName )
{
	level.isSP = false;
	if ( isDefined( visionName ) && visionName != "" )
	{
		level.zm_vision = visionName;
		VisionSetNaked( visionName, 0 );
		VisionSetPain( visionName );
	}
}

zm_table_name()
{
	return "mp/zombiemode.csv";
}

resolve_start_weapon()
{
	candidates = [];
	candidates[ 0 ] = "usp_mp";
	candidates[ 1 ] = "m9_mp";
	for ( i = 0; i < candidates.size; i++ )
	{
		precacheItem( candidates[ i ] );
		if ( codol_isWeaponMounted( candidates[ i ] ) )
		{
			level.zombie_start_weapon = candidates[ i ];
			zm_log( "starting weapon " + candidates[ i ] );
			return candidates[ i ];
		}
	}
	zm_log( "no starting weapon in mounted zones" );
	return undefined;
}

resolve_lethal_grenade()
{
	candidates = [];
	candidates[ 0 ] = "frag_grenade_mp";
	candidates[ 1 ] = "semtex_mp";
	for ( i = 0; i < candidates.size; i++ )
	{
		if ( codol_isWeaponMounted( candidates[ i ] ) )
		{
			precacheItem( candidates[ i ] );
			level.zm_lethal_weapon = candidates[ i ];
			return candidates[ i ];
		}
	}
	return undefined;
}

start_game()
{
	if ( level.game_ended )
	{
		return;
	}
	if ( isDefined( level.zm_initial_zone ) )
	{
		init_zones( level.zm_initial_zone );
	}
	else
	{
		init_zones( undefined );
	}
	init_barricades();
	init_world();
	init_spawner();
	init_special();
	init_laststand();
	level thread init_ceiling_drips();
	level.level_started = true;
	level thread round_loop();
	level thread cleanup_on_end();
}

player_connect()
{
	self endon( "disconnect" );
	self.statusicon = "";
	self waittill( "begin" );
	if ( level.game_ended )
	{
		return;
	}
	self setClientDvar( "battery_multiplier", "" + zm_get_var( "battery_multiplier", 1 ) );
	self setClientDvar( "ui_opensummary", 0 );
	self setClientDvar( "ui_eog_show", 0 );
	self setClientDvar( "ui_match_complete", 0 );
	self setClientDvar( "ammoCounterHide", 0 );
	self setClientDvar( "miniscoreboardhide", 0 );
	self setClientDvar( "ui_hud_round", "" + level.round_number );
	self setClientDvar( "ui_hud_round_goal", "" + level.zm_round_limit );

	self.connected = true;
	if ( !isDefined( level.players ) )
	{
		level.players = [];
	}
	level.players[ level.players.size ] = self;
	maps\mp\gametypes\_zm_score::init_player_score();
	maps\mp\gametypes\_zm_score::set_round_hud_for_player();
	self thread battery_energy_sync();

	self.zm_spawn_ready = false;
	self.zm_bled_out = false;
	self.zm_escaped = false;
	self.zm_pending_join = false;
	self.laststand = false;
	self.is_drinking = false;
	self.ignoreme = false;
	self.ignoreAttacker = undefined;
	self.downs = 0;
	self.deaths = 0;
	self.kills = 0;
	self.revives = 0;
	self.num_perks = 0;
	self.zm_perks = [];
	if ( !isDefined( self.pers ) )
	{
		self.pers = [];
	}
	self.pers[ "team" ] = "allies";
	self.pers[ "lives" ] = 0;
	self.pers[ "kills" ] = 0;
	self.pers[ "deaths" ] = 0;
	self.pers[ "score" ] = self.score;

	self.connected = true;
	level notify( "connected", self );
	self thread spawnPlayer();
}

player_disconnect()
{
	self notify( "disconnect" );
	self.connected = false;
	self.zm_spawn_ready = false;
	if ( isDefined( level.players ) )
	{
		remaining = [];
		for ( i = 0; i < level.players.size; i++ )
		{
			if ( level.players[ i ] != self )
			{
				remaining[ remaining.size ] = level.players[ i ];
			}
		}
		level.players = remaining;
	}
	if ( !level.game_ended )
	{
		level thread check_all_dead();
	}
}

getSpawnPoint()
{
	points = common_scripts\utility::getstructarray( "initial_spawn_points", "targetname" );
	if ( isDefined( points ) && points.size > 0 )
	{
		return points[ randomInt( points.size ) ];
	}
	points = getEntArray( "info_player_start", "classname" );
	if ( isDefined( points ) && points.size > 0 )
	{
		return points[ randomInt( points.size ) ];
	}
	points = common_scripts\utility::getstructarray( "player_start", "targetname" );
	if ( isDefined( points ) && points.size > 0 )
	{
		return points[ randomInt( points.size ) ];
	}
	return undefined;
}

spawnPlayer()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	if ( level.game_ended || ( isDefined( self.zm_escaped ) && self.zm_escaped ) )
	{
		return;
	}

	spawnpoint = getSpawnPoint();
	if ( !isDefined( spawnpoint ) )
	{
		zm_log( "no usable spawn point on " + getDvar( "mapname" ) );
		return;
	}

	self closeMenu();
	self closeInGameMenu();
	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.statusicon = "";
	self.laststand = false;
	self.is_drinking = false;
	self.zm_bled_out = false;
	self.ignoreAttacker = undefined;
	self.ignoreme = false;
	self.maxhealth = int( zm_get_var( "player_starting_health", 100 ) );
	self.health = self.maxhealth;
	self.num_perks = 0;
	self.zm_perks = [];
	self.zm_barrier_reward = 0;

	origin = zm_safe_ground( spawnpoint.origin + ( 0, 0, 16 ) );
	angles = ( 0, 0, 0 );
	if ( isDefined( spawnpoint.angles ) )
	{
		angles = spawnpoint.angles;
	}
	self spawn( origin, angles );
	self notify( "zm_spawned" );
	self clearAbilityModifiers();
	self allowJump( true );
	self allowAds( true );
	self enableOffhandWeapons();

	self giveStartingLoadout();
	self.zmLastDamageTime = getTime();
	self notify( "zm_regen_restart" );
	self thread zm_player_health_regen();
	self thread ceiling_drip_wet_eyes_watch();
	self set_round_hud_for_player();
	self.zm_spawn_ready = true;
	self start_spawn_intro();
	level notify( "player_spawned", self );
	self maps\mp\gametypes\_zm_laststand::clear_laststand_perks();
}

// Dripping-ceiling spots extracted from maps_createfx_zm_asylum_sh_fx.gsc (water leaks + blood drips).
// Retail screen-shake is intentionally omitted.
init_ceiling_drips()
{
	level.zm_ceiling_drips = [];
	if ( getDvar( "mapname" ) != "zm_asylum_sh" )
	{
		return;
	}
	pts = [];
	pts[ pts.size ] = ( -729.0, 287.9, 374.9 );
	pts[ pts.size ] = ( -658.4, 117.7, 350.6 );
	pts[ pts.size ] = ( 732.4, 798.1, 219.9 );
	pts[ pts.size ] = ( 1032.8, 664.1, 135.1 );
	pts[ pts.size ] = ( 408.1, 829.8, 219.9 );
	pts[ pts.size ] = ( 691.4, 521.1, 218.1 );
	pts[ pts.size ] = ( 754.6, 838.5, 124.8 );
	pts[ pts.size ] = ( 657.6, 567.3, 219.9 );
	pts[ pts.size ] = ( 1306.4, -155.1, 98.6 );
	pts[ pts.size ] = ( 1304.7, -146.5, 98.1 );
	pts[ pts.size ] = ( 1306.1, -149.9, 96.9 );
	pts[ pts.size ] = ( 1328.3, -120.7, 118.5 );
	pts[ pts.size ] = ( 1327.9, -119.9, 118.2 );
	level.zm_ceiling_drips = pts;
}

is_under_ceiling_drip( origin )
{
	if ( !isDefined( level.zm_ceiling_drips ) || level.zm_ceiling_drips.size < 1 )
	{
		return false;
	}
	for ( i = 0; i < level.zm_ceiling_drips.size; i++ )
	{
		d = level.zm_ceiling_drips[ i ];
		dx = origin[ 0 ] - d[ 0 ];
		dy = origin[ 1 ] - d[ 1 ];
		dz = d[ 2 ] - origin[ 2 ];
		if ( dx * dx + dy * dy <= 5184 && dz >= -16 && dz <= 260 )
		{
			return true;
		}
	}
	return false;
}

ceiling_drip_wet_eyes_watch()
{
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "end_game" );
	if ( isDefined( self.isbot ) && self.isbot )
	{
		return;
	}
	if ( isDefined( self.zm_wet_eyes_watching ) && self.zm_wet_eyes_watching )
	{
		return;
	}
	self.zm_wet_eyes_watching = true;
	self thread reset_wet_eyes_on_death();
	wet = false;
	for ( ;; )
	{
		wait( 0.25 );
		if ( isDefined( self.laststand ) && self.laststand )
		{
			if ( wet )
			{
				wet = false;
				self clear_wet_eyes_overlay();
			}
			continue;
		}
		under = is_under_ceiling_drip( self.origin );
		if ( under && !wet )
		{
			wet = true;
			self setBlurForPlayer( 1.6, 0.25 );
			if ( isDefined( self.zm_wet_overlay ) )
			{
				self.zm_wet_overlay fadeOverTime( 0.25 );
				self.zm_wet_overlay.alpha = 0.22;
			}
		}
		else if ( !under && wet )
		{
			wet = false;
			self setBlurForPlayer( 0, 0.9 );
			if ( isDefined( self.zm_wet_overlay ) )
			{
				self.zm_wet_overlay fadeOverTime( 1.1 );
				self.zm_wet_overlay.alpha = 0;
			}
		}
	}
}

start_spawn_intro()
{
	if ( isDefined( self.isbot ) && self.isbot )
	{
		return;
	}
	if ( level.round_number > 1 )
	{
		self thread maps\mp\gametypes\_zm_intro::play_join_portal();
		return;
	}
	self thread maps\mp\gametypes\_zm_intro::on_spawn();
	self thread maps\mp\gametypes\_zm_audio::start_player_voice();
}

zm_loadout_index()
{
	character = 0;
	if ( !isDefined( self.isbot ) || !self.isbot )
	{
		value = self getPlayerData( "currentCharacterIndex" );
		if ( isDefined( value ) )
		{
			character = int( value );
		}
	}
	if ( character < 0 || character >= 12 )
	{
		character = 0;
	}
	bag = 0;
	if ( isDefined( self.pers ) && isDefined( self.pers[ "class" ] ) )
	{
		value = getClassIndex( self.pers[ "class" ] );
		if ( value >= 0 && value < 5 )
		{
			bag = value;
		}
	}
	self.zm_backpack_bag = bag;
	return character * 5 + bag;
}

valid_loadout_weapon( weapon )
{
	if ( !isDefined( weapon ) || weapon == "" || weapon == "none" )
	{
		return false;
	}
	if ( codol_isWeaponMounted( weapon ) )
	{
		return true;
	}
	return false;
}

zm_profile_loadout_pair( index )
{
	primary = undefined;
	secondary = undefined;
	if ( !isDefined( self.isbot ) || !self.isbot )
	{
		primary = self codol_getLoadoutWeapon( index, 0 );
		secondary = self codol_getLoadoutWeapon( index, 1 );
		if ( index != 0 && !self valid_loadout_weapon( primary ) && !self valid_loadout_weapon( secondary ) )
		{
			primary = self codol_getLoadoutWeapon( 0, 0 );
			secondary = self codol_getLoadoutWeapon( 0, 1 );
		}
	}
	if ( !self valid_loadout_weapon( primary ) )
	{
		primary = undefined;
	}
	if ( !self valid_loadout_weapon( secondary ) )
	{
		secondary = undefined;
	}
	pair = [];
	pair[ 0 ] = primary;
	pair[ 1 ] = secondary;
	return pair;
}

giveStartingLoadout()
{
	index = self zm_loadout_index();
	pair = self zm_profile_loadout_pair( index );
	primary = pair[ 0 ];
	secondary = pair[ 1 ];
	if ( !isDefined( primary ) && !isDefined( secondary ) )
	{
		primary = level.zombie_start_weapon;
	}
	if ( !isDefined( primary ) && !isDefined( secondary ) )
	{
		zm_log( "player spawn blocked: no starting weapon" );
		return false;
	}
	self takeAllWeapons();
	if ( isDefined( secondary ) )
	{
		self giveWeapon( secondary );
		self giveMaxAmmo( secondary );
	}
	if ( isDefined( primary ) )
	{
		self giveWeapon( primary );
		self giveMaxAmmo( primary );
	}
	selected = primary;
	if ( !isDefined( selected ) )
	{
		selected = secondary;
	}
	self.zombie_start_weapon = selected;
	self.zm_start_weapon = selected;
	self.zm_starting_pistol = secondary;
	if ( !isDefined( self.zm_starting_pistol ) || !codol_isWeaponMounted( self.zm_starting_pistol ) )
	{
		self.zm_starting_pistol = "m9_mp";
	}
	self setSpawnWeapon( selected );
	self switchToWeapon( selected );
	if ( isDefined( level.zm_lethal_weapon ) && codol_isWeaponMounted( level.zm_lethal_weapon ) )
	{
		self giveWeapon( level.zm_lethal_weapon );
		self giveMaxAmmo( level.zm_lethal_weapon );
	}
	if ( !isDefined( self.isbot ) || !self.isbot )
	{
		self codol_applyProfileCharacter( "zm", selected );
	}
	return true;
}

battery_energy_sync()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	for ( ;; )
	{
		energy = 0;
		if ( isDefined( self.zombieenergy ) )
		{
			energy = int( self.zombieenergy );
		}
		if ( !isDefined( self.zm_battery_sent ) || self.zm_battery_sent != energy )
		{
			self.zm_battery_sent = energy;
			self setBatteryEnergy( energy );
		}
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
		if ( !isDefined( self.zm_deaths_sent ) || self.zm_deaths_sent != deaths )
		{
			self.zm_deaths_sent = deaths;
			self codol_setzmdeaths( deaths );
		}
		if ( !isDefined( self.zm_downs_sent ) || self.zm_downs_sent != downs )
		{
			self.zm_downs_sent = downs;
			self codol_setzmscorestat( 0, downs );
		}
		if ( !isDefined( self.zm_revives_sent ) || self.zm_revives_sent != revives )
		{
			self.zm_revives_sent = revives;
			self codol_setzmscorestat( 1, revives );
		}
		wait( 0.1 );
	}
}

zm_player_health_regen()
{
	level endon( "end_game" );
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "zm_regen_restart" );
	delay = int( zm_get_var( "player_health_regen_delay", 5000 ) );
	for ( ;; )
	{
		wait( 0.1 );
		if ( self.health <= 0 || ( isDefined( self.laststand ) && self.laststand ) || self.health >= self.maxhealth )
		{
			continue;
		}
		if ( getTime() - self.zmLastDamageTime < delay )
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

clear_wet_eyes_overlay()
{
	self setBlurForPlayer( 0, 0.2 );
	if ( isDefined( self.zm_wet_overlay ) )
	{
		self.zm_wet_overlay fadeOverTime( 0.2 );
		self.zm_wet_overlay.alpha = 0;
	}
}

reset_wet_eyes_on_death()
{
	self endon( "disconnect" );
	self waittill( "death" );
	self.zm_wet_eyes_watching = false;
	if ( isDefined( self.zm_wet_overlay ) )
	{
		self.zm_wet_overlay.alpha = 0;
	}
}

is_zombie_melee_damage( eAttacker, eInflictor, sWeapon )
{
	if ( isDefined( eAttacker ) && isDefined( eAttacker.is_zombie ) && eAttacker.is_zombie )
	{
		return true;
	}
	if ( isDefined( eInflictor ) && isDefined( eInflictor.is_zombie ) && eInflictor.is_zombie )
	{
		return true;
	}
	if ( isDefined( sWeapon ) && ( sWeapon == "zombie_melee" || sWeapon == "dog_bite_zm" ) )
	{
		return true;
	}
	return false;
}

player_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( level.game_ended || ( isDefined( self.zm_escaped ) && self.zm_escaped ) )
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
	if ( self maps\mp\gametypes\_zm_laststand::player_is_in_laststand() )
	{
		return;
	}
	if ( is_zombie_melee_damage( eAttacker, eInflictor, sWeapon ) )
	{
		now = getTime();
		if ( isDefined( eAttacker ) && isDefined( self.ignoreAttacker ) && self.ignoreAttacker == eAttacker )
		{
			return;
		}
		if ( isDefined( self.zm_last_zombie_hit_ms ) && now - self.zm_last_zombie_hit_ms < 500 )
		{
			return;
		}
		self.zm_last_zombie_hit_ms = now;
		if ( isDefined( eAttacker ) )
		{
			self.ignoreAttacker = eAttacker;
			self thread remove_ignore_attacker();
		}
		iDamage = clamp_zombie_melee_damage( eAttacker, eInflictor, sWeapon, iDamage );
		self thread show_zombie_claw_hit();
	}
	if ( iDamage <= 0 )
	{
		return;
	}
	self.zmLastDamageTime = getTime();
	self finishPlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

show_zombie_claw_hit()
{
	self endon( "disconnect" );
	if ( isDefined( self.isbot ) && self.isbot )
	{
		return;
	}
	self shellShock( "pain_zm", 0.5 );
	shader = "zombie_claw" + ( 1 + randomInt( 4 ) );
	if ( isDefined( self.zm_claw_hud ) )
	{
		self.zm_claw_hud destroy();
		self.zm_claw_hud = undefined;
	}
	hud = newClientHudElem( self );
	hud.horzAlign = "fullscreen";
	hud.vertAlign = "fullscreen";
	hud.x = 0;
	hud.y = 0;
	hud.sort = 5;
	hud.archived = false;
	hud.alpha = 0.75;
	hud setShader( shader, 640, 480 );
	self.zm_claw_hud = hud;
	wait( 0.25 );
	if ( isDefined( hud ) )
	{
		hud fadeOverTime( 0.45 );
		hud.alpha = 0;
		wait( 0.5 );
	}
	if ( isDefined( hud ) )
	{
		hud destroy();
	}
	if ( isDefined( self ) && isDefined( self.zm_claw_hud ) && self.zm_claw_hud == hud )
	{
		self.zm_claw_hud = undefined;
	}
}

clamp_zombie_melee_damage( attacker, inflictor, sWeapon, rawDamage )
{
	// Classic ZM 2-hit / 4-hit-Jugg TTK (never 1-shots full 100 HP player).
	actor = attacker;
	if ( !isDefined( actor ) && isDefined( inflictor ) )
	{
		actor = inflictor;
	}
	if ( isDefined( actor ) && isDefined( actor.zm_special_kind ) )
	{
		if ( actor.zm_special_kind == "dog" )
		{
			return 40;
		}
		if ( actor.zm_special_kind == "heavy" || actor.zm_special_kind == "heavy_armed" )
		{
			return 60;
		}
	}
	if ( isDefined( sWeapon ) && sWeapon == "dog_bite_zm" )
	{
		return 40;
	}
	return 50;
}

remove_ignore_attacker()
{
	self notify( "new_ignore_attacker" );
	self endon( "new_ignore_attacker" );
	self endon( "disconnect" );
	wait( 0.50 );
	self.ignoreAttacker = undefined;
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
	if ( !isDefined( sWeapon ) )
	{
		return false;
	}
	return sWeapon == "bouncingbetty_mp" || sWeapon == "claymore_mp" || sWeapon == "bouncingbetty_zm" || sWeapon == "claymore_zm";
}

callback_player_laststand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self maps\mp\gametypes\_zm_laststand::player_laststand();
}

player_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self.sessionstate = "dead";
	self.zm_spawn_ready = false;
	self.laststand = false;
	self.zm_bled_out = true;
	if ( isDefined( self.zm_death_counted ) && self.zm_death_counted )
	{
		self.zm_death_counted = undefined;
	}
	else
	{
		if ( !isDefined( self.deaths ) )
		{
			self.deaths = 0;
		}
		self.deaths = self.deaths + 1;
	}
	level thread check_all_dead();
	if ( level.game_ended )
	{
		return;
	}
	self thread respawnPlayer();
}

respawnPlayer()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	self closeMenu();
	self closeInGameMenu();
	self allowSpectateTeam( "allies", true );
	self allowSpectateTeam( "axis", false );
	self allowSpectateTeam( "none", false );
	self allowSpectateTeam( "freelook", false );
	self.sessionstate = "spectator";
	self.health_fix = 0;
	self.health = 0;
	level waittill( "between_round_over" );
	if ( level.game_ended )
	{
		return;
	}
	self thread spawnPlayer();
}

check_all_dead()
{
	if ( level.game_ended )
	{
		return;
	}
	players = zm_get_players();
	if ( players.size < 1 )
	{
		return;
	}
	alive = 0;
	downed = 0;
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( !isDefined( p ) || !isPlayer( p ) )
		{
			continue;
		}
		if ( isDefined( p.laststand ) && p.laststand )
		{
			downed = downed + 1;
			continue;
		}
		if ( isAlive( p ) && !( isDefined( p.zm_bled_out ) && p.zm_bled_out ) )
		{
			alive = alive + 1;
		}
	}
	if ( alive <= 0 && downed <= 0 )
	{
		end_game( "all_players_dead" );
	}
}

end_game( reason )
{
	if ( level.game_ended )
	{
		return;
	}
	level.game_ended = true;
	level.no_zombies = true;
	level.zm_end_reason = reason;
	setDvar( "scr_gameended", 1 );
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] stopLocalSound( "mus_zombie_round_start" );
		players[ i ] iprintlnbold( &"ZOMBIE_GAME_OVER" );
	}
	if ( reason == "round_limit" )
	{
		maps\mp\gametypes\_zm_audio::zm_play_global_sound( "mus_zombie_victory" );
		maps\mp\gametypes\_zm_audio::play_voice_all( "fx_zm_gen_win" );
	}
	else
	{
		maps\mp\gametypes\_zm_audio::zm_play_global_sound( "mus_zombie_game_over" );
		maps\mp\gametypes\_zm_audio::play_voice_all( "fx_zm_gen_fail" );
	}
	zm_log( "game over: " + reason );
	level thread zm_end_game_exit();
	level notify( "end_of_round" );
	level notify( "end_game" );
	level notify( "game_ended" );
}

zm_end_game_exit()
{
	wait( 8.0 );
	exitLevel( false );
}

code_end_game()
{
	if ( !level.game_ended )
	{
		level.game_ended = true;
		level notify( "end_game" );
		level notify( "game_ended" );
	}
}

cleanup_on_end()
{
	level waittill( "end_game" );
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] maps\mp\gametypes\_zm_score::destroy_player_hud();
	}
}

zm_wait_round_one_grace()
{
	graceSec = 10.0;
	if ( isDefined( level.zm_difficulty ) && level.zm_difficulty == 0 )
	{
		graceSec = 12.0;
	}
	else if ( isDefined( level.zm_difficulty ) && level.zm_difficulty >= 2 )
	{
		graceSec = 8.0;
	}
	deadline = getTime() + int( graceSec * 1000 );
	zm_log( "round 1 grace: " + graceSec + "s" );
	while ( getTime() < deadline && !level.game_ended )
	{
		wait( 0.25 );
	}
}

round_loop()
{
	level endon( "end_game" );
	zm_wait_for_round_players( 0.2 );
	if ( level.game_ended )
	{
		return;
	}
	zm_wait_round_one_grace();
	while ( !level.game_ended )
	{
		zm_wait_for_round_players( 0.2 );
		if ( level.game_ended )
		{
			return;
		}
		zm_begin_round();
		while ( !level.zm_round_spawner_finished || maps\mp\gametypes\_zm_spawner::get_alive_zombie_count() > 0 )
		{
			if ( level.game_ended )
			{
				return;
			}
			wait( 0.25 );
		}
		if ( level.game_ended )
		{
			return;
		}
		zm_wait_for_round_players( 0.25 );
		if ( level.game_ended )
		{
			return;
		}
		if ( !zm_complete_round() )
		{
			return;
		}
	}
}

zm_wait_for_round_players( interval )
{
	while ( zm_get_valid_players().size < 1 && !level.game_ended )
	{
		wait( interval );
	}
}

zm_begin_round()
{
	level.round_number = level.round_number + 1;
	level.zm_powerup_drops_round = 0;
	level.zm_score_since_drop = 0;
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ].zm_barrier_reward = 0;
	}
	level.zombie_move_speed = level.round_number * int( zm_get_var( "zombie_move_speed_multiplier", 8 ) );
	maps\mp\gametypes\_zm_score::update_round_hud();
	maps\mp\gametypes\_zm_score::show_round_notices();
	level notify( "round_start", level.round_number );
	zm_log( "round " + level.round_number + " begin" );
	level thread maps\mp\gametypes\_zm_spawner::run_round_spawning( level.round_number );
}

zm_complete_round()
{
	level.zm_rounds_completed = level.round_number;
	level notify( "end_of_round" );
	maps\mp\gametypes\_zm_audio::play_voice_all( "crtx_reaction_round_end" );
	zm_log( "round " + level.round_number + " cleared" );
	if ( level.zm_round_limit > 0 && level.round_number >= level.zm_round_limit )
	{
		if ( maps\mp\gametypes\_zm_special::special_map_enabled() )
		{
			maps\mp\gametypes\_zm_special::run_final_extraction();
		}
		else
		{
			end_game( "round_limit" );
		}
		return false;
	}
	between = zm_get_var( "zombie_between_round_time", 10 ) * 1.0;
	if ( isDefined( level.zm_difficulty ) && level.zm_difficulty == 0 && between < 12.0 )
	{
		between = 12.0;
	}
	if ( between < 1.0 )
	{
		between = 10.0;
	}
	zm_log( "between round breather: " + between + "s" );
	level notify( "between_round_start" );
	wait( between * 1.0 );
	if ( level.game_ended )
	{
		return false;
	}
	level notify( "between_round_over" );
	zm_set_var( "zombie_spawn_delay", maps\mp\gametypes\_zm_spawner::bocw_spawn_delay( level.round_number + 1 ) );
	return true;
}
