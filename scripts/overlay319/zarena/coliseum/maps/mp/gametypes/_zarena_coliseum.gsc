// Zombie Arena - Coliseum (za_coliseum) main runtime orchestrator.
//
// Coordinates full retail za_coliseum gameplay strictly within an island-free
// script closure:
//   - _zarena_coliseum_waves.gsc       (4 official tables: Recruit 10 / Veteran 12 / Hero 15 / Unlimited 21+)
//   - _zarena_coliseum_arena.gsc       (6-lane gates, crawler wall-drops, full-tunnel electric turrets)
//   - _zarena_coliseum_hazards.gsc     (Green-Circle Transform, Frozen/Heated Floor, Door Flames, Dark Fog)
//   - _zarena_coliseum_specials.gsc    (j_spine4 probe, 7 species, aerial Chomper, Hero W7/Unlimited W8 MiniBoss)
//   - _zarena_coliseum_boss.gsc        (Aerial EXO Rocket Boss, homing missile, breakable firebomb, firetwins)
//   - _zarena_coliseum_spectacle.gsc   (4-player elevator intro, 8 high info_cards, Top-3 podium & fireworks)
//   - _zarena_coliseum_progression.gsc (36 skills, 7-slot atomic cap, Gambler crystal & 30s mystery guns)
//   - _zarena_coliseum_revive.gsc      (downed, coop revive, revive coin, team wipe)
// Modified for r1xo-server (2026-12): guard coliseum_precache_all_loadouts on profile upload and 0..7 class slots.
// SPDX-License-Identifier: AGPL-3.0-or-later

levelMain()
{
	level.isSP = false;
	level.gameEnded = false;

	foreach ( ent in getEntArray( "delete_on_load", "targetname" ) )
		ent delete();

	level.zarena_coliseum_playspace = undefined;
	foreach ( volume in getEntArray( "volume_playspace", "targetname" ) )
	{
		codolprintln( "CoDOL zarena coliseum: playspace entity=" + volume getEntityNumber() + " origin=" + volume.origin );
		level.zarena_coliseum_playspace = volume;
	}
}

coliseum_set_dvar( name, value )
{
	SetDvar( name, "" + value );
	players = getPlayers();
	if ( !isDefined( players ) )
		return;
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) )
			players[ i ] setClientDvar( name, "" + value );
	}
}

init()
{
	precacheShader( "black" );
	if ( !isDefined( level.gameEnded ) )
		level.gameEnded = false;
	level.zarena_difficulty = getDvarInt( "g_difficulty" );
	round_table = getDvar( "zarena_round_table" );
	level.col_mode_key = maps\mp\gametypes\_zarena_coliseum_waves::resolve_mode_key( round_table, level.zarena_difficulty );
	level.zarena_revive_token_limit = 99;

	level.zarena_waves = maps\mp\gametypes\_zarena_coliseum_waves::table_for_mode( level.col_mode_key );
	level.zarena_total_waves = level.zarena_waves.size;
	if ( maps\mp\gametypes\_zarena_coliseum_waves::is_unlimited( level.col_mode_key ) )
		level.zarena_total_waves = 999;

	level.zarena_current_wave = 0;
	level.zarena_wave_remaining = 0;
	level.zarena_skill_hint = 0;
	level.zarena_insertion_done = false;
	level.zarena_wave_active = false;
	level.zarena_alive = 0;
	level.zarena_killed = 0;
	level.zarena_spawned = 0;
	level.zarena_target_total = 0;
	level.zarena_enemies = [];
	level.zarena_boss = undefined;
	level.zarena_boss_alive = false;
	level.col_fx_carriers = [];
	level.col_current_vision = "za_coliseum";
	level.col_pwup_active = 0;
	level.col_pwup_next_drop = 0;
	level.col_pwup_2x_until = 0;
	level.col_pwup_instakill_until = 0;

	hud_total = level.zarena_waves.size;
	if ( maps\mp\gametypes\_zarena_coliseum_waves::is_unlimited( level.col_mode_key ) )
		hud_total = 0;

	coliseum_set_dvar( "3440", 0 );
	coliseum_set_dvar( "3441", 0 );
	coliseum_set_dvar( "3442", hud_total );
	coliseum_set_dvar( "3443", 0 );
	coliseum_set_dvar( "3444", 0 );
	coliseum_set_dvar( "3454", 0 );
	coliseum_set_dvar( "3445", 0 );
	coliseum_set_dvar( "3448", 0 );
	coliseum_set_dvar( "3449", 0 );

	for ( slot = 1; slot <= 4; slot++ )
		SetDvar( "ui_zarena_skill_list_" + slot, "" );

	maps\mp\gametypes\_zarena_perks::init();
	codolprintln( "CoDOL zarena coliseum: init mode=" + level.col_mode_key + " rows=" + level.zarena_waves.size );
}

start_gametype()
{
	setDvar( "codol_zarenaSplash", 0 );
	precacheMenu( "zombiearena_levelup" );
	precacheMenu( "respawnpopupmenurevive" );
	precacheShader( "white" );
	precacheShader( "black" );
	precacheShader( "progress_bar_bg" );
	precacheShader( "progress_bar_fill" );
	precacheShader( "damage_feedback" );
	precacheShader( "damage_feedback_headshot" );
	precacheShader( "kill_feedback" );
	precacheShader( "kill_feedback_headshot" );
	precacheShader( "waypoint_last_stand_localized" );
	precacheShader( "waypoint_revive" );
	precacheString( &"SCRIPT_COOP_REVIVE" );
	precacheString( &"SCRIPT_COOP_REVIVING" );
	precacheString( &"SCRIPT_COOP_BLEEDING_OUT" );

	// Mounted retail battlefield powerup FX (verified in za_coliseum/common_gametype_zombie_arena).
	level.col_fx_pwup_on = loadFX( "misc/fx_zombie_powerup_on" );
	level.col_fx_pwup_grab = loadFX( "misc/fx_zombie_powerup_grab" );
	level.col_fx_pwup_wave = loadFX( "misc/fx_zombie_powerup_wave" );
	level.col_fx_pwup_2x = loadFX( "impacts/double_points" );

	if ( !isDefined( level.zombie_vars ) )
		level.zombie_vars = [];
	level.zombie_vars[ "zombie_max_ai" ] = 24;
	level.zombie_vars[ "zombie_bleedout_time" ] = 45;
	level.zombie_vars[ "zombie_revive_time" ] = 3;
	level.zombie_vars[ "zombie_revive_trigger_radius" ] = 75;
	level.zombie_vars[ "zombie_token_limit" ] = 15;

	level.laststandpistol = codol_getActorWeaponRecipe( "m9_mp" );
	if ( isDefined( level.laststandpistol ) && level.laststandpistol != "none" &&
	     level.laststandpistol != "m9_mp" && level.laststandpistol != "defaultweapon_mp" )
		precacheItem( level.laststandpistol );
	else
		level.laststandpistol = undefined;

	maps\mp\gametypes\_zarena_anims::init();
	precacheMenu( "changeclass_marines" );

	// All synchronous precacheItem / precacheModel / loadFX / precacheShellShock
	// run here before any wait() so no mid-match precache violation can occur.
	maps\mp\gametypes\_zarena_coliseum_arena::precache();
	maps\mp\gametypes\_zarena_coliseum_hazards::precache();
	maps\mp\gametypes\_zarena_coliseum_spectacle::precache();
	maps\mp\gametypes\_zarena_coliseum_progression::precache();
	maps\mp\gametypes\_zarena_coliseum_specials::precache();
	maps\mp\gametypes\_zarena_coliseum_boss::precache();

	level.zarena_melee_weapon = coliseum_melee_weapon();
	level.zarena_spawner = spawnActorSpawner( "actor_enemy_zombie_zm", ( 0, 0, 0 ) );
	if ( isDefined( level.zarena_spawner ) )
	{
		level.zarena_spawner.targetname = "zarena_zombie_spawner";
		level.zarena_spawner setSpawnerTeam( "axis" );
		codolprintln( "CoDOL zarena coliseum: zombie spawner ready" );
	}
	else
	{
		codolprintln( "CoDOL zarena coliseum: spawnActorSpawner returned undefined" );
	}

	maps\mp\gametypes\_zarena_coliseum_arena::init();
	maps\mp\gametypes\_zarena_coliseum_hazards::init();
	maps\mp\gametypes\_zarena_coliseum_spectacle::init();
	maps\mp\gametypes\_zarena_coliseum_progression::init();

	level.zarena_hitmarker_ready = true;
	level thread coliseum_wait_for_first_player();
}

coliseum_melee_weapon()
{
	candidates = [];
	candidates[ 0 ] = "dog_bite";
	candidates[ 1 ] = "zombie_melee";
	candidates[ 2 ] = "dog_bite_zm";
	for ( i = 0; i < candidates.size; i++ )
	{
		precacheItem( candidates[ i ] );
		if ( getWeaponIndexFromName( candidates[ i ] ) > 0 )
		{
			codolprintln( "CoDOL zarena coliseum: zombie melee weapon " + candidates[ i ] );
			return candidates[ i ];
		}
	}
	codolprintln( "CoDOL zarena coliseum: ERROR no zombie melee WeaponDef available; zombies cannot damage players" );
	return undefined;
}

coliseum_set_vision( name, trans_time )
{
	if ( !isDefined( name ) || name == "" )
		name = "za_coliseum";
	if ( !isDefined( trans_time ) || trans_time < 0 )
		trans_time = 0.8;
	level.col_current_vision = name;
	visionSetNaked( name, trans_time );
}

coliseum_reset_vision( trans_time )
{
	if ( !isDefined( trans_time ) || trans_time < 0 )
		trans_time = 0.6;
	coliseum_set_vision( "za_coliseum", trans_time );
}

code_end_game()
{
	level.gameEnded = true;
	maps\mp\gametypes\_zarena_coliseum_spectacle::release_all_camera_locks();
	maps\mp\gametypes\_zarena_coliseum_hazards::stop_wave_hazards();
	maps\mp\gametypes\_zarena_coliseum_hazards::stop_wave_transform();
	maps\mp\gametypes\_zarena_coliseum_boss::park_all_firebomb_spheres();
	coliseum_reset_vision( 0.4 );
	level notify( "zarena_end_game" );
}

coliseum_player_starts()
{
	starts = [];
	starts[ 0 ] = ( -68, 20, 268 );
	starts[ 1 ] = ( 20, 68, 268 );
	starts[ 2 ] = ( 68, -20, 268 );
	starts[ 3 ] = ( -20, -68, 268 );
	return starts;
}

coliseum_player_angles()
{
	angles = [];
	angles[ 0 ] = ( 0, 180, 0 );
	angles[ 1 ] = ( 0, 90, 0 );
	angles[ 2 ] = ( 0, 0, 0 );
	angles[ 3 ] = ( 0, 270, 0 );
	return angles;
}

coliseum_zombie_spawns()
{
	pts = [];
	pts[ 0 ] = ( 504, 0, 220 );
	pts[ 1 ] = ( -664, 0, 220 );
	pts[ 2 ] = ( 216, 664, 220 );
	pts[ 3 ] = ( 216, -680, 220 );
	pts[ 4 ] = ( -520, -216, 220 );
	pts[ 5 ] = ( 504, 368, 220 );
	pts[ 6 ] = ( 368, -528, 220 );
	pts[ 7 ] = ( -368, 360, 220 );
	pts[ 8 ] = ( 648, 216, 220 );
	pts[ 9 ] = ( 104, 512, 220 );
	pts[ 10 ] = ( 104, -528, 220 );
	pts[ 11 ] = ( -520, 216, 220 );
	return pts;
}

coliseum_precache_equipment( index )
{
	items = self common_scripts\_codol_equipment::codol_readEquipment( index );
	for ( slot = 0; slot < 3; slot++ )
	{
		item = items[ slot ];
		if ( !isDefined( item ) || item == "none" || item == "" ||
		     item == "specialty_null" || item == "specialty_blastshield" )
			continue;
		if ( item == "specialty_tacticalinsertion" )
			weapon = "flare_mp";
		else if ( isSubStr( item, "_mp" ) )
			weapon = item;
		else
			weapon = item + "_mp";
		if ( codol_isWeaponMounted( weapon ) )
			precacheItem( weapon );
	}
}

coliseum_precache_all_loadouts()
{
	if ( codol_weaponRecipeVersion() != 2 )
		return;
	if ( !self codol_hasProfileUpload() )
		return;
	for ( index = 0; index < 8; index++ )
	{
		primary = self codol_getLoadoutWeapon( index, 0 );
		secondary = self codol_getLoadoutWeapon( index, 1 );
		if ( isDefined( primary ) && primary != "none" )
			precacheItem( primary );
		if ( isDefined( secondary ) && secondary != "none" )
			precacheItem( secondary );
		sword = self codol_getLoadoutSwordWeapon( index );
		if ( isDefined( sword ) && sword != "none" )
			precacheItem( sword );
		self coliseum_precache_equipment( index );
	}
	codolprintln( "CoDOL zarena coliseum: loadout weapons precached" );
}

coliseum_give_loadout()
{
	if ( !self codol_hasProfileUpload() )
		return undefined;
	bag = 0;
	if ( isDefined( self.zarena_backpack_bag ) )
		bag = self.zarena_backpack_bag;
	character = self getPlayerData( "currentCharacterIndex" );
	if ( !isDefined( character ) )
		return undefined;
	index = character * 5 + bag;
	if ( index < 0 || index >= 8 )
		index = 0;

	primary = self codol_getLoadoutWeapon( index, 0 );
	secondary = self codol_getLoadoutWeapon( index, 1 );
	if ( !isDefined( primary ) || !isDefined( secondary ) )
		return undefined;
	if ( primary == "none" && secondary == "none" )
		return undefined;

	self takeAllWeapons();
	weapons = [];
	weapons[ 0 ] = secondary;
	weapons[ 1 ] = primary;
	for ( i = 0; i < weapons.size; i++ )
	{
		weapon = weapons[ i ];
		if ( weapon == "none" )
			continue;
		self giveWeapon( weapon );
		self giveStartAmmo( weapon );
	}
	equipment = self common_scripts\_codol_equipment::codol_readEquipment( index );
	self common_scripts\_codol_equipment::codol_giveEquipment( equipment );
	melee = self codol_getLoadoutItem( index, "meleeWpn" );
	self maps\mp\gametypes\_zarena_melee::give( melee, index );
	self thread maps\mp\gametypes\_zarena_melee::watch_hold();

	selected = primary;
	if ( selected == "none" )
		selected = secondary;

	self codol_applyProfileCharacter( "zm", selected );

	self.zarena_loadout_class = index;
	self.zarena_loadout_weapons = [];
	for ( i = 0; i < weapons.size; i++ )
		if ( weapons[ i ] != "none" )
			self.zarena_loadout_weapons[ self.zarena_loadout_weapons.size ] = weapons[ i ];
	codolprintln( "CoDOL zarena coliseum: loadout " + index + " primary [" + primary + "] secondary [" + secondary + "]" );
	return selected;
}

coliseum_give_default_pistol()
{
	name = codol_getDefaultWeapon( "usp_mp" );
	if ( isDefined( name ) && name != "none" && name != "usp_mp" )
	{
		self takeAllWeapons();
		self giveWeapon( name );
		self giveMaxAmmo( name );
		self maps\mp\gametypes\_zarena_melee::give( "none" );
		self thread maps\mp\gametypes\_zarena_melee::watch_hold();
		if ( self codol_hasProfileUpload() )
			self codol_applyProfileCharacter( "zm", name );
		self.zarena_loadout_weapons = [];
		self.zarena_loadout_weapons[ 0 ] = name;
		codolprintln( "CoDOL zarena coliseum: default pistol " + name );
		return name;
	}
	return undefined;
}

coliseum_apply_bag_perks( bag )
{
	if ( !self codol_hasProfileUpload() )
		return;
	character = self getPlayerData( "currentCharacterIndex" );
	if ( !isDefined( character ) )
		return;
	index = character * 5 + bag;
	if ( index >= 0 && index < 60 )
		self maps\mp\gametypes\_zarena_perks::give( index );
}

coliseum_class_index( className )
{
	if ( isSubStr( className, "custom" ) || isSubStr( className, "CUSTOM" ) )
	{
		digit = GetSubStr( className, className.size - 1, className.size );
		bag = int( digit ) - 1;
		if ( bag >= 0 && bag < 5 )
			return bag;
	}
	return -1;
}

coliseum_backpack_menu_init()
{
	self.zarena_backpack_bag = 0;
	self.zarena_bag_swap_pending = false;
	self thread coliseum_menu_responses();
}

coliseum_open_backpack_menu()
{
	self endon( "disconnect" );
	self endon( "zarena_backpack_selected" );
	level endon( "zarena_end_game" );
	waittillframeend;
	for ( ;; )
	{
		if ( isDefined( self.zarena_skill_menu_wave ) )
			return;
		result = self openpopupMenu( "changeclass_marines" );
		if ( result == 1 || result < 0 )
			return;
		wait( 0.05 );
	}
}

coliseum_apply_pending_bag_swap()
{
	if ( !isDefined( self.zarena_bag_swap_pending ) || !self.zarena_bag_swap_pending )
		return;
	if ( !isAlive( self ) || self.sessionstate != "playing" || coliseum_is_in_laststand( self ) )
		return;
	if ( isDefined( self.zarena_spawn_in_progress ) && self.zarena_spawn_in_progress )
		return;
	self.zarena_bag_swap_pending = false;
	bag = self.zarena_backpack_bag;
	self coliseum_apply_bag_perks( bag );
	weapon = self coliseum_give_loadout();
	if ( isDefined( weapon ) )
	{
		self setSpawnWeapon( weapon );
		self switchToWeapon( weapon );
	}
}

coliseum_menu_responses()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "menuresponse", menu, response );
		codolprintln( "CoDOL zarena coliseum menu [" + menu + "] response [" + response + "]" );
		if ( self maps\mp\gametypes\_zarena_coliseum_revive::menu_response( menu, response ) )
			continue;
		if ( self maps\mp\gametypes\_zarena_coliseum_progression::menu_response( menu, response ) )
			continue;
		if ( isDefined( self.zarena_skill_menu_wave ) )
			continue;
		if ( response == "changeclass" || response == "changeclass_marines" || response == "changeclass_opfor" )
		{
			if ( !isDefined( level.zarena_wave_active ) || !level.zarena_wave_active )
				self thread coliseum_open_backpack_menu();
			continue;
		}
		if ( menu != "changeclass" && menu != "class" && menu != "changeclass_marines" && menu != "changeclass_opfor" )
			continue;
		parts = strTok( response, "," );
		if ( parts.size < 1 )
			continue;
		bag = coliseum_class_index( parts[ 0 ] );
		if ( bag < 0 || bag >= 5 )
			continue;
		self.zarena_backpack_bag = bag;
		self.zarena_backpack_selected = true;
		self.pers[ "class" ] = parts[ 0 ];
		self.class = parts[ 0 ];
		self closepopupMenu();
		self closeInGameMenu();

		if ( !isDefined( level.zarena_wave_active ) || !level.zarena_wave_active )
		{
			self.zarena_bag_swap_pending = false;
			self coliseum_apply_bag_perks( bag );
			if ( isDefined( level.zarena_insertion_done ) && level.zarena_insertion_done && isAlive( self ) )
			{
				weapon = self coliseum_give_loadout();
				if ( isDefined( weapon ) )
				{
					self setSpawnWeapon( weapon );
					self switchToWeapon( weapon );
				}
			}
		}
		else
		{
			self.zarena_bag_swap_pending = true;
		}
		self notify( "zarena_backpack_selected" );
	}
}

coliseum_waittill_or_timeout( message, seconds )
{
	player = self;
	thread coliseum_timeout_notify( player, message, seconds );
	self waittill( message );
}

coliseum_timeout_notify( player, message, seconds )
{
	wait( seconds );
	if ( isDefined( player ) && isDefined( player.zarena_backpack_selected ) && player.zarena_backpack_selected )
		return;
	if ( isDefined( player ) )
		player notify( message );
}

player_connect()
{
	self endon( "disconnect" );

	self coliseum_precache_all_loadouts();

	self setClientDvar( "3440", GetDvar( "3440" ) );
	self setClientDvar( "3441", GetDvar( "3441" ) );
	self setClientDvar( "3442", GetDvar( "3442" ) );
	self setClientDvar( "3443", GetDvar( "3443" ) );
	self setClientDvar( "3444", GetDvar( "3444" ) );
	self setClientDvar( "3454", GetDvar( "3454" ) );
	self setClientDvar( "3445", "0" );
	self setClientDvar( "3448", GetDvar( "3448" ) );
	self setClientDvar( "3449", GetDvar( "3449" ) );

	for ( slot = 1; slot <= 4; slot++ )
		self setClientDvar( "ui_zarena_skill_list_" + slot, GetDvar( "ui_zarena_skill_list_" + slot ) );

	self thread coliseum_backpack_menu_init();
	self.zarena_coliseum_begin_seen = false;
	self thread coliseum_begin_flag();
	self thread coliseum_initial_spawn();
}

coliseum_begin_flag()
{
	self endon( "disconnect" );
	self waittill( "begin" );
	self.zarena_coliseum_begin_seen = true;
}

coliseum_initial_spawn()
{
	self endon( "disconnect" );

	waited = 0;
	while ( waited < 60 )
	{
		if ( isDefined( self.zarena_coliseum_begin_seen ) && self.zarena_coliseum_begin_seen )
			break;
		wait( 0.25 );
		waited = waited + 0.25;
	}

	if ( !isDefined( self.zarena_backpack_selected ) )
	{
		self thread coliseum_open_backpack_menu();
		self coliseum_waittill_or_timeout( "zarena_backpack_selected", 15 );
	}

	self coliseum_spawn_body();
	if ( isAlive( self ) && self.sessionstate == "playing" )
		level.zarena_insertion_done = true;
}

coliseum_spawn_body()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	if ( isDefined( self.zarena_spawn_in_progress ) && self.zarena_spawn_in_progress )
		return;
	self.zarena_spawn_in_progress = true;

	starts = coliseum_player_starts();
	angles = coliseum_player_angles();
	slot = self getEntityNumber() % starts.size;

	self maps\mp\gametypes\_zarena_coliseum_revive::close_revive_panel();
	maps\mp\gametypes\_zarena_coliseum_spectacle::release_player_camera_lock( self );
	self closeMenu();
	self closeInGameMenu();
	self cameraUnlink();
	self unlink();
	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.statusicon = "";
	self.laststand = false;
	self.zarena_laststand_resolved = false;
	self.zarena_respawn_requested = false;
	self.zarena_bag_swap_pending = false;
	self.col_on_frozen_floor = false;
	self.maxhealth = 100;
	self.health = self.maxhealth;
	self.allowJump = true;
	self enableWeapons();
	self enableOffhandWeapons();
	self allowAds( true );
	self freezeControls( false );
	self.ignoreme = false;
	self setDontTarget( false );

	self spawn( starts[ slot ], angles[ slot ] );
	codolprintln( "CoDOL zarena coliseum: spawned player " + self getEntityNumber() + " at " + self.origin );

	weapon = undefined;
	for ( attempt = 0; attempt < 20; attempt++ )
	{
		if ( codol_weaponRecipeVersion() == 2 )
			weapon = self coliseum_give_loadout();
		else
			weapon = self coliseum_give_default_pistol();
		if ( isDefined( weapon ) )
			break;
		wait( 0.25 );
	}
	if ( !isDefined( weapon ) )
		weapon = self coliseum_give_default_pistol();
	if ( isDefined( weapon ) )
	{
		self setSpawnWeapon( weapon );
		self switchToWeapon( weapon );
	}
	if ( isDefined( self.zarena_backpack_selected ) && self.zarena_backpack_selected && isDefined( self.zarena_backpack_bag ) )
		self coliseum_apply_bag_perks( self.zarena_backpack_bag );

	self maps\mp\gametypes\_zarena_coliseum_progression::restore_skills();
	self.zarena_spawn_in_progress = false;
	self.zarena_insertion_done = true;
	self thread coliseum_health_regen();
	self thread coliseum_ammo_regen();
	self thread maps\mp\gametypes\_zarena_coliseum_progression::watch_ultimate_input();
	self thread maps\mp\gametypes\_zarena_coliseum_progression::ultimate_hud();
}

coliseum_health_regen()
{
	self notify( "coliseum_health_regen_replaced" );
	self endon( "coliseum_health_regen_replaced" );
	level endon( "zarena_end_game" );
	self endon( "death" );
	self endon( "disconnect" );

	for ( ;; )
	{
		wait( 0.1 );
		if ( !isAlive( self ) || coliseum_is_in_laststand( self ) || self.health <= 0 || self.health >= self.maxhealth )
			continue;
		fast = isDefined( self.col_fast_regen_until ) && getTime() < self.col_fast_regen_until;
		has_105 = self maps\mp\gametypes\_zarena_coliseum_progression::has_skill( 105 );
		delay = 5000;
		step = 10;
		if ( has_105 )
		{
			delay = 3500;
			step = 15;
		}
		if ( fast )
		{
			delay = 2000;
			step = 18;
		}
		if ( !isDefined( self.zarenaLastDamageTime ) || getTime() - self.zarenaLastDamageTime < delay )
			continue;
		self.health = self.health + step;
		if ( self.health > self.maxhealth )
			self.health = self.maxhealth;
	}
}

coliseum_reserve_arrow_pulse()
{
	self notify( "coliseum_ammo_pulse" );
	self endon( "disconnect" );
	self endon( "coliseum_ammo_pulse" );
	self setClientDvar( "3445", "1" );
	wait( 0.6 );
	self setClientDvar( "3445", "0" );
}

coliseum_ammo_regen()
{
	self notify( "coliseum_ammo_regen_replaced" );
	self endon( "coliseum_ammo_regen_replaced" );
	level endon( "zarena_end_game" );
	self endon( "death" );
	self endon( "disconnect" );
	self setClientDvar( "3445", "0" );

	for ( ;; )
	{
		wait( 1.0 );
		if ( !isAlive( self ) || coliseum_is_in_laststand( self ) )
			continue;
		weapons = self getWeaponsListPrimaries();
		if ( !isDefined( weapons ) || weapons.size < 1 )
			continue;
		restocked = false;
		for ( i = 0; i < weapons.size; i++ )
		{
			weapon = weapons[ i ];
			if ( !isDefined( weapon ) || weapon == "none" || !self hasWeapon( weapon ) )
				continue;
			if ( isDefined( level.laststandpistol ) && weapon == level.laststandpistol )
				continue;
			clip = self getweaponammoclip( weapon );
			old_stock = self getweaponammostock( weapon );
			self giveMaxAmmo( weapon );
			maxstock = self getweaponammostock( weapon );
			stock = old_stock + 10;
			if ( stock > maxstock )
				stock = maxstock;
			self setweaponammostock( weapon, stock );
			self setweaponammoclip( weapon, clip );
			if ( stock > old_stock )
				restocked = true;
		}
		if ( restocked )
			self thread coliseum_reserve_arrow_pulse();
	}
}

coliseum_is_in_laststand( player )
{
	return maps\mp\gametypes\_zarena_coliseum_revive::is_in_laststand( player );
}

coliseum_is_zombie( attacker )
{
	return isDefined( attacker ) && isDefined( attacker.is_zombie ) && attacker.is_zombie;
}

player_disconnect()
{
	maps\mp\gametypes\_zarena_coliseum_spectacle::release_player_camera_lock( self );
	self maps\mp\gametypes\_zarena_coliseum_revive::close_revive_panel();
	self maps\mp\gametypes\_zarena_coliseum_progression::close_player_skill_menu();
	self maps\mp\gametypes\_zarena_coliseum_progression::cleanup_ultimate_hud();
	self coliseum_cleanup_damage_popups();
}

player_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( coliseum_is_in_laststand( self ) )
		return;
	if ( isDefined( self.zarena_token_protect_until ) && getTime() < self.zarena_token_protect_until )
		return;
	if ( coliseum_is_zombie( eAttacker ) )
	{
		bite_cap = 50;
		if ( sMeansOfDeath == "MOD_MELEE" && isDefined( level.zarena_melee_weapon ) && sWeapon == level.zarena_melee_weapon )
		{
			if ( isDefined( eAttacker.zarena_species ) && ( eAttacker.zarena_species == "heavy" || eAttacker.zarena_species == "miniboss" ) )
			{
				// Retail zombie_goliath_melee_mp = 75 on Hero, scaled 52/62/75 by tier.
				if ( level.col_mode_key == "hero" || level.col_mode_key == "unlimited" )
					bite_cap = 75;
				else if ( level.col_mode_key == "veteran" )
					bite_cap = 62;
				else
					bite_cap = 52;
			}
			else if ( isDefined( eAttacker.zarena_is_elite ) && eAttacker.zarena_is_elite )
			{
				bite_cap = 40;
			}
			else
			{
				bite_cap = getDvarInt( "zarena_zombie_bite_damage", 25 );
				if ( bite_cap < 1 )
					bite_cap = 1;
			}
		}
		if ( iDamage > bite_cap )
			iDamage = bite_cap;
	}
	iDamage = self maps\mp\gametypes\_zarena_perks::damage_override( iDamage, sMeansOfDeath );
	if ( iDamage <= 0 )
		return;
	iDamage = self maps\mp\gametypes\_zarena_coliseum_progression::incoming_damage_override( iDamage, eAttacker, sMeansOfDeath );
	if ( iDamage <= 0 )
		return;
	if ( !isDefined( level.iDFLAGS_NO_ARMOR ) || !( iDFlags & level.iDFLAGS_NO_ARMOR ) )
	{
		iDamage = self codol_absorbarmor( iDamage );
		if ( iDamage <= 0 )
			return;
	}
	if ( ( isDefined( self.sessionstate ) && self.sessionstate != "playing" ) ||
	     ( isDefined( self.health ) && self.health <= 0 ) )
		return;
	self.zarenaLastDamageTime = getTime();
	self finishPlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

player_laststand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	maps\mp\gametypes\_zarena_coliseum_spectacle::release_player_camera_lock( self );
	self maps\mp\gametypes\_zarena_coliseum_progression::close_player_skill_menu();
	self maps\mp\gametypes\_zarena_coliseum_revive::on_player_laststand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

player_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	maps\mp\gametypes\_zarena_coliseum_spectacle::release_player_camera_lock( self );
	self maps\mp\gametypes\_zarena_coliseum_progression::close_player_skill_menu();
	self maps\mp\gametypes\_zarena_coliseum_revive::on_player_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

coliseum_hitmarker_eligible_mod( sMeansOfDeath )
{
	if ( !isDefined( sMeansOfDeath ) )
		return false;
	return sMeansOfDeath == "MOD_RIFLE_BULLET" || sMeansOfDeath == "MOD_PISTOL_BULLET" ||
	       sMeansOfDeath == "MOD_EXPLOSIVE_BULLET" || sMeansOfDeath == "MOD_HEAD_SHOT" ||
	       sMeansOfDeath == "MOD_MELEE" || sMeansOfDeath == "MOD_IMPACT" ||
	       sMeansOfDeath == "MOD_GRENADE" || sMeansOfDeath == "MOD_GRENADE_SPLASH" ||
	       sMeansOfDeath == "MOD_PROJECTILE" || sMeansOfDeath == "MOD_PROJECTILE_SPLASH" ||
	       sMeansOfDeath == "MOD_EXPLOSIVE";
}

coliseum_show_hitmarker( headshot, lethal )
{
	if ( !isDefined( self ) || !isPlayer( self ) || isDefined( self.pveOwner ) || self codol_pveCompanionSeat() )
		return;
	self endon( "disconnect" );
	if ( !isDefined( level.zarena_hitmarker_ready ) || !level.zarena_hitmarker_ready )
		return;
	// Same-frame kill priority: prevent multi-pellet non-lethal hits from
	// overwriting a lethal red X in the same 50ms server frame.
	if ( !lethal && isDefined( self.col_kill_fb_time ) && self.col_kill_fb_time == getTime() )
		return;
	if ( lethal )
		self.col_kill_fb_time = getTime();
	if ( !isDefined( self.zarena_hitmarker ) )
	{
		marker = newClientHudElem( self );
		marker.x = -12;
		marker.y = -12;
		marker.horzAlign = "center";
		marker.vertAlign = "middle";
		marker.alpha = 0;
		marker.archived = true;
		marker.foreground = true;
		marker.hidewheninmenu = true;
		marker setShader( "damage_feedback", 24, 48 );
		self.zarena_hitmarker = marker;
	}
	if ( lethal )
	{
		if ( headshot )
		{
			self.zarena_hitmarker setShader( "kill_feedback_headshot", 24, 48 );
			self.zarena_hitmarker.color = ( 1, 1, 1 );
			self.zarena_hitmarker.alpha = 1;
			self.zarena_hitmarker fadeOverTime( 1 );
			self.zarena_hitmarker.alpha = 0;
			if ( soundExists( "mp_headshot" ) )
				self playLocalSound( "mp_headshot" );
		}
		else
		{
			self.zarena_hitmarker setShader( "kill_feedback", 24, 48 );
			self.zarena_hitmarker.color = ( 1, 1, 1 );
			self.zarena_hitmarker.alpha = 1;
			self.zarena_hitmarker fadeOverTime( 1 );
			self.zarena_hitmarker.alpha = 0;
			if ( soundExists( "mp_hit_kill" ) )
				self playLocalSound( "mp_hit_kill" );
		}
	}
	else if ( headshot )
	{
		self.zarena_hitmarker setShader( "damage_feedback_headshot", 24, 48 );
		self.zarena_hitmarker.color = ( 1, 1, 1 );
		self.zarena_hitmarker.alpha = 1;
		self.zarena_hitmarker fadeOverTime( 1 );
		self.zarena_hitmarker.alpha = 0;
		if ( soundExists( "MP_hit_alert" ) )
			self playLocalSound( "MP_hit_alert" );
	}
	else
	{
		self.zarena_hitmarker setShader( "damage_feedback", 24, 48 );
		self.zarena_hitmarker.color = ( 1, 1, 1 );
		self.zarena_hitmarker.alpha = 1;
		self.zarena_hitmarker fadeOverTime( 1 );
		self.zarena_hitmarker.alpha = 0;
		if ( soundExists( "MP_hit_alert" ) )
			self playLocalSound( "MP_hit_alert" );
	}
}

// ---------------------------------------------------------------------------
// 3D World-Space Floating Damage Numbers (6 pooled HUD slots + 6 reusable
// tag_origin anchors per player, same-tick shotgun pellet aggregation).
// ---------------------------------------------------------------------------
coliseum_init_damage_popups()
{
	if ( isDefined( self.col_dmg_popups ) )
		return;
	self.col_dmg_popups = [];
	self.col_dmg_anchors = [];
	self.col_dmg_idx = 0;
	for ( i = 0; i < 6; i++ )
	{
		anchor = spawn( "script_model", self.origin );
		if ( isDefined( anchor ) )
		{
			anchor setModel( "tag_origin" );
			anchor notSolid();
		}
		h = newClientHudElem( self );
		h.horzAlign = "fullscreen";
		h.vertAlign = "fullscreen";
		h.alignX = "center";
		h.alignY = "middle";
		h.font = "objective";
		h.fontScale = 1.35;
		h.color = ( 1, 1, 1 );
		h.alpha = 0;
		h.archived = false;
		h.foreground = true;
		h.hidewheninmenu = true;
		h.sort = 12;
		self.col_dmg_anchors[ i ] = anchor;
		self.col_dmg_popups[ i ] = h;
	}
}

coliseum_cleanup_damage_popups()
{
	self notify( "col_dmg_agg_flush" );
	if ( isDefined( self.col_dmg_popups ) )
	{
		for ( i = 0; i < self.col_dmg_popups.size; i++ )
		{
			self notify( "col_dmg_slot_" + i );
			if ( isDefined( self.col_dmg_popups[ i ] ) )
				self.col_dmg_popups[ i ] destroy();
		}
	}
	if ( isDefined( self.col_dmg_anchors ) )
	{
		for ( i = 0; i < self.col_dmg_anchors.size; i++ )
		{
			if ( isDefined( self.col_dmg_anchors[ i ] ) )
				self.col_dmg_anchors[ i ] delete();
		}
	}
	self.col_dmg_anchors = undefined;
	self.col_dmg_popups = undefined;
	self.col_dmg_agg_active = false;
	self.col_dmg_agg_tid = undefined;
}

coliseum_record_damage_popup( target, amount, hit_pos, headshot, lethal )
{
	if ( !isDefined( self ) || !isPlayer( self ) || isDefined( self.pveOwner ) || self codol_pveCompanionSeat() || level.gameEnded )
		return;
	amt = int( amount );
	if ( amt < 1 )
		return;
	if ( !isDefined( self.col_dmg_popups ) )
		self coliseum_init_damage_popups();

	pos = hit_pos;
	if ( !isDefined( pos ) )
	{
		if ( isDefined( target ) && isDefined( target.origin ) )
			pos = target.origin + ( 0, 0, 56 );
		else
			return;
	}
	tid = -1;
	if ( isDefined( target ) )
		tid = target getEntityNumber();

	// Aggregate multi-pellet hits (e.g. shotgun) landing in the same 50ms tick
	// on the same target entity number (int key, safe even if target dies/deletes).
	if ( isDefined( self.col_dmg_agg_active ) && self.col_dmg_agg_active &&
	     isDefined( self.col_dmg_agg_tid ) && tid >= 0 && self.col_dmg_agg_tid == tid )
	{
		self.col_dmg_agg_total = self.col_dmg_agg_total + amt;
		if ( isDefined( headshot ) && headshot )
			self.col_dmg_agg_head = true;
		if ( isDefined( lethal ) && lethal )
			self.col_dmg_agg_kill = true;
		self.col_dmg_agg_pos = pos;
		return;
	}

	// If switching targets within the same tick, flush previous target immediately.
	if ( isDefined( self.col_dmg_agg_active ) && self.col_dmg_agg_active )
	{
		self coliseum_emit_damage_popup( self.col_dmg_agg_total, self.col_dmg_agg_pos, self.col_dmg_agg_head, self.col_dmg_agg_kill );
		self.col_dmg_agg_active = false;
	}

	self.col_dmg_agg_active = true;
	self.col_dmg_agg_tid = tid;
	self.col_dmg_agg_total = amt;
	self.col_dmg_agg_pos = pos;
	self.col_dmg_agg_head = isDefined( headshot ) && headshot;
	self.col_dmg_agg_kill = isDefined( lethal ) && lethal;
	self thread coliseum_flush_damage_popup();
}

coliseum_flush_damage_popup()
{
	self notify( "col_dmg_agg_flush" );
	self endon( "col_dmg_agg_flush" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	wait( 0.05 );
	if ( !isDefined( self.col_dmg_agg_active ) || !self.col_dmg_agg_active )
		return;
	amt = self.col_dmg_agg_total;
	pos = self.col_dmg_agg_pos;
	hs = self.col_dmg_agg_head;
	kill = self.col_dmg_agg_kill;
	self.col_dmg_agg_active = false;
	self.col_dmg_agg_tid = undefined;
	self coliseum_emit_damage_popup( amt, pos, hs, kill );
}

coliseum_emit_damage_popup( amount, pos, headshot, lethal )
{
	if ( !isDefined( self.col_dmg_popups ) || self.col_dmg_popups.size < 1 )
		return;
	slot = self.col_dmg_idx % self.col_dmg_popups.size;
	self.col_dmg_idx = ( slot + 1 ) % self.col_dmg_popups.size;
	self thread coliseum_animate_damage_popup( slot, amount, pos, headshot, lethal );
}

coliseum_animate_damage_popup( slot, amount, pos, headshot, lethal )
{
	self endon( "disconnect" );
	ev = "col_dmg_slot_" + slot;
	self notify( ev );
	self endon( ev );
	if ( !isDefined( self.col_dmg_popups ) || !isDefined( self.col_dmg_popups[ slot ] ) )
		return;

	h = self.col_dmg_popups[ slot ];
	anchor = undefined;
	if ( isDefined( self.col_dmg_anchors ) && isDefined( self.col_dmg_anchors[ slot ] ) )
	{
		anchor = self.col_dmg_anchors[ slot ];
		anchor.origin = pos + ( randomIntRange( -10, 11 ), randomIntRange( -10, 11 ), 12 );
	}

	if ( headshot )
	{
		h.color = ( 1.0, 0.72, 0.14 );
		h.fontScale = 1.6;
	}
	else if ( lethal )
	{
		h.color = ( 1.0, 0.28, 0.24 );
		h.fontScale = 1.5;
	}
	else
	{
		h.color = ( 1.0, 1.0, 1.0 );
		h.fontScale = 1.3;
	}

	h moveOverTime( 0.001 );
	if ( isDefined( anchor ) )
	{
		h.horzAlign = "fullscreen";
		h.vertAlign = "fullscreen";
		h clearTargetEnt();
		h setTargetEnt( anchor );
	}
	else
	{
		h.horzAlign = "center";
		h.vertAlign = "middle";
		h clearTargetEnt();
	}
	h.x = 0;
	h.y = -8;
	h setValue( int( amount ) );
	h fadeOverTime( 0.001 );
	h.alpha = 1;
	h moveOverTime( 0.55 );
	h.x = randomIntRange( -14, 15 );
	h.y = -64;
	wait( 0.22 );
	h fadeOverTime( 0.33 );
	h.alpha = 0;
}

actor_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( !isAlive( self ) || self.health <= 0 || iDamage <= 0 )
		return;
	if ( isDefined( self.zarena_culled ) && self.zarena_culled )
		return;
	if ( isDefined( self.is_zombie ) && self.is_zombie )
	{
		if ( isDefined( eAttacker ) && !isPlayer( eAttacker ) && eAttacker != self && coliseum_is_zombie( eAttacker ) )
			return;
		if ( ( !isDefined( eAttacker ) || !isPlayer( eAttacker ) ) &&
		     isDefined( eInflictor ) && eInflictor != self && coliseum_is_zombie( eInflictor ) )
			return;
	}
	player_hit = isDefined( eAttacker ) && isPlayer( eAttacker ) && isDefined( self.is_zombie ) && self.is_zombie;
	before = self.health;
	headshot = isDefined( sHitLoc ) && ( sHitLoc == "head" || sHitLoc == "helmet" );
	eligible_fb = player_hit && coliseum_hitmarker_eligible_mod( sMeansOfDeath );

	if ( player_hit )
	{
		if ( sMeansOfDeath != "MOD_UNKNOWN" )
			iDamage = eAttacker maps\mp\gametypes\_zarena_coliseum_progression::outgoing_damage_override( iDamage, sMeansOfDeath, self, headshot );
		if ( isDefined( self.col_miniboss_shielded ) && self.col_miniboss_shielded )
		{
			iDamage = int( iDamage * 0.5 );
			if ( iDamage < 1 )
				iDamage = 1;
		}
		if ( sMeansOfDeath != "MOD_UNKNOWN" &&
		     isDefined( level.col_pwup_instakill_until ) && getTime() < level.col_pwup_instakill_until &&
		     !( isDefined( self.zarena_is_boss ) && self.zarena_is_boss ) &&
		     !( isDefined( self.zarena_is_miniboss ) && self.zarena_is_miniboss ) )
		{
			if ( iDamage < self.health + 100 )
				iDamage = self.health + 100;
		}
		if ( iDamage <= 0 )
			return;
		self.zarena_pending_attacker = eAttacker;
		self.zarena_pending_time = getTime();
		self.zarena_pending_wave = level.zarena_current_wave;
	}

	self finishActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );

	if ( player_hit && isDefined( self ) )
	{
		self.zarena_pending_attacker = undefined;
		has_hp = isDefined( self.health );
		killed_now = ( isDefined( self.zarena_death_counted ) && self.zarena_death_counted ) ||
		             ( has_hp && self.health <= 0 );
		took_damage = ( has_hp && self.health < before ) || killed_now;
		if ( took_damage )
		{
			self.zarena_last_attacker = eAttacker;
			self.zarena_last_attacker_time = getTime();
			self.zarena_last_attacker_wave = level.zarena_current_wave;
			if ( eligible_fb && isDefined( eAttacker ) && isPlayer( eAttacker ) && !isDefined( eAttacker.pveOwner ) )
			{
				eAttacker thread coliseum_show_hitmarker( headshot, killed_now );
				shown_dmg = iDamage;
				if ( has_hp && !killed_now && before > self.health )
					shown_dmg = before - self.health;
				hit_pt = vPoint;
				if ( !isDefined( hit_pt ) || ( hit_pt[ 0 ] == 0 && hit_pt[ 1 ] == 0 && hit_pt[ 2 ] == 0 ) )
					hit_pt = self.origin + ( 0, 0, 56 );
				eAttacker coliseum_record_damage_popup( self, shown_dmg, hit_pt, headshot, killed_now );
			}
			if ( !killed_now && sMeansOfDeath != "MOD_UNKNOWN" && isDefined( eAttacker ) && isPlayer( eAttacker ) )
				eAttacker maps\mp\gametypes\_zarena_coliseum_progression::on_player_hit_zombie( self, sMeansOfDeath, iDamage );
		}
	}
}

coliseum_register_fx_carrier( carrier, fx_handle, scope_wave )
{
	if ( !isDefined( carrier ) )
		return;
	if ( !isDefined( level.col_fx_carriers ) )
		level.col_fx_carriers = [];
	rec = spawnStruct();
	rec.ent = carrier;
	rec.fx = fx_handle;
	rec.wave = scope_wave;
	rec.released = false;
	carrier.col_fx_rec = rec;
	level.col_fx_carriers[ level.col_fx_carriers.size ] = rec;
}

coliseum_release_fx_carrier( carrier )
{
	if ( !isDefined( carrier ) )
		return;
	if ( isDefined( carrier.col_fx_rec ) )
	{
		rec = carrier.col_fx_rec;
		if ( rec.released )
			return;
		rec.released = true;
		if ( isDefined( rec.is_timed ) && rec.is_timed &&
		     isDefined( level.col_timed_fx_active ) && level.col_timed_fx_active > 0 )
			level.col_timed_fx_active--;
		if ( isDefined( rec.fx ) && rec.fx > 0 )
			stopFxOnTag( rec.fx, carrier, "tag_origin" );
	}
	carrier delete();
}

coliseum_cleanup_fx_carriers( scope_wave )
{
	if ( !isDefined( level.col_fx_carriers ) )
		return;
	kept = [];
	for ( i = 0; i < level.col_fx_carriers.size; i++ )
	{
		rec = level.col_fx_carriers[ i ];
		if ( !isDefined( rec ) || rec.released || !isDefined( rec.ent ) )
			continue;
		if ( scope_wave < 0 || rec.wave == scope_wave )
		{
			rec.released = true;
			if ( isDefined( rec.is_timed ) && rec.is_timed &&
			     isDefined( level.col_timed_fx_active ) && level.col_timed_fx_active > 0 )
				level.col_timed_fx_active--;
			if ( isDefined( rec.fx ) && rec.fx > 0 )
				stopFxOnTag( rec.fx, rec.ent, "tag_origin" );
			rec.ent delete();
		}
		else
		{
			kept[ kept.size ] = rec;
		}
	}
	level.col_fx_carriers = kept;
}

// Plays any potentially-looping FX on a bounded temporary tag_origin carrier
// and guarantees stopFxOnTag + entity deletion on expiry, wave end, or endgame
// so looping world FX (e.g. hellhound flamethrower, transform stages, steam)
// can NEVER linger permanently on the arena floor.
coliseum_play_timed_fx( fx_id, origin, angles, duration_sec )
{
	if ( level.gameEnded || !isDefined( fx_id ) || fx_id <= 0 || !isDefined( origin ) )
		return;
	if ( !isDefined( level.col_timed_fx_active ) )
		level.col_timed_fx_active = 0;
	if ( level.col_timed_fx_active >= 28 )
		return;
	if ( !isDefined( duration_sec ) || duration_sec < 0.25 )
		duration_sec = 0.8;
	if ( duration_sec > 8.0 )
		duration_sec = 8.0;

	wave = level.zarena_current_wave;
	carrier = spawn( "script_model", origin );
	if ( !isDefined( carrier ) )
		return;
	carrier setModel( "tag_origin" );
	carrier notSolid();
	if ( isDefined( angles ) )
		carrier.angles = angles;

	level.col_timed_fx_active++;
	coliseum_register_fx_carrier( carrier, 0, wave );
	if ( isDefined( carrier.col_fx_rec ) )
		carrier.col_fx_rec.is_timed = true;
	level thread coliseum_timed_fx_lifecycle( carrier, fx_id, wave, duration_sec );
}

coliseum_timed_fx_lifecycle( carrier, fx_id, wave, duration_sec )
{
	wait( 0.05 );
	if ( isDefined( carrier ) && !level.gameEnded && level.zarena_current_wave == wave &&
	     ( !isDefined( carrier.col_fx_rec ) || !carrier.col_fx_rec.released ) )
	{
		playFxOnTag( fx_id, carrier, "tag_origin" );
		if ( isDefined( carrier.col_fx_rec ) )
			carrier.col_fx_rec.fx = fx_id;
		deadline = getTime() + int( duration_sec * 1000 );
		while ( !level.gameEnded && isDefined( carrier ) &&
		        ( !isDefined( carrier.col_fx_rec ) || !carrier.col_fx_rec.released ) &&
		        getTime() < deadline )
		{
			if ( level.zarena_current_wave != wave )
				break;
			wait( 0.1 );
		}
	}
	coliseum_release_fx_carrier( carrier );
}

coliseum_wait_for_first_player()
{
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		if ( isDefined( level.zarena_insertion_done ) && level.zarena_insertion_done )
			break;
		wait( 0.5 );
	}
	level thread maps\mp\gametypes\_zarena_coliseum_revive::watch_team_wipe();
	maps\mp\gametypes\_zarena_coliseum_spectacle::run_match_intro();
	if ( !level.gameEnded )
		level thread coliseum_wave_loop();
}

coliseum_update_remaining()
{
	remaining = level.zarena_target_total - level.zarena_killed;
	if ( remaining < 0 )
		remaining = 0;
	level.zarena_wave_remaining = remaining;
	coliseum_set_dvar( "3444", remaining );
}

coliseum_remove_enemy( ai )
{
	if ( !isDefined( level.zarena_enemies ) )
		return;
	kept = [];
	for ( i = 0; i < level.zarena_enemies.size; i++ )
	{
		if ( isDefined( level.zarena_enemies[ i ] ) && level.zarena_enemies[ i ] != ai )
			kept[ kept.size ] = level.zarena_enemies[ i ];
	}
	level.zarena_enemies = kept;
}

coliseum_sweep_corpses()
{
	cleared = codol_clearActorCorpses();
	if ( cleared > 0 )
		codolprintln( "CoDOL zarena coliseum: swept " + cleared + " corpse(s)" );
}

coliseum_count_live_enemies()
{
	if ( !isDefined( level.zarena_enemies ) )
		return 0;
	live = 0;
	kept = [];
	for ( i = 0; i < level.zarena_enemies.size; i++ )
	{
		ai = level.zarena_enemies[ i ];
		if ( isDefined( ai ) && isAlive( ai ) &&
		     !( isDefined( ai.zarena_culled ) && ai.zarena_culled ) &&
		     !( isDefined( ai.zarena_death_counted ) && ai.zarena_death_counted ) )
		{
			live++;
			kept[ kept.size ] = ai;
		}
	}
	level.zarena_enemies = kept;
	return live;
}

coliseum_register_enemy( ai, lane )
{
	rec = spawnStruct();
	rec.retired = false;
	ai.col_death_rec = rec;

	level.zarena_alive = level.zarena_alive + 1;
	level.zarena_spawned = level.zarena_spawned + 1;
	level.zarena_enemies[ level.zarena_enemies.size ] = ai;
	coliseum_update_remaining();

	ai thread coliseum_chase_player();
	level thread coliseum_watch_enemy_death( ai, rec );
	if ( isDefined( lane ) )
		level thread maps\mp\gametypes\_zarena_coliseum_arena::watch_tunnel_progress( ai, lane );
	level thread maps\mp\gametypes\_zarena_coliseum_arena::watch_arena_unstuck( ai );
}

// Aerial creatures (Chomper Flier) own their 3D flight splines without ground
// pathing or tunnel rescue threads.
coliseum_register_aerial_enemy( ai )
{
	rec = spawnStruct();
	rec.retired = false;
	ai.col_death_rec = rec;

	level.zarena_alive = level.zarena_alive + 1;
	level.zarena_spawned = level.zarena_spawned + 1;
	level.zarena_enemies[ level.zarena_enemies.size ] = ai;
	coliseum_update_remaining();
	level thread coliseum_watch_enemy_death( ai, rec );
}

coliseum_wave_loop()
{
	level endon( "zarena_end_game" );

	unlimited = maps\mp\gametypes\_zarena_coliseum_waves::is_unlimited( level.col_mode_key );
	wave = 1;

	while ( !level.gameEnded && ( unlimited || wave <= level.zarena_total_waves ) )
	{
		row = maps\mp\gametypes\_zarena_coliseum_waves::row_for_wave( level.zarena_waves, level.col_mode_key, wave );
		if ( !isDefined( row ) )
			break;

		countdown = 6;
		if ( wave > 1 )
		{
			countdown = row[ "intermission" ];
			if ( countdown > 12 )
				countdown = 12;
			if ( countdown < 6 )
				countdown = 6;
			level thread maps\mp\gametypes\_zarena_coliseum_spectacle::show_info_card( "nextround", 3.5 );
		}
		coliseum_set_dvar( "3454", 1 );
		coliseum_set_dvar( "3440", getTime() + countdown * 1000 );
		wait( countdown );
		if ( level.gameEnded )
			return;

		maps\mp\gametypes\_zarena_coliseum_progression::close_all_skill_menus();
		coliseum_set_dvar( "3454", 0 );
		coliseum_set_dvar( "3440", 0 );
		level.zarena_current_wave = wave;
		coliseum_set_dvar( "3441", wave );

		maps\mp\gametypes\_zarena_coliseum_progression::set_gambler_enabled( row[ "gambler" ] == 1 );
		maps\mp\gametypes\_zarena_coliseum_arena::open_wave_lanes( row[ "lanes" ], wave );
		if ( level.gameEnded )
			return;

		// Announce wave start via high-altitude info_card & sound sting.
		if ( row[ "category" ] == "special" )
			level thread maps\mp\gametypes\_zarena_coliseum_spectacle::show_info_card( "rampage", 3.5 );
		else if ( row[ "gambler" ] == 1 && wave > 1 && row[ "category" ] == "normal" )
			level thread maps\mp\gametypes\_zarena_coliseum_spectacle::show_info_card( "luckyevent", 3.5 );
		else
			level thread maps\mp\gametypes\_zarena_coliseum_spectacle::show_info_card( "herecomes", 3.5 );

		if ( soundExists( "zmb_round_begin_sting" ) )
		{
			foreach ( p in getPlayers() )
			{
				if ( isDefined( p ) )
					p playLocalSound( "zmb_round_begin_sting" );
			}
		}

		players = getPlayers();
		pcount = 1;
		if ( isDefined( players ) && players.size > 1 )
			pcount = players.size;

		add_count = maps\mp\gametypes\_zarena_coliseum_waves::wave_add_count( row, pcount );
		max_active = maps\mp\gametypes\_zarena_coliseum_waves::wave_max_active( row, pcount );
		roster = maps\mp\gametypes\_zarena_coliseum_waves::build_roster( row, add_count );
		health = maps\mp\gametypes\_zarena_coliseum_waves::wave_health( wave, level.col_mode_key );
		speed = maps\mp\gametypes\_zarena_coliseum_waves::wave_speed( wave, level.col_mode_key );
		is_boss_wave = ( row[ "boss" ] == "boss_rocketman" );
		is_miniboss_wave = ( row[ "category" ] == "miniboss" );

		level.zarena_wave_active = true;
		level.zarena_target_total = add_count + int( is_boss_wave ) + int( is_miniboss_wave );
		level.zarena_spawned = 0;
		level.zarena_killed = 0;
		level.zarena_alive = 0;
		level.zarena_enemies = [];
		level.zarena_boss = undefined;
		level.zarena_boss_alive = false;
		coliseum_update_remaining();

		// Activate Green-Circle Transform & 3-tier Environmental Hazards per CSV row.
		maps\mp\gametypes\_zarena_coliseum_hazards::start_wave_transform( row, wave, health, speed, pcount );
		if ( row[ "hazard" ] >= 1 )
			maps\mp\gametypes\_zarena_coliseum_hazards::start_wave_hazards( row[ "hazard" ], wave );

		codolprintln( "CoDOL zarena coliseum: wave " + wave + " mode=" + level.col_mode_key +
			" cat=" + row[ "category" ] + " lanes=" + row[ "lanes" ] +
			" target=" + level.zarena_target_total + " max_ai=" + max_active +
			" hp=" + health + " speed=" + speed + " gambler=" + row[ "gambler" ] +
			" hazard=" + row[ "hazard" ] + " boss=" + int( is_boss_wave ) + " miniboss=" + int( is_miniboss_wave ) );

		if ( is_miniboss_wave )
		{
			mb = maps\mp\gametypes\_zarena_coliseum_specials::spawn_miniboss( level.col_mode_key, wave );
			if ( !isDefined( mb ) )
			{
				// Graceful accounting adjustment if actor slot unavailable.
				if ( level.zarena_target_total > add_count )
					level.zarena_target_total = add_count;
				coliseum_update_remaining();
			}
		}

		if ( is_boss_wave )
		{
			boss_ent = maps\mp\gametypes\_zarena_coliseum_boss::spawn_rocket_boss( row[ "boss_skills" ], level.col_mode_key );
			if ( !isDefined( boss_ent ) )
			{
				codolprintln( "CoDOL zarena coliseum: ERROR boss spawn failed on wave " + wave );
				level thread coliseum_finish_match( false, "coliseum_boss_spawn_failed" );
				return;
			}
		}

		wave_ok = coliseum_run_wave( roster, health, speed, is_boss_wave, max_active );
		level.zarena_wave_active = false;
		level notify( "coliseum_wave_ended" );
		maps\mp\gametypes\_zarena_coliseum_hazards::stop_wave_hazards();
		maps\mp\gametypes\_zarena_coliseum_hazards::stop_wave_transform();
		maps\mp\gametypes\_zarena_coliseum_boss::park_all_firebomb_spheres();
		coliseum_reset_vision( 0.5 );
		coliseum_cleanup_fx_carriers( wave );
		level.col_pwup_active = 0;
		if ( !wave_ok || level.gameEnded )
			return;
		codolprintln( "CoDOL zarena coliseum: wave " + wave + " cleared (killed=" + level.zarena_killed + ")" );

		level thread maps\mp\gametypes\_zarena_coliseum_spectacle::show_info_card( "wavecomplete", 2.5 );
		if ( soundExists( "zmb_round_end_sting" ) )
		{
			foreach ( p in getPlayers() )
			{
				if ( isDefined( p ) )
					p playLocalSound( "zmb_round_end_sting" );
			}
		}

		wait( 1.5 );
		if ( level.gameEnded )
			return;
		coliseum_sweep_corpses();
		maps\mp\gametypes\_zarena_coliseum_arena::close_all_lanes();
		maps\mp\gametypes\_zarena_coliseum_progression::refill_all_players_ammo();
		if ( isDefined( level.pveRedeploySerial ) )
			level.pveRedeploySerial++;
		level notify( "pve_arena_redeploy" );

		foreach ( player in getPlayers() )
		{
			if ( !isDefined( player ) )
				continue;
			if ( isDefined( player.zarena_respawn_requested ) && player.zarena_respawn_requested &&
			     !coliseum_is_in_laststand( player ) )
			{
				player.zarena_respawn_requested = false;
				player thread coliseum_spawn_body();
			}
			else
			{
				player coliseum_apply_pending_bag_swap();
			}
		}

		if ( unlimited || wave < level.zarena_total_waves )
			maps\mp\gametypes\_zarena_coliseum_progression::open_skill_menus( wave, level.zarena_total_waves, level.col_mode_key );

		wave++;
	}

	maps\mp\gametypes\_zarena_coliseum_spectacle::run_victory_podium();
	level thread coliseum_finish_match( true, "coliseum_campaign_cleared" );
}

coliseum_run_wave( roster, health, speed, is_boss_wave, max_active )
{
	level endon( "zarena_end_game" );
	cursor = 0;
	roster_idx = 0;
	consecutive_fail = 0;
	if ( !isDefined( max_active ) || max_active < 8 )
		max_active = 14;

	while ( !level.gameEnded &&
	        ( roster_idx < roster.size || level.zarena_alive > 0 || coliseum_count_live_enemies() > 0 ||
	          ( isDefined( level.col_transform_inflight ) && level.col_transform_inflight > 0 ) ||
	          ( is_boss_wave && level.zarena_boss_alive ) ) )
	{
		// Keep level.zarena_alive reconciled with actual living enemies so a
		// wave can NEVER prematurely clear and slam gates shut on a live zombie.
		live_now = coliseum_count_live_enemies();
		if ( live_now != level.zarena_alive && !( is_boss_wave && level.zarena_boss_alive ) )
			level.zarena_alive = live_now;

		if ( roster_idx < roster.size && level.zarena_alive < max_active )
		{
			species = roster[ roster_idx ];
			sp = maps\mp\gametypes\_zarena_coliseum_arena::pick_lane_spawn( cursor );
			if ( consecutive_fail >= 3 )
			{
				fb = coliseum_zombie_spawns();
				sp = spawnStruct();
				sp.origin = fb[ cursor % fb.size ];
				sp.lane = undefined;
			}
			cursor++;
			ai = maps\mp\gametypes\_zarena_coliseum_specials::spawn_species( species, sp.origin, health, speed, sp.lane );
			if ( isDefined( ai ) )
			{
				roster_idx++;
				consecutive_fail = 0;
				wait( 0.6 );
			}
			else
			{
				consecutive_fail++;
				if ( consecutive_fail >= 12 )
				{
					codolprintln( "CoDOL zarena coliseum: ERROR spawn budget exhausted after 12 consecutive failures on wave " + level.zarena_current_wave );
					level thread coliseum_finish_match( false, "coliseum_spawn_failed" );
					return false;
				}
				wait( 0.5 );
			}
			continue;
		}
		wait( 0.25 );
	}
	return !level.gameEnded;
}

coliseum_closest_player( origin )
{
	best = undefined;
	best_dist = 0;
	foreach ( player in common_scripts\_pve_companion::combatants() )
	{
		if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
			continue;
		if ( coliseum_is_in_laststand( player ) )
			continue;
		d = distanceSquared( origin, player.origin );
		// Tank skill 4 ("Magnet") draws zombie priority (0.36x distance weight).
		if ( player maps\mp\gametypes\_zarena_coliseum_progression::has_skill( 4 ) )
			d = d * 0.36;
		if ( !isDefined( best ) || d < best_dist )
		{
			best = player;
			best_dist = d;
		}
	}
	return best;
}

coliseum_chase_player()
{
	self endon( "death" );
	level endon( "zarena_end_game" );

	for ( ;; )
	{
		if ( level.gameEnded || !isAlive( self ) )
			return;
		self.col_last_origin = self.origin;
		target = coliseum_closest_player( self.origin );
		if ( isDefined( target ) )
		{
			self.favoriteenemy = target;
			self setGoalPos( target.origin );
		}
		wait( 0.4 );
	}
}

coliseum_resolve_kill_attacker( ai, attacker )
{
	if ( isDefined( attacker ) && isPlayer( attacker ) )
		return attacker;
	if ( isDefined( ai ) && isDefined( ai.zarena_pending_attacker ) && isPlayer( ai.zarena_pending_attacker ) &&
	     isDefined( ai.zarena_pending_time ) && ( getTime() - ai.zarena_pending_time ) <= 1000 &&
	     isDefined( ai.zarena_pending_wave ) && ai.zarena_pending_wave == level.zarena_current_wave )
		return ai.zarena_pending_attacker;
	if ( isDefined( ai ) && isDefined( ai.zarena_last_attacker ) && isPlayer( ai.zarena_last_attacker ) &&
	     isDefined( ai.zarena_last_attacker_time ) && ( getTime() - ai.zarena_last_attacker_time ) <= 10000 &&
	     isDefined( ai.zarena_last_attacker_wave ) && ai.zarena_last_attacker_wave == level.zarena_current_wave )
		return ai.zarena_last_attacker;
	return undefined;
}

coliseum_watch_enemy_death( ai, rec )
{
	ai endon( "col_retired" );
	ai waittill( "death", attacker );
	// CRITICAL: rec is a level-owned struct that survives ai delete()!
	// If execute_grunt_transform or coliseum_cull_enemies retired this actor,
	// rec.retired is already true even though isDefined(ai) became false.
	if ( isDefined( rec ) && rec.retired )
		return;
	if ( isDefined( ai ) && ( ( isDefined( ai.zarena_culled ) && ai.zarena_culled ) ||
	                          ( isDefined( ai.zarena_death_counted ) && ai.zarena_death_counted ) ) )
		return;
	if ( isDefined( rec ) )
		rec.retired = true;
	victim_pos = undefined;
	if ( isDefined( ai ) )
	{
		victim_pos = ai.origin;
		if ( !isDefined( victim_pos ) )
			victim_pos = ai.col_last_origin;
		ai.zarena_death_counted = true;
		ai.ignoreme = true;
		if ( isDefined( ai.col_is_aerial ) && ai.col_is_aerial )
			ai hide();
		maps\mp\gametypes\_zarena_coliseum_specials::cleanup_visual_props( ai );
	}
	if ( level.zarena_alive > 0 )
		level.zarena_alive = level.zarena_alive - 1;
	level.zarena_killed = level.zarena_killed + 1;
	coliseum_remove_enemy( ai );
	coliseum_update_remaining();

	credited = coliseum_resolve_kill_attacker( ai, attacker );
	if ( isDefined( credited ) && isPlayer( credited ) )
	{
		if ( !isDefined( credited.kills ) )
			credited.kills = 0;
		credited.kills = credited.kills + 1;
		if ( !isDefined( credited.score ) )
			credited.score = 0;
		pts = 100;
		is_high_drop = false;
		if ( isDefined( ai ) && isDefined( ai.zarena_is_miniboss ) && ai.zarena_is_miniboss )
		{
			pts = 800;
			is_high_drop = true;
		}
		else if ( isDefined( ai ) && isDefined( ai.zarena_is_elite ) && ai.zarena_is_elite )
		{
			pts = 200;
			is_high_drop = true;
		}
		if ( isDefined( level.col_pwup_2x_until ) && getTime() < level.col_pwup_2x_until )
			pts = pts * 2;
		payer = credited common_scripts\_pve_companion::walletOwner();
		if ( isDefined( payer ) )
		{
			if ( !isDefined( payer.score ) )
				payer.score = 0;
			payer.score += pts;
		}
		credited maps\mp\gametypes\_zarena_coliseum_progression::on_player_kill( victim_pos );
		if ( isDefined( victim_pos ) && level.zarena_wave_active && !level.gameEnded )
			level thread coliseum_maybe_drop_powerup( victim_pos, is_high_drop );
	}
}

// ---------------------------------------------------------------------------
// Retail Battlefield Powerup Drops (Double Points / Insta-Kill / Max Ammo / Ult)
// Bounded to max 3 active pickups, 16s global drop cooldown, 20s expiry,
// and guaranteed FX carrier cleanup on pickup, timeout, wave end, or endgame.
// ---------------------------------------------------------------------------
coliseum_maybe_drop_powerup( origin, high_chance )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );
	if ( level.gameEnded || !level.zarena_wave_active || !isDefined( origin ) )
		return;
	if ( !isDefined( level.col_pwup_active ) )
		level.col_pwup_active = 0;
	if ( level.col_pwup_active >= 3 )
		return;
	if ( isDefined( level.col_pwup_next_drop ) && getTime() < level.col_pwup_next_drop )
		return;

	if ( isDefined( high_chance ) && high_chance )
	{
		if ( randomInt( 9 ) >= 4 )
			return;
	}
	else
	{
		if ( randomInt( 8 ) != 0 )
			return;
	}

	level.col_pwup_next_drop = getTime() + 16000;
	level.col_pwup_active = level.col_pwup_active + 1;

	wave = level.zarena_current_wave;
	drop_z = origin[ 2 ] + 24;
	if ( drop_z < 212 || drop_z > 246 )
		drop_z = 218;
	drop_pos = ( origin[ 0 ], origin[ 1 ], drop_z );

	// Keep drop safely inside walkable Coliseum bowl (R <= 1050).
	r2 = drop_pos[ 0 ] * drop_pos[ 0 ] + drop_pos[ 1 ] * drop_pos[ 1 ];
	if ( r2 > 1050 * 1050 )
	{
		scale = 980.0 / sqrt( r2 );
		drop_pos = ( drop_pos[ 0 ] * scale, drop_pos[ 1 ] * scale, 218 );
	}

	kind = randomInt( 4 );
	carrier = spawn( "script_model", drop_pos );
	if ( !isDefined( carrier ) )
	{
		if ( level.col_pwup_active > 0 )
			level.col_pwup_active--;
		return;
	}
	carrier setModel( "tag_origin" );
	carrier notSolid();
	coliseum_register_fx_carrier( carrier, 0, wave );

	if ( soundExists( "zmb_spawn_powerup" ) )
		playSoundAtPosition( "zmb_spawn_powerup", drop_pos );

	wait( 0.05 );
	if ( !isDefined( carrier ) || level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave )
	{
		coliseum_release_fx_carrier( carrier );
		if ( level.col_pwup_active > 0 )
			level.col_pwup_active--;
		return;
	}
	if ( isDefined( level.col_fx_pwup_on ) && level.col_fx_pwup_on > 0 )
	{
		playFxOnTag( level.col_fx_pwup_on, carrier, "tag_origin" );
		if ( isDefined( carrier.col_fx_rec ) )
			carrier.col_fx_rec.fx = level.col_fx_pwup_on;
	}

	picker = undefined;
	deadline = getTime() + 20000;
	while ( !level.gameEnded && level.zarena_wave_active && level.zarena_current_wave == wave &&
	        isDefined( carrier ) && getTime() < deadline )
	{
		foreach ( p in getPlayers() )
		{
			if ( !isDefined( p ) || !isAlive( p ) || p.sessionstate != "playing" )
				continue;
			if ( coliseum_is_in_laststand( p ) )
				continue;
			if ( distanceSquared( p.origin + ( 0, 0, 24 ), drop_pos ) <= 78 * 78 )
			{
				picker = p;
				break;
			}
		}
		if ( isDefined( picker ) )
			break;
		wait( 0.15 );
	}

	coliseum_release_fx_carrier( carrier );
	if ( level.col_pwup_active > 0 )
		level.col_pwup_active--;

	if ( !isDefined( picker ) || level.gameEnded )
		return;

	coliseum_apply_powerup( picker, kind, drop_pos );
}

coliseum_apply_powerup( picker, kind, pos )
{
	if ( isDefined( level.col_fx_pwup_grab ) && level.col_fx_pwup_grab > 0 )
		playFx( level.col_fx_pwup_grab, pos );
	if ( isDefined( level.col_fx_pwup_wave ) && level.col_fx_pwup_wave > 0 )
		playFx( level.col_fx_pwup_wave, pos );

	if ( soundExists( "zmb_powerup_grabbed" ) )
		picker playLocalSound( "zmb_powerup_grabbed" );
	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) && p != picker && soundExists( "zmb_powerup_grabbed_3p" ) )
			p playLocalSound( "zmb_powerup_grabbed_3p" );
	}

	if ( kind == 0 )
	{
		level.col_pwup_2x_until = getTime() + 30000;
		if ( isDefined( level.col_fx_pwup_2x ) && level.col_fx_pwup_2x > 0 )
			playFx( level.col_fx_pwup_2x, pos + ( 0, 0, 20 ) );
		foreach ( p in getPlayers() )
		{
			if ( isDefined( p ) )
				p iPrintLnBold( "战场增益：30 秒双倍积分激活！" );
		}
	}
	else if ( kind == 1 )
	{
		level.col_pwup_instakill_until = getTime() + 20000;
		foreach ( p in getPlayers() )
		{
			if ( isDefined( p ) )
				p iPrintLnBold( "战场增益：20 秒一击必杀（普通与精英丧尸）！" );
		}
	}
	else if ( kind == 2 )
	{
		maps\mp\gametypes\_zarena_coliseum_progression::refill_all_players_ammo();
		foreach ( p in getPlayers() )
		{
			if ( isDefined( p ) )
				p iPrintLnBold( "战场增益：全队弹药补满！" );
		}
	}
	else
	{
		foreach ( p in getPlayers() )
		{
			if ( isDefined( p ) )
			{
				p maps\mp\gametypes\_zarena_coliseum_progression::reset_ultimate_cooldown();
				p iPrintLnBold( "战场增益：全队终极技能瞬间充能就绪！" );
			}
		}
	}
	codolprintln( "CoDOL zarena coliseum powerup: kind=" + kind + " picker=" + picker getEntityNumber() );
}

coliseum_cull_enemies()
{
	level.zarena_boss = undefined;
	level.zarena_boss_alive = false;
	maps\mp\gametypes\_zarena_coliseum_boss::park_all_firebomb_spheres();
	if ( isDefined( level.zarena_enemies ) )
	{
		for ( i = 0; i < level.zarena_enemies.size; i++ )
		{
			ai = level.zarena_enemies[ i ];
			if ( isDefined( ai ) )
			{
				if ( isDefined( ai.col_death_rec ) )
					ai.col_death_rec.retired = true;
				ai.zarena_culled = true;
				ai.zarena_death_counted = true;
				ai notify( "col_retired" );
				maps\mp\gametypes\_zarena_coliseum_specials::cleanup_visual_props( ai );
				ai delete();
			}
		}
	}
	level.zarena_enemies = [];
	level.zarena_alive = 0;
	level.col_pwup_active = 0;
	coliseum_cleanup_fx_carriers( -1 );
	coliseum_sweep_corpses();
}

coliseum_finish_match( win, reason )
{
	if ( level.gameEnded )
		return;
	level.gameEnded = true;
	level.zarena_wave_active = false;
	level.zarena_target_total = 0;
	level.zarena_killed = 0;
	level notify( "coliseum_wave_ended" );

	maps\mp\gametypes\_zarena_coliseum_spectacle::release_all_camera_locks();
	maps\mp\gametypes\_zarena_coliseum_hazards::stop_wave_hazards();
	maps\mp\gametypes\_zarena_coliseum_hazards::stop_wave_transform();
	maps\mp\gametypes\_zarena_coliseum_progression::close_all_skill_menus();
	maps\mp\gametypes\_zarena_coliseum_progression::set_gambler_enabled( false );
	coliseum_reset_vision( 0.4 );
	coliseum_set_dvar( "3448", 0 );
	coliseum_set_dvar( "3449", 0 );
	coliseum_cull_enemies();

	if ( win )
		setWinningTeam( "allies" );
	else
		setWinningTeam( "axis" );
	SetDvar( "scr_gameended", 1 );
	if ( win )
		codol_recordFinalOutcome( "allies" );
	else
		codol_recordFinalOutcome( "axis" );

	level notify( "zarena_end_game" );
	codolprintln( "CoDOL zarena coliseum result: " + reason );

	sendClientMatchData();
	foreach ( player in getPlayers() )
	{
		if ( isDefined( player ) )
		{
			player coliseum_cleanup_damage_popups();
			player maps\mp\gametypes\_zarena_coliseum_progression::cleanup_ultimate_hud();
			player maps\mp\gametypes\_zarena_coliseum_revive::close_revive_panel();
			player coliseum_prepare_intermission();
		}
	}
	if ( win )
		wait( 4 );
	else
		wait( 1 );
	deadline = getTime() + 15000;
	while ( !codolMatchResultReady() && getTime() < deadline )
		wait( 0.05 );
	codolprintln( "CoDOL zarena coliseum result: exit time " + getTime() + " ready " + codolMatchResultReady() );
	exitLevel( false );
}

coliseum_prepare_intermission()
{
	self closeMenu();
	self closeInGameMenu();
	self notify( "laststand_over" );
	self cameraUnlink();
	self unlink();
	self.forcespectatorclient = -1;
	self.killcamentity = -1;
	self.archivetime = 0;
	self.psoffsettime = 0;
	self.sessionstate = "intermission";
	origin = ( 0, -450, 520 );
	focus = ( 0, 0, 268 );
	self spawn( origin, vectorToAngles( focus - origin ) );
	self freezeControls( true );
}
