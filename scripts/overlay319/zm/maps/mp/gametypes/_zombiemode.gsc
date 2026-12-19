// zm core: tuning, callbacks, spawn, and THE ROUND LOOP.
//
// The zm counterpart of the multiplayer _gamelogic/_playerlogic/_damage trio.
// Behaviour reference is T5's maps\_zombiemode*.gsc
// (D:\CoD\COD-GSC-Source\T5-STEAM-GSC\maps, 68 files); this file mirrors its
// data access exactly -- set_zombie_var()/get_zombie_var() read
// mp/zombiemode.csv by row name -- and reimplements only the part T5 gets from
// its own engine.
//
// T5 has no zm.gsc-style gametype file at all: _callbackglobal::Callback_Start-
// GameType is empty and the mode is entered from the level script calling
// maps\_zombiemode::main().  CoDOL's engine demands a gametype script
// (GScr_LoadGameTypeScript, src/scr_vm_main.c), so the entry point here is the
// gametype's, and the level script only carries per-map data.
//
// NOTHING IN THIS SCRIPT SET MAY NAME A MULTIPLAYER MODULE.  A `file::function`
// reference is a compile-time dependency: naming maps\mp\_load or
// maps\mp\gametypes\_gamelogic would compile the multiplayer chain and precache
// multiplayer assets against zm zones, which is the whole problem this script
// set exists to remove.  The only #include here is the zm-local utility
// module, whose compile closure is the zm tree and nothing else.
//
// ROUND LOOP PROVENANCE, by T5 function in maps\_zombiemode.gsc:
//   init_levelvars   :649   -- every level.zombie_vars row below.
//   round_start      :3457  -- the grace delay, the round-1 grenade grant,
//                              begin_spawning, and the three overridable
//                              function pointers.
//   round_pause      :3414  -- the countdown before round 1.
//   round_think      :3899  -- THE LOOP: rebuild cap, round start notify,
//                              spawn, wait, end-of-round notify, the
//                              spawn-delay decay, the move-speed ramp and
//                              round_number++.
//   round_wait       :4130
//   award_grenades_for_survivors :3986
//   end_game         :5064
//   onPlayerSpawned  :1598
//   player_damage_override :4544  -- the lethal-hit-becomes-a-down rule.
//
// The build164 round-start cue and rescue notice live in _roundfeedback.
// NOT TAKEN from round_think, and why: T5 change_zombie_music,
// powerup_round_start (the power-up drop system is a
// module of its own; the kis_*_zm pickups exist as weapons but nothing drops
// them yet), UploadStats / bbPrint / update_leaderboards (no stats backend),
// crawler_round_tracker and the dog rounds (both animation-first).
//
// Build164 common_mp's zombiemodescores menu draws MPUI_ROUND_XY from
// ui_hud_round and ui_hud_round_goal. Its ordinary round label is visible only
// with a positive goal and both special/final round flags cleared. Reuse this
// widget instead of T5's unavailable hud_chalk_1..5 materials.


#include maps\mp\gametypes\_zombiemode_utility;

#using_animtree ("generic_human");

// --------------------------------------------------------------------------
// Gametype init.  Runs from zm.gsc::main(), i.e. at gametype-script load,
// before the level script and before CodeCallback_StartGameType.  Data only:
// no entity may be touched here.
// --------------------------------------------------------------------------

init()
{
	// common_scripts\utility::isSP() infers singleplayer from the map name
	// (!string_starts_with(mapname, "mp_")) because IW4 shipped no multiplayer
	// map that was not mp_*.  zm_* maps are not mp_*.  A dedicated match
	// server is never singleplayer whatever the map is called.
	level.isSP = false;

	// mp_playlists.ff's playlists_allmaps.info has no `teambased` line for zm
	// and mp/gametypescptable.csv places zm in its non-team half.
	level.teamBased = false;
	level.gametype = "zm";
	level.players = [];
	zm319_set_map_center();

	level.zombie_vars = [];
	level.flag = [];

	init_levelvars();
	init_anims();
	init_hints();
}

// --------------------------------------------------------------------------
// T5 _zombiemode.gsc:530 precache_zombie_hints, retargeted at CoDOL's keys.
//
// MEASURED, docs/zone_assets/ALL_localize.txt: CoDOL ships the T5 ZOMBIE_*
// localize set verbatim -- every key below is present in
// localized_code_post_gfx_mp (always mounted) AND again in the zm_prototype_sh
// and zm_zombie_training map zones.  The one T5 key that is NOT shipped is
// &"ZOMBIE_UNDEFINED", T5's fallback, so get_zombie_hint() returns undefined
// instead and each caller names a shipped generic as its fallback ref.
//
// The cost-suffixed keys already contain their own cost, which is why T5
// builds the ref at runtime as "default_buy_door_" + cost rather than passing
// the number as a format argument.  CoDOL additionally ships the _2500 door
// and area steps that T5 never registered; they are registered here.
//
// This must run before any wait: precacheString shares the precache window
// with precacheItem ("precacheItem must be called before any wait statements
// in the gametype or level script"), and init() is called from the level
// script's first frame.
// --------------------------------------------------------------------------

init_hints()
{
	level.zombie_hints = [];

	// Generic forms, used as the fallback when a map's cost has no shipped
	// cost-suffixed key of its own.
	add_zombie_hint( "generic_open_door",    &"ZOMBIE_OPEN_DOOR" );
	add_zombie_hint( "generic_clear_debris", &"ZOMBIE_CLEAR_DEBRIS" );
	add_zombie_hint( "generic_buy_weapon",   &"ZOMBIE_BUY_WEAPON" );

	// Barrier rebuild.  T5 :552-557.
	add_zombie_hint( "default_reward_barrier_piece",    &"ZOMBIE_BUTTON_REWARD_BARRIER" );
	add_zombie_hint( "default_reward_barrier_piece_10", &"ZOMBIE_BUTTON_REWARD_BARRIER_10" );
	add_zombie_hint( "default_reward_barrier_piece_20", &"ZOMBIE_BUTTON_REWARD_BARRIER_20" );
	add_zombie_hint( "default_reward_barrier_piece_30", &"ZOMBIE_BUTTON_REWARD_BARRIER_30" );
	add_zombie_hint( "default_reward_barrier_piece_40", &"ZOMBIE_BUTTON_REWARD_BARRIER_40" );
	add_zombie_hint( "default_reward_barrier_piece_50", &"ZOMBIE_BUTTON_REWARD_BARRIER_50" );

	// Barrier buy-back.  T5 :546-549.
	add_zombie_hint( "default_buy_barrier_piece_10", &"ZOMBIE_BUTTON_BUY_BACK_BARRIER_10" );
	add_zombie_hint( "default_buy_barrier_piece_20", &"ZOMBIE_BUTTON_BUY_BACK_BARRIER_20" );
	add_zombie_hint( "default_buy_barrier_piece_50", &"ZOMBIE_BUTTON_BUY_BACK_BARRIER_50" );
	add_zombie_hint( "default_buy_barrier_piece_100", &"ZOMBIE_BUTTON_BUY_BACK_BARRIER_100" );

	// Debris.  T5 :560-569.
	add_zombie_hint( "default_buy_debris_100", &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_100" );
	add_zombie_hint( "default_buy_debris_200", &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_200" );
	add_zombie_hint( "default_buy_debris_250", &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_250" );
	add_zombie_hint( "default_buy_debris_500", &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_500" );
	add_zombie_hint( "default_buy_debris_750", &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_750" );
	add_zombie_hint( "default_buy_debris_1000", &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_1000" );
	add_zombie_hint( "default_buy_debris_1250", &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_1250" );
	add_zombie_hint( "default_buy_debris_1500", &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_1500" );
	add_zombie_hint( "default_buy_debris_1750", &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_1750" );
	add_zombie_hint( "default_buy_debris_2000", &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_2000" );

	// Doors.  T5 :572-581, plus CoDOL's _2500.
	add_zombie_hint( "default_buy_door_100", &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_100" );
	add_zombie_hint( "default_buy_door_200", &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_200" );
	add_zombie_hint( "default_buy_door_250", &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_250" );
	add_zombie_hint( "default_buy_door_500", &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_500" );
	add_zombie_hint( "default_buy_door_750", &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_750" );
	add_zombie_hint( "default_buy_door_1000", &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_1000" );
	add_zombie_hint( "default_buy_door_1250", &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_1250" );
	add_zombie_hint( "default_buy_door_1500", &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_1500" );
	add_zombie_hint( "default_buy_door_1750", &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_1750" );
	add_zombie_hint( "default_buy_door_2000", &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_2000" );
	add_zombie_hint( "default_buy_door_2500", &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_2500" );

	// Areas.  T5 :584-593, plus CoDOL's _2500.
	add_zombie_hint( "default_buy_area_100", &"ZOMBIE_BUTTON_BUY_OPEN_AREA_100" );
	add_zombie_hint( "default_buy_area_200", &"ZOMBIE_BUTTON_BUY_OPEN_AREA_200" );
	add_zombie_hint( "default_buy_area_250", &"ZOMBIE_BUTTON_BUY_OPEN_AREA_250" );
	add_zombie_hint( "default_buy_area_500", &"ZOMBIE_BUTTON_BUY_OPEN_AREA_500" );
	add_zombie_hint( "default_buy_area_750", &"ZOMBIE_BUTTON_BUY_OPEN_AREA_750" );
	add_zombie_hint( "default_buy_area_1000", &"ZOMBIE_BUTTON_BUY_OPEN_AREA_1000" );
	add_zombie_hint( "default_buy_area_1250", &"ZOMBIE_BUTTON_BUY_OPEN_AREA_1250" );
	add_zombie_hint( "default_buy_area_1500", &"ZOMBIE_BUTTON_BUY_OPEN_AREA_1500" );
	add_zombie_hint( "default_buy_area_1750", &"ZOMBIE_BUTTON_BUY_OPEN_AREA_1750" );
	add_zombie_hint( "default_buy_area_2000", &"ZOMBIE_BUTTON_BUY_OPEN_AREA_2000" );
	add_zombie_hint( "default_buy_area_2500", &"ZOMBIE_BUTTON_BUY_OPEN_AREA_2500" );

	// The mystery box.  T5 :543 registers only the 950 step; CoDOL ships four.
	add_zombie_hint( "default_treasure_chest_650", &"ZOMBIE_RANDOM_WEAPON_650" );
	add_zombie_hint( "default_treasure_chest_750", &"ZOMBIE_RANDOM_WEAPON_750" );
	add_zombie_hint( "default_treasure_chest_850", &"ZOMBIE_RANDOM_WEAPON_850" );
	add_zombie_hint( "default_treasure_chest_950", &"ZOMBIE_RANDOM_WEAPON_950" );
	// treasure_chest_cost() returns 10 while a fire sale is up.
	add_zombie_hint( "default_treasure_chest_10",  &"ZOMBIE_FIRE_SALE_COST" );

	// Strings the zm tree hands straight to setHintString rather than through
	// the ref table.  MEASURED (src/asmsource/_g_scr_main_mp.asm, the
	// GScr_SetHintString body): the builtin calls Scr_GetNumParam and passes
	// numParam-1 to Scr_ConstructMessageString, so &&1 format arguments ARE
	// supported and the cost can be an argument for these.
	precacheString( &"ZOMBIE_NEED_POWER" );
	precacheString( &"ZOMBIE_ELECTRIC_SWITCH" );
	precacheString( &"ZOMBIE_PERK_PACKAPUNCH" );
	precacheString( &"ZOMBIE_GET_UPGRADED" );
	precacheString( &"ZOMBIE_WEAPONCOSTAMMO" );
	precacheString( &"ZOMBIE_WEAPONCOSTAMMO_UPGRADE" );
	precacheString( &"ZOMBIE_PERK_JUGGERNAUT" );
	precacheString( &"ZOMBIE_PERK_QUICKREVIVE" );
	precacheString( &"ZOMBIE_PERK_FASTRELOAD" );
	precacheString( &"ZOMBIE_PERK_DOUBLETAP" );
	precacheString( &"ZOMBIE_PERK_JUGGERNAUT_EXP" );
	precacheString( &"ZOMBIE_PERK_QUICKREVIVE_EXP" );
	precacheString( &"ZOMBIE_PERK_FASTRELOAD_EXP" );
	precacheString( &"ZOMBIE_PERK_DOUBLETAP_EXP" );
	precacheString( &"ZOMBIE_PERK_PACKAPUNCH_EXP" );

	// The downed-teammate prompt is CoDOL's own, not a T5 key: the shipped mp
	// tree uses it for exactly this (MEASURED,
	// bin/home/codol_rawfiles/maps/mp/gametypes/_damage.gsc:1875 and :1905,
	// the dieHardMode revive entity).  Per the C1-is-source-of-truth mandate
	// the in-repo working idiom wins over T5's zombies-specific key.
	precacheString( &"PLATFORM_REVIVE" );

	maps\mp\gametypes\_zombiemode_perks::precache_perk_bottles();
}

// T5 _zombiemode.gsc:649 init_levelvars.  The comment T5 puts above its table
// applies unchanged: "These values are in mp/zombiemode.csv and will override
// whatever you put in as a value below.  However, if they don't exist in the
// file, then the values below will be used."
//
// mp/zombiemode.csv ships in common_gametype_zm.ff, 5 columns x 106 rows,
// NAME | EASY | MEDIUM | HARD | VETERAN; T5 reads difficulty+1, difficulty 1,
// which is the same cell tableLookup(table, 0, name, 1) returns here.
init_levelvars()
{
	level.is_zombie_level = true;
	level.first_round = true;
	level.round_number = 1;
	level.round_start_time = 0;
	level.intermission = false;
	level.zombie_total = 0;
	level.total_zombies_killed = 0;
	level.hudelem_count = 0;
	level.zombie_move_speed = 1;
	level.enemy_spawns = [];
	level.zombies = [];
	level.gameEnded = false;

	// Authenticated build164 table: NAME,EASY,MEDIUM,HARD,VETERAN.
	// The lobby difficulty is zero based (playlist ordinary=0, hero=2).
	level.zm_difficulty = getDvarInt( "g_difficulty" );
	column = maps\mp\gametypes\_zombiemode_rules::difficulty_column( level.zm_difficulty );
	if ( column == 0 )
	{
		codolprintln( "CoDOL zm: invalid g_difficulty; refusing round startup" );
		level.zm_invalid_difficulty = true;
		column = 1;
	}
	level.zm_difficulty_column = column;
	level.zm_expected_players = 1;
	if ( getDvar( "scr_zm_expected_players" ) != "" )
		level.zm_expected_players = getDvarInt( "scr_zm_expected_players" );
	maps\mp\gametypes\_zombiemode_rules::init_rule_profile();
	level.zm_round_spawner_ready = false;
	level.zm_round_spawner_finished = false;
	level.zm_clear_enemies_func = maps\mp\gametypes\_zombiemode_spawner::clear_zombies;
	maps\mp\gametypes\_zombiemode_endgame::init();

	// AI
	health_table = zombie_health_table();
	set_zombie_var( "zombie_health_increase",            100,  false, column, health_table );
	set_zombie_var( "zombie_health_increase_multiplier", 0.1,  true,  column, health_table );
	set_zombie_var( "zombie_health_start",               150,  false, column, health_table );
	set_zombie_var( "zombie_spawn_delay",                2.0,  true,  column );
	set_zombie_var( "zombie_new_runner_interval",        10,   false, column );
	set_zombie_var( "zombie_move_speed_multiplier",      8,    false, column );
	set_zombie_var( "zombie_max_ai",                     24,   false, column );
	set_zombie_var( "zombie_ai_per_player",              6,    false, column );
	set_zombie_var( "below_world_check",                 -1000 );

	// Round
	set_zombie_var( "zombie_use_failsafe",               1 );
	set_zombie_var( "zombie_between_round_time",         10 );
	set_zombie_var( "zombie_intermission_time",           1 );
	set_zombie_var( "game_start_delay",                  0,    false, column );

	// Life and death
	set_zombie_var( "penalty_no_revive",                 0.10, true,  column );
	set_zombie_var( "penalty_died",                      0.0,  true,  column );
	set_zombie_var( "penalty_downed",                    0.05, true,  column );
	set_zombie_var( "starting_lives",                    1,    false, column );

	// Scoring
	set_zombie_var( "zombie_point_scalar",               1 );
	set_zombie_var( "zombie_score_start_1p",             500,  false, column );
	set_zombie_var( "zombie_score_kill_4player",         50 );
	set_zombie_var( "zombie_score_kill_3player",         50 );
	set_zombie_var( "zombie_score_kill_2player",         50 );
	set_zombie_var( "zombie_score_kill_1player",         50 );
	set_zombie_var( "zombie_score_damage_normal",        10 );
	set_zombie_var( "zombie_score_damage_light",         10 );
	set_zombie_var( "zombie_score_bonus_melee",          80 );
	set_zombie_var( "zombie_score_bonus_head",           50 );
	set_zombie_var( "zombie_score_bonus_neck",           20 );
	set_zombie_var( "zombie_score_bonus_torso",          10 );
	set_zombie_var( "zombie_score_bonus_burn",           10 );
	set_zombie_var( "zombie_powerup_insta_kill_on",      0 );

	// Player
	set_zombie_var( "player_starting_health",            100 );
	set_zombie_var( "player_health_regen_delay",          5000 );
	// C1's energy HUD (46659E-4665EC) divides by int(battery_multiplier*1000).
	// Map-specific zombiemode tables supply this difficulty-dependent scalar;
	// the common table has empty cells. 1 retains the HUD's ordinary 1000-unit
	// scale if the optional cell is absent. Keep truncation from producing 0.
	set_zombie_var( "battery_multiplier",                1,    true, column );
	level.zm_battery_table = "mp/zombiemode.csv";
	battery_map = getDvar( "mapname" );
	if ( battery_map == "zm_asylum_sh" )
		level.zm_battery_table = "mp/zombiemode_asylum.csv";
	else if ( battery_map == "zm_sumpf_sh" )
		level.zm_battery_table = "mp/zombiemode_sumpf.csv";
	else if ( battery_map == "zm_factory_sh" )
		level.zm_battery_table = "mp/zombiemode_factory.csv";
	battery_value = tableLookup( level.zm_battery_table, 0, "battery_multiplier", column );
	if ( battery_value != "" )
		level.zombie_vars[ "battery_multiplier" ] = float( battery_value );
	if ( level.zombie_vars[ "battery_multiplier" ] < 0.001 )
		level.zombie_vars[ "battery_multiplier" ] = 1;

	flag_init( "all_players_connected" );
	flag_init( "begin_spawning" );
	flag_init( "end_round_wait" );
	flag_init( "power_on" );
}

// --------------------------------------------------------------------------
// Level-script entry point.
//
// GScr_LoadScripts asks for exactly one module, maps/mp/<mapname>, for every
// asset category (src/scr_vm_main.c).  All three zm maps therefore need a file
// under zm/maps/mp/, and each of them calls this.
//
// The VISION NAME is passed in rather than taken from getDvar( "mapname" )
// because the three zm zones disagree.  MEASURED from the shipped fastfiles:
//
//   zm_prototype_sh.ff    sun/zm_prototype_sh.sun    vision/zm_prototype_sh.vision
//   zm_asylum_sh.ff       sun/zm_asylum_sh.sun       vision/zm_asylum_sh.vision
//   zm_zombie_training.ff (neither)
// --------------------------------------------------------------------------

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

// The mode's weapon set is named in mp/zombiemode.csv, and CoDOL publishes zm
// weapon configstrings natively before any script runs
// (CODOL_InitializeServerWeaponConfigstrings, src/sv_main.c).
//
// precacheItem() is the probe rather than a guess: it is a silent no-op for a
// weapon that is in no mounted zone (codol_script_precache.c:24-27), and it is
// what registers the definition, so getWeaponIndexFromName() only answers
// non-zero afterwards for a name the zm zones really carry.
// codoMP_319 COPY (scripts/overlay319/zm): start weapon, lethal grenade and
// mine names go through _zombiemode_weapons::zm319_weapon into 3.19 guns; the
// rest of this file matches the 1.1.1.13 original in codol_rawfiles/zm.
resolveStartWeapon()
{
	candidates = [];
	candidates[ 0 ] = tableLookup( zombie_table(), 0, "zombie_starting_weapon", 1 );
	// codoMP_319: the classic M1911 start, as 3.19's M9 (zm319_weapon)
	candidates[ 1 ] = "m1911_zm";
	candidates[ 2 ] = "coltanaconda_zm";
	// Build164's bare pistol has only tag_origin models. Its actual default
	// parts must be composed and published before a player can see the gun.
	name = codol_getDefaultWeapon( "usp_mp" );
	if ( isDefined( name ) && name != "none" && name != "usp_mp" )
	{
		precacheItem( name );
		codolprintln( "CoDOL zm: starting weapon " + name );
		return name;
	}

	for ( i = 0; i < candidates.size; i++ )
	{
		name = candidates[ i ];
		if ( !isDefined( name ) || name == "" )
			continue;
		name = maps\mp\gametypes\_zombiemode_weapons::zm319_weapon( name );
		if ( !codol_isWeaponMounted( name ) )
			continue;

		if ( codol_isWeaponMounted( name ) )
		{
			precacheItem( name );
			codolprintln( "CoDOL zm: starting weapon " + name );
			return name;
		}
	}

	codolprintln( "CoDOL zm: no starting weapon is present in the mounted zm zones" );
	return undefined;
}

// T5 round_start :3486 gives every player a lethal grenade at round 1 and
// award_grenades_for_survivors :3986 tops it up every round.  MEASURED
// (docs/zone_assets/ALL_weapon.txt): frag_grenade_zm and semtex_grenade_zm
// both ship in common_gametype_zm.
resolveLethalGrenade()
{
	candidates = [];
	candidates[ 0 ] = "frag_grenade_zm";
	candidates[ 1 ] = "semtex_grenade_zm";
	candidates[ 2 ] = "frag_grenade_mp";

	for ( i = 0; i < candidates.size; i++ )
	{
		// codoMP_319: 3.19 grenade names (zm319_weapon)
		candidates[ i ] = maps\mp\gametypes\_zombiemode_weapons::zm319_weapon( candidates[ i ] );
		if ( codol_isWeaponMounted( candidates[ i ] ) )
		{
			precacheItem( candidates[ i ] );
			return candidates[ i ];
		}
	}

	return undefined;
}

// --------------------------------------------------------------------------
// Callbacks
// --------------------------------------------------------------------------

Callback_StartGameType()
{
	// Stage reporting for the zm gameplay chain.  codolprintln, not println:
	// println is a DEVELOPER builtin and production runs developer 0, so every
	// println in this tree is compiled out and the chain was invisible in the
	// log for weeks.  See docs/CODOL_ZOMBIE_SPAWN_20260921.md.
	codolprintln( "CoDOL zm: Callback_StartGameType entered on " + getDvar( "mapname" ) );

	level.isSP = false;

	if ( !isDefined( level.players ) )
		level.players = [];

	level.gameEnded = false;
	level.inGracePeriod = false;
	maps\mp\gametypes\_zombiemode_damagefeedback::init();
	maps\mp\gametypes\_zombiemode_roundfeedback::init();
	maps\mp\gametypes\_zombiemode_intro::init();
	maps\mp\gametypes\_zombiemode_loadoutperks::init();
	precacheMenu( "changeclass_marines" );
	precacheMenu( "changeclass" );

	// Resolved here rather than in init() because Callback_StartGameType is the
	// precache window this server is demonstrably in: it is where the
	// multiplayer chain's maps\mp\gametypes\_class::init() precaches every
	// loadout weapon today.
	level.zombie_start_weapon = resolveStartWeapon();
	level.zombie_lethal_grenade = resolveLethalGrenade();

	// Equipment test hooks (idle unless scr_codol_equiptest is set).
	maps\mp\gametypes\_codol_equiptest::init();

	// Player-damage rule test verbs (idle unless developer and
	// scr_codol_fftest is set).
	maps\mp\gametypes\_zombiemode_fftest::init();

	// Each Cyborg's pistol/lethal/special/trap (mp/cyborgclasstable.csv) and
	// the grenade_fire registry the item modules below hook into.  Before
	// them, so their register_equipment calls find the registry.
	maps\mp\gametypes\_zombiemode_equipment::init();
	maps\mp\gametypes\_zombiemode_smoke::init();
	maps\mp\gametypes\_zombiemode_tactical::init();
	// The four placeable traps (equipment slot): register with the registry
	// above and precache their models and FX in this window.
	maps\mp\gametypes\_zombiemode_traps_placeable::init();

	// C1-original zombies items (docs/CODOL_ZM_EQUIPMENT_EVIDENCE_20260924.md):
	// the money grenade's kill bonus, the rescue throwing knife and the random
	// teleporter.  After the registry, which their register_equipment calls use.
	maps\mp\gametypes\_zombiemode_weap_money_ball::init();
	maps\mp\gametypes\_zombiemode_weap_revive_knife::init();
	maps\mp\gametypes\_zombiemode_weap_teleporter::init();

	// Each character's two perk pops: C1's survival-streak rewards.  After
	// the equipment module, which reads the roster that names them.
	maps\mp\gametypes\_zombiemode_perkpops::init();

	// Points of interest, and the specials that lure with them (zm2's cymbal
	// monkey, zm3's black hole bomb).  After the registry they hook into.
	maps\mp\gametypes\_zombiemode_poi::init();
	maps\mp\gametypes\_zombiemode_weap_cymbal_monkey::init();
	maps\mp\gametypes\_zombiemode_weap_black_hole_bomb::init();

	// Subsystem order matters: last stand first because it reads
	// level.zombie_start_weapon, then the weapon table, then anything that
	// spawns triggers, then the spawner, then the loop.
	maps\mp\gametypes\_zombiemode_movement::init();
	maps\mp\gametypes\_zombiemode_laststand::init();
	maps\mp\gametypes\_zombiemode_weapons::init();
	maps\mp\gametypes\_zombiemode_weap_thundergun::init();
	maps\mp\gametypes\_zombiemode_blockers::init();
	maps\mp\gametypes\_zombiemode_factory_teleport::init();
	maps\mp\gametypes\_zombiemode_perks::init();
	maps\mp\gametypes\_zombiemode_map_traps::init();
	maps\mp\gametypes\_zombiemode_intel::init();
	// Power LAST of the trigger modules: it fans "<perk>_power_on" out by
	// notify, and on a map with no use_elec_switch it sets the flag
	// immediately, so every machine has to be waiting before it runs.
	maps\mp\gametypes\_zombiemode_power::init();
	maps\mp\gametypes\_zombiemode_spawner::init();
	// Power-ups LAST: get_valid_powerup asks the blockers module whether any
	// barrier is damaged and the perks module which machines this map has,
	// so both have to have run.
	maps\mp\gametypes\_zombiemode_powerups::init();

	// Challenge progress, experience and the games log: listens for the
	// notifies the subsystems above send.  Before the first player begins.
	maps\mp\gametypes\_zombiemode_challenges::init();
	maps\mp\gametypes\_zombiemode_extraction::init();

	level thread zm319_entity_report();
	codolprintln( "CoDOL zm: subsystems initialised; starting the round loop" );

	level thread end_game_watcher();
	level thread start_round_loop();

	level notify( "prematch_over" );
}

Callback_CodeEndGame()
{
	maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "engine_end_game" );
}

Callback_PlayerConnect()
{
	// self.statusicon is deliberately only ever cleared, never named.  The
	// setter resolves the string against the precached status-icon
	// configstrings and Scr_Errors -- fatally -- on a name that was not
	// precached (GScr_GetStatusIconIndex, src/g_scr_main_mp.cpp:165-183), and
	// the precaching is done by the multiplayer chain this script set exists
	// not to load.  The empty string is the documented zero index.
	self.statusicon = "";
	self waittill( "begin" );
	// The client is now connected, but spawn has not published its first HUD
	// snapshot. Earlier commands can be lost during native connection setup;
	// sending from a later HUD thread instead races the first energy-bar draw.
	self setClientDvar( "battery_multiplier", "" + level.zombie_vars[ "battery_multiplier" ] );
	if ( level.gameEnded || is_true( self.zm_escaped ) )
		return;
	self setClientDvar( "ui_opensummary", 0 );
	self setClientDvar( "ui_eog_show", 0 );
	self setClientDvar( "ui_match_complete", 0 );
	self updateRoundHud();

	self.connected = true;
	level.players[ level.players.size ] = self;

	self.score = level.zombie_vars[ "zombie_score_start_1p" ];
	self.score_total = self.score;
	self.zombieenergy = 0;
	// V02: one completed battery plus an empty progress bar at first entry.
	// Respawn/revive and the unverified capacity/charge formula stay unchanged.
	if ( isDefined( level.zm_rule_profile ) )
		self.zombieenergy = level.zm_rule_profile.starting_batteries *
			int( 1000 * level.zombie_vars[ "battery_multiplier" ] );
	self.old_score = self.score;
	self.deaths = 0;
	self.kills = 0;
	self.downs = 0;
	self.revives = 0;
	self.num_perks = 0;
	self.laststand = false;
	self.is_drinking = false;
	self.zm_bled_out = false;
	self.rebuild_barrier_reward = 0;
	self.zm_spawn_ready = false;
	self.zm_escaped = false;

	if ( !isDefined( self.pers ) )
		self.pers = [];
	// The difficulty table counts the life currently being played.  The
	// last-stand code stores only spare lives; otherwise a solo player gets
	// a free self-revive without buying Quick Revive.
	self.pers[ "lives" ] = level.zombie_vars[ "starting_lives" ] - 1;
	if ( self.pers[ "lives" ] < 0 )
		self.pers[ "lives" ] = 0;

	self maps\mp\gametypes\_zombiemode_damagefeedback::init_player();
	self thread battery_energy_sync();
	if ( codol_weaponRecipeVersion() == 2 && !self.isbot )
		self maps\mp\gametypes\_zombiemode_backpack::init_player();
	level notify( "connected", self );

	self maps\mp\gametypes\_zombiemode_join::on_connect();
	if ( self.zm_pending_join )
		self thread maps\mp\gametypes\_zombiemode_join::wait_to_spawn();
	else
		self thread spawnPlayer();
}

battery_energy_sync()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	for ( ;; )
	{
		energy = 0;
		if ( isDefined( self.zombieenergy ) )
			energy = int( self.zombieenergy );
		if ( !isDefined( self.zm_battery_sent ) || self.zm_battery_sent != energy )
		{
			self.zm_battery_sent = energy;
			self setBatteryEnergy( energy );
		}
		deaths = 0;
		if ( isDefined( self.deaths ) )
			deaths = int( self.deaths );
		downs = 0;
		if ( isDefined( self.downs ) )
			downs = int( self.downs );
		revives = 0;
		if ( isDefined( self.revives ) )
			revives = int( self.revives );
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

Callback_PlayerDisconnect()
{
	self maps\mp\gametypes\_zombiemode_join::remember();
	players = [];
	for ( i = 0; i < level.players.size; i++ )
	{
		if ( level.players[ i ] == self )
			continue;
		players[ players.size ] = level.players[ i ];
	}
	level.players = players;
	self.connected = false;
	self.zm_spawn_ready = false;

	if ( isDefined( self.revivetrigger ) )
	{
		self.revivetrigger delete();
		self.revivetrigger = undefined;
	}
	if ( !level.gameEnded )
	{
		if ( maps\mp\gametypes\_zombiemode_join::participant_count() == 0 )
			level thread maps\mp\gametypes\_zombiemode_join::empty_grace();
		else
			level thread all_dead_check();
	}
}

// T5 _zombiemode.gsc:4544 player_damage_override.  The zombies rule is that a
// lethal hit puts the player DOWN, not dead, for as long as anyone else is up.
Callback_PlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( level.gameEnded || is_true( self.zm_escaped ) || is_true( self.zm_pending_join ) )
		return;

	// Use the deadline, not the HUD cleanup tick, to end token protection.
	if ( isDefined( self.zm_token_protect_until ) && getTime() < self.zm_token_protect_until )
		return;

	// Players never hurt each other.  T5 _callbackglobal.gsc:640
	// Callback_PlayerDamage (with no friendly-fire mutator, which CoDOL lacks)
	// drops all damage from another player and, from the player himself,
	// everything but explosive, burn and suicide damage.  Before the perk-pop
	// rules so a teammate's hit cannot trigger them either.
	if ( self player_damage_blocked( eAttacker, sMeansOfDeath ) )
		return;

	// The native EMP splash reaches its owner, but ZM does not run MP's
	// emp_grenaded monitor. Apply the personal jammer through the ZM lifecycle.
	if ( isDefined( eAttacker ) && eAttacker == self && sMeansOfDeath == "MOD_GRENADE_SPLASH" &&
	     ( sWeapon == "emp_grenade_mp" || sWeapon == "emp_grenade_silver_mp" ||
	       sWeapon == "emp_grenade_bluing_mp" ) )
		self maps\mp\gametypes\_zombiemode_roarer_emp::apply_grenade();

	// T5 _zombiemode.gsc:4636: placeable mines harm no player, their owner
	// included.
	if ( is_placeable_mine( sWeapon ) )
		return;

	// User tuning (2026-10-27): ordinary difficulty takes 20% less zombie
	// attack damage, before defensive perks. Keep positive hits at least 1.
	if ( level.zm_difficulty == 0 && iDamage > 0 && isDefined( eAttacker ) && is_true( eAttacker.is_zombie ) )
	{
		iDamage = int( iDamage * 0.8 );
		if ( iDamage < 1 )
			iDamage = 1;
	}

	// Perk-pop damage rules: flak jacket immunity and dive explosion, the
	// electro counter-shock.  Before the test-client guard so the rules also
	// run for invulnerable test clients.
	iDamage = self maps\mp\gametypes\_zombiemode_loadoutperks::damage_override( iDamage, sMeansOfDeath );
	iDamage = self maps\mp\gametypes\_zombiemode_perkpops::player_damage_override( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon );
	if ( iDamage <= 0 )
		return;

	// T5 _zombiemode.gsc:4664: explosive damage to a player is capped at 75
	// while he has more than 75 health (after the flak jacket, above, has
	// had its say).  Only a player's own explosives reach this point.
	if ( is_capped_explosive_mod( sMeansOfDeath ) && self.health > 75 && iDamage > 75 )
		iDamage = 75;

	// Test clients added by _codol_equiptest (scr_codol_equiptest "addbots")
	// stand still next to the equipment under test; nothing else sets this.
	if ( isDefined( self.codolTestInvulnerable ) )
		return;

	// Already down: T5 lets a downed player be finished only by the bleedout,
	// never by another hit.  The native path expresses the same rule as a
	// 500 ms grace window (src/codol/script/codol_script_laststand.c:41-48).
	if ( self maps\mp\gametypes\_zombiemode_laststand::player_is_in_laststand() )
		return;

	if ( isDefined( eAttacker ) && is_true( eAttacker.is_zombie ) )
	{
		if ( isDefined( self.ignoreAttacker ) && self.ignoreAttacker == eAttacker )
			return;
		self.ignoreAttacker = eAttacker;
		self thread remove_ignore_attacker();
	}

	// codoMP_319: CoDOL's zombie-hit-on-player sound (common_gametype_zm).
	if ( isDefined( eAttacker ) && is_true( eAttacker.is_zombie ) )
		self playLocalSound( "zmb_player_hit_melee" );

	self.zmLastDamageTime = getTime();
	self maps\mp\gametypes\_zombiemode_join::restore_inventory();

	// THE LETHAL-HIT VETO USED TO BE HERE, and is deliberately gone.
	//
	// 2026-09-20, docs/CODOL_ZOMBIES_LOOP_20260920.md section 8a: the engine
	// now publishes C1 ability bit 23 for a zm player at spawn, so
	// CODOL_LastStand_CanEnter (src/codol/script/codol_script_laststand.c:100)
	// passes and the ENGINE owns the down -- it gives the correct ps.pm_type 7
	// movement mode, the correct 500 ms damage grace window and the correct
	// wire state, none of which the script approximation could reproduce.  It
	// enters last stand by calling Callback_PlayerLastStand, which already
	// routes to the same player_laststand(), so re-vetoing the hit here would
	// down the player twice: once from this callback and once from the
	// engine.  The already-down guard above stays, because it is the one
	// clause the engine's own grace window does not cover (a second attacker
	// inside the same frame).
	//
	// T5 keeps its player_damage_override (:4544) only because T5's engine
	// has no equivalent gate.  C1 does.  Per the standing mandate, C1 wins.

	self finishPlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

remove_ignore_attacker()
{
	self notify( "new_ignore_attacker" );
	self endon( "new_ignore_attacker" );
	self endon( "disconnect" );
	wait( 0.4 );
	self.ignoreAttacker = undefined;
}

// T5 _callbackglobal.gsc:640.  T5 tests isPlayer( eAttacker ) only; the owner
// of a player's sentry, RC car or trap stands in for it here, so their stray
// hits are held to the same rule.
player_damage_blocked( eAttacker, sMeansOfDeath )
{
	if ( !isDefined( eAttacker ) )
		return false;

	attacker = eAttacker;
	if ( !isPlayer( attacker ) && isDefined( attacker.owner ) && isPlayer( attacker.owner ) )
		attacker = attacker.owner;
	if ( !isPlayer( attacker ) )
		return false;

	if ( attacker != self )
		return true;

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

// T5 _zombiemode_utility.gsc:3595 is_placeable_mine over
// level.zombie_placeable_mine_list (claymore_zm, mine_bouncing_betty); CoDOL's
// betty is bouncingbetty_zm (mp/cyborgclasstable.csv, the zm3 lethal).
is_placeable_mine( sWeapon )
{
	if ( !isDefined( sWeapon ) )
		return false;
	// codoMP_319: the 3.19 mines are bouncingbetty_mp / claymore_mp (zm319_weapon)
	return sWeapon == "bouncingbetty_zm" || sWeapon == "claymore_zm" ||
		sWeapon == "bouncingbetty_mp" || sWeapon == "claymore_mp";
}

// The means of death T5 _zombiemode.gsc:4664 caps (MOD_EXPLOSIVE is not one).
is_capped_explosive_mod( sMeansOfDeath )
{
	switch ( sMeansOfDeath )
	{
	case "MOD_PROJECTILE":
	case "MOD_PROJECTILE_SPLASH":
	case "MOD_GRENADE":
	case "MOD_GRENADE_SPLASH":
		return true;
	}
	return false;
}

Callback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self.sessionstate = "dead";
	self.zm_spawn_ready = false;
	self.deaths++;
	self.laststand = false;

	if ( isDefined( self.revivetrigger ) )
	{
		self.revivetrigger delete();
		self.revivetrigger = undefined;
	}

	// T5 _zombiemode.gsc:1567 checkForAllDead.
	level thread all_dead_check();

	self thread respawnPlayer();
}

all_dead_check()
{
	wait( 0.05 );
	maps\mp\gametypes\_zombiemode_laststand::checkForAllDead();
}

// The engine fires this when it decides a player is eligible for last stand.
// Entry is currently script-side (see the header of
// _zombiemode_laststand.gsc), so this is unreachable today -- but it is wired
// to the SAME function, so publishing C1 ability bit 23 natively would move
// the down into the engine with no script change at all.
Callback_PlayerLastStand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self maps\mp\gametypes\_zombiemode_laststand::player_laststand();
}

// --------------------------------------------------------------------------
// Spawning
// --------------------------------------------------------------------------

respawnPlayer()
{
	self endon( "disconnect" );
	level endon( "end_game" );

	// Keep the cooperative team while the native spectator path follows a
	// living teammate. Disabling freelook makes ClientEndFrame select a target
	// automatically and still permits the client's normal follow-cycle input.
	self spawnDeadSpectator();

	// T5 spectators_respawn() waits for the round boundary; entering spectate
	// must not give the dead player an extra life during the current wave.
	level waittill( "between_round_over" );

	if ( level.gameEnded )
		return;

	self spawnPlayer();
}

spawnDeadSpectator( origin, angles )
{
	self closeMenu();
	self closeInGameMenu();
	self.forcespectatorclient = -1;
	self.killcamentity = -1;
	self.archivetime = 0;
	self.psoffsettime = 0;
	self allowSpectateTeam( "allies", true );
	self allowSpectateTeam( "axis", false );
	self allowSpectateTeam( "none", false );
	self allowSpectateTeam( "freelook", false );
	self.sessionstate = "spectator";
	if ( !isDefined( origin ) )
		origin = self.origin + ( 0, 0, 60 );
	if ( !isDefined( angles ) )
		angles = self getPlayerAngles();
	self SetSpectateDefaults( origin, angles );
	self spawn( origin, angles );
	// ClientSpawn restores health even for a spectator. ZM's isAlive builtin
	// tests entity health only, so keep this waiting player dead for the wipe
	// check, zombie targeting and round rewards. Follow copies only playerState.
	self.health = 0;
}

spawnPlayer()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	if ( level.gameEnded || is_true( self.zm_escaped ) )
		return;

	spawnpoint = getSpawnPoint();
	if ( !isDefined( spawnpoint ) )
	{
		codolprintln( "CoDOL zm: no usable spawn point on " + getDvar( "mapname" ) );
		return;
	}

	if ( codol_weaponRecipeVersion() == 2 && !self.isbot && !is_true( self.zm_backpack_selected ) )
		self maps\mp\gametypes\_zombiemode_backpack::choose_before_spawn( spawnpoint );

	// IW4 _playerlogic::spawnPlayer (closepopupMenu + closeInGameMenu) and T5
	// _globallogic_player::spawnPlayer (closeMenu + closeInGameMenu) both tear
	// the client's menu stack down on every spawn.  On C1 that is the two-pass
	// legacy teardown ('r','r' -> 0x005F4F20: close the focused menus, then
	// release KEYCATCH_UI) plus 'H' (0x005F5160: cpp_closePauseMenu).  This is
	// the one place the multiplayer tree guaranteed a stuck key-catcher -- the
	// sf_pausemenu_minimap panel C1 leaves focused after the first ESC out of
	// the pause menu -- got released; zm never sent it.  See
	// docs/CODOL_CL_PAUSED_20260920.md, 2026-09-21 section.
	self closeMenu();
	self closeInGameMenu();

	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.statusicon = "";
	self.laststand = false;
	self.is_drinking = false;
	self.zm_bled_out = false;
	self.ignoreAttacker = undefined;
	self.ignoreme = is_true( self.zm_pending_join );
	self.maxhealth = level.zombie_vars[ "player_starting_health" ];
	self.health = self.maxhealth;

	// ClientSpawn memsets gclient, so the native perk state is already gone
	// (src/g_client_mp.cpp:108); the script-side bookkeeping has to follow it
	// or the four-perk cap would never open again.
	self.num_perks = 0;
	self.zm_perks = [];

	self notify( "zm_intro_respawn" );
	spawn_origin = resolve_spawn_origin( spawnpoint );
	self spawn( spawn_origin, spawnpoint.angles );

	// ClientSpawn clears the playerState extension's abilities_known flag.
	// Commit the freshly empty script ability set so the native Zombies
	// category floor republishes modPistolDeath before the first zombie hit.
	// Without this, CODOL_LastStand_CanEnter rejects a lethal claw hit and
	// the player dies outright instead of entering the engine's down state.
	self clearAbilityModifiers();

	self maps\mp\gametypes\_zombiemode_movement::on_spawn();
	self allowJump( true );
	self allowAds( true );
	self enableOffhandWeapons();

	while ( !self giveStartingLoadout() )
	{
		if ( codol_weaponRecipeVersion() != 2 || self.isbot )
			return;
		self thread maps\mp\gametypes\_zombiemode_backpack::open_menu();
		self waittill( "zm_backpack_selected" );
		if ( level.gameEnded )
			return;
	}
	self.zmLastDamageTime = getTime();
	self thread maps\mp\gametypes\_zombiemode_melee::watch_hold();
	self notify( "zm_regen_restart" );
	self thread zm_player_health_regen();

	// C1 already draws the player's purse in its Zombies HUD.  Reset the
	// floating award delta at spawn without creating a second score readout.
	self.old_score = self.score;

	self updateRoundHud();
	self maps\mp\gametypes\_zombiemode_intro::on_spawn();
	self.zm_spawn_ready = true;
	self maps\mp\gametypes\_zombiemode_join::on_spawn();
	self maps\mp\gametypes\_zombiemode_audio::on_spawn();
}

// The multiplayer tree runs _healthoverlay::playerHealthRegen on each spawn.
// Zombies has its own gametype root and never starts that thread, leaving
// every nonlethal claw hit permanently subtracted.  Keep this health-only
// variant local to zm; the client already owns its damage overlay.
zm_player_health_regen()
{
	level endon( "end_game" );
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "player_downed" );
	self endon( "zm_regen_restart" );

	for ( ;; )
	{
		wait( 0.1 );
		if ( self.health <= 0 || self.laststand || self.health >= self.maxhealth )
			continue;
		if ( getTime() - self.zmLastDamageTime < level.zombie_vars[ "player_health_regen_delay" ] )
			continue;

		// Match the multiplayer thread's rapid recovery after its five-second
		// quiet window; avoid writing through the native damage callback.
		self.health += 10;
		if ( self.health > self.maxhealth )
			self.health = self.maxhealth;
	}
}

// The 3.19 snapshot writer encodes every origin around the map centre
// (configstring 12/16); the multiplayer gametypes publish it with setMapCenter
// from their spawn box.  Zombies never did, so the centre was empty and the
// writer sent no entities at all (and no zombies).  Same box, same call.
zm319_set_map_center()
{
	names = [];
	names[ 0 ] = "mp_tdm_spawn_allies_start";
	names[ 1 ] = "mp_tdm_spawn_axis_start";
	names[ 2 ] = "mp_dm_spawn";
	names[ 3 ] = "mp_tdm_spawn";
	names[ 4 ] = "mp_global_intermission";
	names[ 5 ] = "info_player_start";

	mins = undefined;
	maxs = undefined;
	for ( i = 0; i < names.size; i++ )
	{
		points = getEntArray( names[ i ], "classname" );
		for ( j = 0; j < points.size; j++ )
		{
			o = points[ j ].origin;
			if ( !isDefined( mins ) )
			{
				mins = o;
				maxs = o;
			}
			mins = ( min( mins[ 0 ], o[ 0 ] ), min( mins[ 1 ], o[ 1 ] ), min( mins[ 2 ], o[ 2 ] ) );
			maxs = ( max( maxs[ 0 ], o[ 0 ] ), max( maxs[ 1 ], o[ 1 ] ), max( maxs[ 2 ], o[ 2 ] ) );
		}
	}

	if ( !isDefined( mins ) )
	{
		level.mapCenter = ( 0, 0, 0 );
	}
	else
	{
		level.mapCenter = ( ( mins[ 0 ] + maxs[ 0 ] ) / 2, ( mins[ 1 ] + maxs[ 1 ] ) / 2, ( mins[ 2 ] + maxs[ 2 ] ) / 2 );
	}
	setMapCenter( level.mapCenter );
	codolprintln( "CoDOL zm: map centre " + level.mapCenter );
}

// zm_zombie_training's MapEnts carry the ordinary multiplayer spawn classnames
// and exactly one of each: mp_tdm_spawn_allies_start, mp_tdm_spawn_axis_start,
// mp_tdm_spawn, mp_dm_spawn, mp_global_intermission, info_player_start
// (docs/CODOL_ZOMBIES_STARTUP_20260915.md section 3.6).  One point per
// classname means no spawn spreading; picking randomly among whatever exists
// is honest about that and works unchanged on the other two zm maps.
getSpawnPoint()
{
	names = [];
	names[ 0 ] = "mp_tdm_spawn_allies_start";
	names[ 1 ] = "mp_dm_spawn";
	names[ 2 ] = "mp_tdm_spawn";
	names[ 3 ] = "info_player_start";

	for ( i = 0; i < names.size; i++ )
	{
		points = getEntArray( names[ i ], "classname" );
		if ( points.size > 0 )
			return pick_clear_spawn_point( points );
	}

	return undefined;
}

pick_clear_spawn_point( points )
{
	clear = [];
	for ( i = 0; i < points.size; i++ )
	{
		if ( !isDefined( points[ i ].angles ) )
			points[ i ].angles = ( 0, 0, 0 );
		if ( !positionWouldTelefrag( points[ i ].origin ) )
			clear[ clear.size ] = points[ i ];
	}
	if ( clear.size > 0 )
		return clear[ randomInt( clear.size ) ];
	return points[ randomInt( points.size ) ];
}

resolve_spawn_origin( spawnpoint )
{
	base = spawnpoint.origin;
	if ( !positionWouldTelefrag( base ) )
		return base;
	radii = [];
	radii[ 0 ] = 40;
	radii[ 1 ] = 80;
	for ( r = 0; r < radii.size; r++ )
	{
		for ( a = 0; a < 8; a++ )
		{
			dir = anglesToForward( ( 0, a * 45, 0 ) );
			candidate = base + vector_scale( dir, radii[ r ] );
			ground = playerPhysicsTrace( candidate + ( 0, 0, 24 ), candidate - ( 0, 0, 64 ) );
			if ( abs( ground[ 2 ] - base[ 2 ] ) <= 36 && canSpawn( ground + ( 0, 0, 1 ) ) &&
				!positionWouldTelefrag( ground + ( 0, 0, 1 ) ) )
				return ground + ( 0, 0, 1 );
		}
	}
	return base;
}

giveStartingLoadout()
{
	self maps\mp\gametypes\_zombiemode_box_return::reset();
	if ( codol_weaponRecipeVersion() == 2 && !self.isbot )
	{
		start_weapon = self maps\mp\gametypes\_zombiemode_backpack::give();
		if ( !isDefined( start_weapon ) )
			return false;
	}
	else
	{
		// Legacy recipe path still uses the player's profile loadout for the
		// primary and secondary; only fall back to the character pistol/m9 when
		// no usable profile loadout is available (bots/test clients).
		self.zm_backpack_bag = 0;
		if ( isDefined( self.pers[ "class" ] ) )
		{
			bag = getClassIndex( self.pers[ "class" ] );
			if ( bag >= 0 && bag < 5 )
				self.zm_backpack_bag = bag;
		}
		self takeAllWeapons();
		start_weapon = self maps\mp\gametypes\_zombiemode_backpack::give();
		if ( !isDefined( start_weapon ) )
		{
			start_weapon = self maps\mp\gametypes\_zombiemode_equipment::character_pistol();
			if ( !isDefined( start_weapon ) )
				start_weapon = level.zombie_start_weapon;
			if ( !isDefined( start_weapon ) )
			{
				codolprintln( "CoDOL zm: player spawn blocked: no starting weapon" );
				return false;
			}
			self takeAllWeapons();
			self.zombie_start_weapon = start_weapon;
			self giveWeapon( start_weapon );
			self giveMaxAmmo( start_weapon );
			self setSpawnWeapon( start_weapon );
			self switchToWeapon( start_weapon );
			self maps\mp\gametypes\_zombiemode_melee::give( "none" );
			self maps\mp\gametypes\_zombiemode_equipment::give_character_loadout();
		}
	}

	// Perk-pop charges, HUD previews and action slots after the native spawn
	// cleared them.
	self maps\mp\gametypes\_zombiemode_perkpops::on_spawned();
	self maps\mp\gametypes\_zombiemode_perks::refresh_purchase_hints();

	// Build164 resolves this mode from the player's actual profile character
	// with the supported TF variant; C1 retains its separate Cyborg roster.
	// A test client has no uploaded profile to compose, and the builtin raises
	// for one - a runtime error that would end the match.
	if ( !self.isbot )
		self codol_applyProfileCharacter( "zm", start_weapon );
	return true;
}

// The original menu hides the ordinary label when the goal is zero or either
// phase flag is set. Publish the complete contract on connect, spawn and rounds.
updateRoundHud()
{
	self setClientDvars( "ui_hud_round", "" + level.round_number,
		"ui_hud_round_goal", "" + level.zm_round_limit,
		"ui_hud_special_round", "0", "ui_hud_final_round", "0" );
}

publishRoundHud()
{
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] updateRoundHud();
}

// --------------------------------------------------------------------------
// THE ROUND LOOP.  T5 _zombiemode.gsc:3457 round_start / :3899 round_think /
// :4130 round_wait / :3414 round_pause.
// --------------------------------------------------------------------------

start_round_loop()
{
	level endon( "end_game" );
	if ( is_true( level.zm_extraction_binding_failed ) )
	{
		maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "invalid_map_extraction_binding" );
		return;
	}
	if ( is_true( level.zm_invalid_difficulty ) || level.zm_expected_players < 1 || level.zm_expected_players > 4 || level.zm_round_limit <= 0 )
	{
		maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "invalid_round_configuration" );
		return;
	}
	// Only successfully spawned, begun players count as ready. Merely seeing
	// the first begin event must not start a four-player match prematurely.
	wait_for_round_roster();
	flag_set( "all_players_connected" );
	round_start();
}

wait_for_round_roster()
{
	level endon( "end_game" );
	started = getTime();
	while ( !round_roster_ready() )
	{
		// Empty prewarm may wait indefinitely. Once the first member begins,
		// a missing/failed spawn cannot strand the remaining team forever.
		players = getPlayers();
		if ( players.size == 0 )
			started = getTime();
		// Choosing a backpack is an intentional wait, not a failed spawn.
		for ( i = 0; i < players.size; i++ )
			if ( is_true( players[ i ].zm_backpack_selecting ) )
				started = getTime();
		if ( getTime() - started >= 60000 )
		{
			maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "roster_ready_timeout" );
			return;
		}
		wait( 0.05 );
	}
}

round_roster_ready()
{
	players = getPlayers();
	spawned = 0;
	for ( i = 0; i < players.size; i++ )
	{
		if ( is_true( players[ i ].zm_spawn_ready ) && isAlive( players[ i ] ) &&
			!is_true( players[ i ].zm_intro_blocking ) )
			spawned++;
	}
	ready = maps\mp\gametypes\_zombiemode_rules::roster_ready( level.zm_expected_players, players.size, spawned );
	// Record changes only: connection success alone does not prove that the
	// trusted round roster has spawned. Keep player identities out of this log.
	state = "expected " + level.zm_expected_players + " connected " + players.size + " spawned " + spawned;
	if ( !isDefined( level.zm_roster_log_state ) || level.zm_roster_log_state != state )
	{
		level.zm_roster_log_state = state;
		codolprintln( "CoDOL zm roster: " + state + " ready " + ready );
	}
	return ready;
}

// T5 :3457.
round_start()
{
	level endon( "end_game" );
	wait( 2 );
	// Recheck after the grace wait/countdown: a disconnect must not leave a
	// stale all_players_connected flag authorizing the first wave.
	wait_for_round_roster();

	level.zombie_health = level.zombie_vars[ "zombie_health_start" ];

	// T5 :3486 -- players get grenades, and the ammo counter and mini
	// scoreboard are un-hidden.
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		// The character's own lethal (give_character_loadout armed it in slot
		// 0); the level default only for a character without one.
		lethal = players[ i ] maps\mp\gametypes\_zombiemode_equipment::lethal_grenade();
		if ( isDefined( lethal ) && !players[ i ] hasWeapon( lethal ) )
		{
			players[ i ] giveWeapon( lethal );
			players[ i ] setWeaponAmmoClip( lethal, 0 );
		}

		players[ i ] setClientDvars( "ammoCounterHide", "0", "miniscoreboardhide", "0" );
	}

	if ( level.zombie_vars[ "game_start_delay" ] > 0 )
		round_pause( level.zombie_vars[ "game_start_delay" ] );
	wait_for_round_roster();

	flag_set( "begin_spawning" );

	// T5's three overridable hooks, kept so a per-map script can replace any
	// one of them without touching this file.
	if ( !isDefined( level.round_spawn_func ) )
		level.round_spawn_func = maps\mp\gametypes\_zombiemode_spawner::round_spawning;

	if ( !isDefined( level.round_wait_func ) )
		level.round_wait_func = ::round_wait;

	if ( !isDefined( level.round_think_func ) )
		level.round_think_func = ::round_think;

	level thread [[ level.round_think_func ]]();
}

// T5 :3414.  The pre-round countdown.  T5's version SetShaders a chalk
// counter; this one is the same counter hudelem without the shader.
round_pause( delay )
{
	level endon( "end_game" );
	if ( !isDefined( delay ) )
		delay = 30;

	level.countdown_hud = create_counter_hud();
	level.countdown_hud setValue( delay );
	level.countdown_hud.color = ( 1, 1, 1 );
	level.countdown_hud.alpha = 1;

	while ( delay >= 1 )
	{
		wait( 1 );
		delay--;
		level.countdown_hud setValue( delay );
	}

	level.countdown_hud fadeOverTime( 1.0 );
	level.countdown_hud.alpha = 0;
	wait( 1.0 );

	level.countdown_hud destroy_hud();
	level.countdown_hud = undefined;
}

// T5 :3899.  THE LOOP.
round_think()
{
	level endon( "end_game" );

	for ( ;; )
	{
		maps\mp\gametypes\_zombiemode_endgame::set_phase( "round_active" );
		level.zm_round_spawner_ready = false;
		level.zm_round_spawner_finished = false;
		// T5 DT#36173: the per-round barricade reward cap is
		// min( 50 * round, 500 ).
		maxreward = 50 * level.round_number;
		if ( maxreward > 500 )
			maxreward = 500;
		level.zombie_vars[ "rebuild_barrier_cap_per_round" ] = maxreward;

		publishRoundHud();

		players = getPlayers();
		for ( i = 0; i < players.size; i++ )
			players[ i ] maps\mp\gametypes\_zombiemode_blockers::rebuild_barrier_reward_reset();

		level thread award_grenades_for_survivors();

		codolprintln( "CoDOL zm: round " + level.round_number + " begins with " + players.size + " player(s)" );

		level.round_start_time = getTime();
		level thread [[ level.round_spawn_func ]]();
		level thread maps\mp\gametypes\_zombiemode_spawner::zombie_speed_up();

		level notify( "start_of_round" );
		maps\mp\gametypes\_zombiemode_roundfeedback::round_started();

		[[ level.round_wait_func ]]();
		if ( isDefined( level.zm_round_budget ) && isDefined( level.zm_round_spawned ) )
			codolprintln( "CoDOL zm: round " + level.round_number + " accounting: budget " +
				level.zm_round_budget + " spawned " + level.zm_round_spawned +
				" remaining " + level.zombie_total + " alive " + get_enemy_count() );

		level.first_round = false;
		level notify( "end_of_round" );
		// Developer/test escape hatches may stop a wave, but only the real
		// budget drain advances progress towards a successful final phase.
		if ( !maps\mp\gametypes\_zombiemode_rules::round_complete( level.zm_round_spawner_ready,
			level.zm_round_spawner_finished, level.zm_round_budget, level.zm_round_spawned,
			level.zombie_total, get_enemy_count() ) )
		{
			maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "incomplete_round_budget" );
			return;
		}
		level.zm_rounds_completed++;
		maps\mp\gametypes\_zombiemode_audio::round_complete();
		if ( level.zm_round_limit > 0 && level.zm_rounds_completed >= level.zm_round_limit )
		{
			// Historical wave counts alone cannot authorize an unbound final.
			// Keep survival running until the map supplies its actual exits.
			if ( level.zm_final_configured )
			{
				maps\mp\gametypes\_zombiemode_endgame::run_final_round();
				return;
			}
			if ( level.zm_rounds_completed == level.zm_round_limit )
				codolprintln( "CoDOL zm: historical round goal reached without verified final bindings; continuing survival" );
		}

		// T5 :3948 -- the spawn delay decays 5% per round, floored at 0.08s.
		timer = level.zombie_vars[ "zombie_spawn_delay" ];
		level.zombie_vars[ "zombie_spawn_delay" ] = maps\mp\gametypes\_zombiemode_rules::spawn_delay_after_round( timer );

		// T5 :3960.
		level.zombie_move_speed = level.round_number * level.zombie_vars[ "zombie_move_speed_multiplier" ];

		level.round_number++;

		publishRoundHud();

		maps\mp\gametypes\_zombiemode_endgame::set_phase( "round_break" );
		wait( level.zombie_vars[ "zombie_between_round_time" ] );
		level notify( "between_round_over" );
		// Give the actual respawn threads a frame before the next budget takes
		// its player count; no dead player returns during the final phase.
		wait( 0.05 );
	}
}

// T5 :4130.  Wait for the budget to drain and every spawned zombie to die.
// flag "end_round_wait" is T5's own escape hatch and is honoured.
round_wait()
{
	level endon( "end_game" );

	wait( 1 );

	for ( ;; )
	{
		if ( flag( "end_round_wait" ) )
		{
			flag_clear( "end_round_wait" );
			return;
		}
		if ( !level.zm_round_spawner_ready && getTime() - level.round_start_time >= 15000 )
		{
			maps\mp\gametypes\_zombiemode_endgame::finish( "aborted", "round_budget_not_ready" );
			return;
		}

		if ( level.zm_round_spawner_ready && level.zm_round_spawner_finished &&
			get_enemy_count() <= 0 && level.zombie_total <= 0 && !is_true( level.intermission ) )
			return;

		wait( 1.0 );
	}
}

// T5 :3986.
award_grenades_for_survivors()
{
	level endon( "end_game" );
	players = getPlayers();

	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( !is_player_valid( p ) || is_true( p.zm_pending_join ) )
			continue;

		// Each character tops up its own lethal (semtex, money ball, betty).
		grenade = p maps\mp\gametypes\_zombiemode_equipment::lethal_grenade();
		if ( !isDefined( grenade ) )
			continue;
		if ( p maps\mp\gametypes\_zombiemode_weapons::is_box_ammo_restricted( grenade ) )
			continue;
		protected_ammo = p maps\mp\gametypes\_zombiemode_weapons::capture_box_ammo();

		if ( !p hasWeapon( grenade ) )
		{
			p giveWeapon( grenade );
			p setWeaponAmmoClip( grenade, 0 );
		}

		// Profile equipment keeps its single-use backpack quantity at round
		// boundaries too; the legacy character refill below grants 2..4.
		if ( is_true( p.zombie_profile_equipment ) )
		{
			p maps\mp\gametypes\_zombiemode_equipment::give_equipment_ammo( grenade );
			p maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( protected_ammo );
			continue;
		}

		frac = p getFractionMaxAmmo( grenade );
		if ( frac < 0.25 )
			p setWeaponAmmoClip( grenade, 2 );
		else if ( frac < 0.5 )
			p setWeaponAmmoClip( grenade, 3 );
		else
			p setWeaponAmmoClip( grenade, 4 );
		p maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( protected_ammo );
	}
}

// Stop the world and publish Build164's native Action Report before leaving.
end_game_watcher()
{
	level waittill( "end_game" );

	if ( level.intermission )
		return;

	level.gameEnded = true;
	level.intermission = true;
	if ( !isDefined( level.zm_result ) )
	{
		level.zm_result = "failed";
		level.zm_end_reason = "legacy_end_game";
	}
	setDvar( "scr_gameended", 1 );
	if ( level.zm_result == "success" )
		codol_recordFinalOutcome( "allies" );
	else
		codol_recordFinalOutcome( "axis" );
	maps\mp\gametypes\_zombiemode_endgame::cleanup();

	codolprintln( "CoDOL zm: result=" + level.zm_result + " reason=" + level.zm_end_reason +
		" completed=" + level.zm_rounds_completed + " kills=" + level.total_zombies_killed );

	maps\mp\gametypes\_zombiemode_spawner::clear_zombies();

	sendClientMatchData();
	players = getPlayers();
	foreach ( player in players )
		player prepare_match_intermission();

	wait( level.zombie_vars[ "zombie_intermission_time" ] );
	while ( !codolMatchResultReady() )
		wait( 0.05 );

	foreach ( player in getPlayers() )
	{
		player setClientDvar( "ui_played_mapname", getDvar( "mapname" ) );
		player setClientDvar( "ui_match_complete", 1 );
		player setClientDvar( "ui_eog_show", 1 );
		player setClientDvar( "ui_opensummary", 1 );
	}
	exitLevel( false );
}

prepare_match_intermission()
{
	self closeMenu();
	self closeInGameMenu();
	self notify( "laststand_over" );
	self.forcespectatorclient = -1;
	self.killcamentity = -1;
	self.archivetime = 0;
	self.psoffsettime = 0;
	self.sessionstate = "intermission";

	// Changing sessionstate alone keeps the dead player's floor-level origin.
	// All four shipped ZM maps provide an authored intermission camera; use the
	// same native spawn transition as MP without importing its script closure.
	points = getEntArray( "mp_global_intermission", "classname" );
	point = undefined;
	if ( points.size > 0 )
		point = points[ 0 ];
	else
		point = getSpawnPoint();
	if ( isDefined( point ) )
		self spawn( point.origin, point.angles );
	self freezeControls( true );
}

// ==========================================================================
// THE ANIMATION TABLES
//
// Port of T5 maps\_zombiemode.gsc:1057 init_standard_zombie_anims, :1366
// init_anims and :1372 init_animscripts -- the three functions the previous
// pass listed as deferred because no animation builtin was registered.
//
// EVERY NAME BELOW IS VALIDATED AGAINST CoDOL, NOT TAKEN ON TRUST FROM T5.
// MEASURED 2026-09-20, two sources intersected:
//   1. the rawfile animtrees/generic_human.atr extracted from
//      patch_common_mp (5,345 lines; 386 distinct ai_zombie_* nodes).  This
//      is the tree the SERVER parses: src/cscr_parser.cpp:567 makes
//      Scr_ReadFile return the mounted archive's copy for any "animtrees/"
//      path, so the vendor IW4 file in bin/home/codol_rawfiles/animtrees/
//      (which has no ai_zombie node at all) is never consulted in zm.  A
//      %name that is not in this tree is a COMPILE error.
//   2. docs/zone_assets/ALL_xanim.txt restricted to the zones a zm match
//      mounts (common_mp, patch_common_mp, common_gametype_zm,
//      patch_common_gametype_zm, zm_asylum_sh, zm_prototype_sh,
//      zm_zombie_training).  225 of the 386 tree nodes have a shipped xanim
//      behind them; a %name in the tree with no xanim compiles and then
//      animates nothing.
//
// The intersection is the palette.  T5 names that lose, C1 winning both:
//   %ai_zombie_run_v4        -> %ai_zombie_run_v1     (v4 ships no xanim;
//                               v1 does, and T5's own source has v1 in this
//                               slot commented out immediately above it)
//   %ai_zombie_idle_v1_delta -> %ai_zombie_idle_v1    (see zombie_stop.gsc)
//   %ai_zombie_taunts_1/_3/_6/_8 -- dropped from the board-taunt pool; T5
//                               already had 1 commented out and the other
//                               three ship no xanim.  The eight that remain
//                               are T5's own board-taunt list.
//
// NOT TAKEN from init_standard_zombie_anims, and why: the tesla, freezegun,
// blackhole, microwave, humangun and thundergun tables (:1165-:1250) and the
// ground-rise / traverse tables (:1290-:1330).  Every one of them belongs to
// a weapon script or a traversal system that is not ported, and the traverse
// set additionally needs animscripted.  They are not silently absent: the
// clips exist and the tables can be pasted back the day their consumer does.
// ==========================================================================

init_anims()
{
	init_standard_zombie_anims();
}

init_standard_zombie_anims()
{
	level.scr_anim = [];
	level.scr_anim[ "zombie" ] = [];

	// Deaths.  T5 :1059.
	level.scr_anim[ "zombie" ][ "death1" ] = %ai_zombie_death_v1;
	level.scr_anim[ "zombie" ][ "death2" ] = %ai_zombie_death_v2;
	level.scr_anim[ "zombie" ][ "death3" ] = %ai_zombie_crawl_death_v1;
	level.scr_anim[ "zombie" ][ "death4" ] = %ai_zombie_crawl_death_v2;

	// Walk cycles.  T5 :1066.  T5's own comment on walk7: "was goose step
	// walk - overridden in theatre only (v8)".
	// Keep the torso forward for the full cycle, with both arms swinging.
	level.scr_anim[ "zombie" ][ "walk1" ] = %ai_zombie_walk_v2_t5;
	level.scr_anim[ "zombie" ][ "walk2" ] = %ai_zombie_walk_v2;
	level.scr_anim[ "zombie" ][ "walk3" ] = %ai_zombie_walk_v3;
	level.scr_anim[ "zombie" ][ "walk4" ] = %ai_zombie_walk_v4;
	level.scr_anim[ "zombie" ][ "walk5" ] = %ai_zombie_walk_v6;
	level.scr_anim[ "zombie" ][ "walk6" ] = %ai_zombie_walk_v7;
	level.scr_anim[ "zombie" ][ "walk7" ] = %ai_zombie_walk_v9;
	level.scr_anim[ "zombie" ][ "walk8" ] = %ai_zombie_walk_v9;

	// Run cycles.  T5 :1075; run5 is T5's %ai_zombie_run_v4, see the header.
	level.scr_anim[ "zombie" ][ "run1" ] = %ai_zombie_walk_fast_v1;
	level.scr_anim[ "zombie" ][ "run2" ] = %ai_zombie_walk_fast_v2;
	level.scr_anim[ "zombie" ][ "run3" ] = %ai_zombie_walk_fast_v3;
	level.scr_anim[ "zombie" ][ "run4" ] = %ai_zombie_run_v2;
	level.scr_anim[ "zombie" ][ "run5" ] = %ai_zombie_run_v1;
	level.scr_anim[ "zombie" ][ "run6" ] = %ai_zombie_run_v3;
	// Mech lab reference 08:23-08:25: low arms and a forward-leaning walk.
	level.scr_anim[ "zombie" ][ "run7" ] = %ai_zombie_walk_v2_t5;

	// Sprint cycles.  T5 :1084, including its own two-clip repeat.
	level.scr_anim[ "zombie" ][ "sprint1" ] = %ai_zombie_sprint_v1;
	level.scr_anim[ "zombie" ][ "sprint2" ] = %ai_zombie_sprint_v2;
	level.scr_anim[ "zombie" ][ "sprint3" ] = %ai_zombie_sprint_v1;
	level.scr_anim[ "zombie" ][ "sprint4" ] = %ai_zombie_sprint_v2;

	// Crawl cycles.  T5 :1093.
	level.scr_anim[ "zombie" ][ "crawl1" ] = %ai_zombie_crawl;
	level.scr_anim[ "zombie" ][ "crawl2" ] = %ai_zombie_crawl_v1;
	level.scr_anim[ "zombie" ][ "crawl3" ] = %ai_zombie_crawl_v2;
	level.scr_anim[ "zombie" ][ "crawl4" ] = %ai_zombie_crawl_v3;
	level.scr_anim[ "zombie" ][ "crawl5" ] = %ai_zombie_crawl_v4;
	level.scr_anim[ "zombie" ][ "crawl6" ] = %ai_zombie_crawl_v5;
	level.scr_anim[ "zombie" ][ "crawl_hand_1" ] = %ai_zombie_walk_on_hands_a;
	level.scr_anim[ "zombie" ][ "crawl_hand_2" ] = %ai_zombie_walk_on_hands_b;

	level.scr_anim[ "zombie" ][ "crawl_sprint1" ] = %ai_zombie_crawl_sprint;
	level.scr_anim[ "zombie" ][ "crawl_sprint2" ] = %ai_zombie_crawl_sprint_1;
	level.scr_anim[ "zombie" ][ "crawl_sprint3" ] = %ai_zombie_crawl_sprint_2;

	// Idles.  T5 puts these in init_animscripts (:1372) as a weighted
	// anim.idleAnimArray; see zombie_stop.gsc for why the delta idle loses.
	level.scr_anim[ "zombie" ][ "idle" ] = %ai_zombie_idle_v1;
	level.scr_anim[ "zombie" ][ "idle_crawl" ] = %ai_zombie_idle_crawl;

	// Melee.  T5 :1117, comments preserved.
	level._zombie_melee = [];
	level._zombie_melee[ "zombie" ] = [];
	level._zombie_melee[ "zombie" ][ 0 ] = %ai_zombie_attack_v2;          // slow swipes
	level._zombie_melee[ "zombie" ][ 1 ] = %ai_zombie_attack_v4;          // single left swipe
	level._zombie_melee[ "zombie" ][ 2 ] = %ai_zombie_attack_v6;          // weird single
	level._zombie_melee[ "zombie" ][ 3 ] = %ai_zombie_attack_v1;          // double swipe
	level._zombie_melee[ "zombie" ][ 4 ] = %ai_zombie_attack_forward_v1;  // double swipe
	level._zombie_melee[ "zombie" ][ 5 ] = %ai_zombie_attack_forward_v2;  // slow double swipe

	level._zombie_run_melee = [];
	level._zombie_run_melee[ "zombie" ] = [];
	level._zombie_run_melee[ "zombie" ][ 0 ] = %ai_zombie_run_attack_v1;  // fast single right
	level._zombie_run_melee[ "zombie" ][ 1 ] = %ai_zombie_run_attack_v2;  // fast double swipe
	level._zombie_run_melee[ "zombie" ][ 2 ] = %ai_zombie_run_attack_v3;  // fast swipe

	level._zombie_walk_melee = [];
	level._zombie_walk_melee[ "zombie" ] = [];
	level._zombie_walk_melee[ "zombie" ][ 0 ] = %ai_zombie_walk_attack_v1;
	level._zombie_walk_melee[ "zombie" ][ 1 ] = %ai_zombie_walk_attack_v2;
	level._zombie_walk_melee[ "zombie" ][ 2 ] = %ai_zombie_walk_attack_v3;
	level._zombie_walk_melee[ "zombie" ][ 3 ] = %ai_zombie_walk_attack_v4;

	level._zombie_melee_crawl = [];
	level._zombie_melee_crawl[ "zombie" ] = [];
	level._zombie_melee_crawl[ "zombie" ][ 0 ] = %ai_zombie_attack_crawl;
	level._zombie_melee_crawl[ "zombie" ][ 1 ] = %ai_zombie_attack_crawl_lunge;

	level._zombie_stumpy_melee = [];
	// Build164 generic_human (common_mp RawFile208) declares neither old
	// walk_on_hands_shot clip. Use its existing crawler ATTACK pool, which
	// has real melee notetracks, rather than referencing absent pain clips.
	level._zombie_stumpy_melee[ "zombie" ] = level._zombie_melee_crawl[ "zombie" ];

	// The self.deathanim pool.  T5 :1270.
	level._zombie_deaths = [];
	level._zombie_deaths[ "zombie" ] = [];
	level._zombie_deaths[ "zombie" ][ 0 ] = %ch_dazed_a_death;
	level._zombie_deaths[ "zombie" ][ 1 ] = %ch_dazed_b_death;
	level._zombie_deaths[ "zombie" ][ 2 ] = %ch_dazed_c_death;
	level._zombie_deaths[ "zombie" ][ 3 ] = %ch_dazed_d_death;

	level._zombie_crawl_deaths = [];
	level._zombie_crawl_deaths[ "zombie" ] = [];
	level._zombie_crawl_deaths[ "zombie" ][ 0 ] = %ai_zombie_crawl_death_v1;
	level._zombie_crawl_deaths[ "zombie" ][ 1 ] = %ai_zombie_crawl_death_v2;

	// Barricade taunts.  T5 :1340.
	level._zombie_board_taunt = [];
	level._zombie_board_taunt[ "zombie" ] = [];
	level._zombie_board_taunt[ "zombie" ][ 0 ] = %ai_zombie_taunts_4;
	level._zombie_board_taunt[ "zombie" ][ 1 ] = %ai_zombie_taunts_7;
	level._zombie_board_taunt[ "zombie" ][ 2 ] = %ai_zombie_taunts_9;
	level._zombie_board_taunt[ "zombie" ][ 3 ] = %ai_zombie_taunts_5b;
	level._zombie_board_taunt[ "zombie" ][ 4 ] = %ai_zombie_taunts_5c;
	level._zombie_board_taunt[ "zombie" ][ 5 ] = %ai_zombie_taunts_5d;
	level._zombie_board_taunt[ "zombie" ][ 6 ] = %ai_zombie_taunts_5e;
	level._zombie_board_taunt[ "zombie" ][ 7 ] = %ai_zombie_taunts_5f;

	// Barricade tear.  T5 keeps these in _zombiemode_spawner::get_tear_anim
	// (:1790-:2000) as a long switch on the chunk's script_noteworthy slot
	// number; the pools are the same six clips per side.  _zombiemode_blockers
	// picks from them by slot.
	level._zombie_boardtear = [];
	level._zombie_boardtear[ "m" ] = [];
	level._zombie_boardtear[ "m" ][ 0 ] = %ai_zombie_boardtear_m_1;
	level._zombie_boardtear[ "m" ][ 1 ] = %ai_zombie_boardtear_m_2;
	level._zombie_boardtear[ "m" ][ 2 ] = %ai_zombie_boardtear_m_3;
	level._zombie_boardtear[ "m" ][ 3 ] = %ai_zombie_boardtear_m_4;
	level._zombie_boardtear[ "m" ][ 4 ] = %ai_zombie_boardtear_m_5;
	level._zombie_boardtear[ "m" ][ 5 ] = %ai_zombie_boardtear_m_6;

	level._zombie_boardtear[ "l" ] = [];
	level._zombie_boardtear[ "l" ][ 0 ] = %ai_zombie_boardtear_l_1;
	level._zombie_boardtear[ "l" ][ 1 ] = %ai_zombie_boardtear_l_2;
	level._zombie_boardtear[ "l" ][ 2 ] = %ai_zombie_boardtear_l_3;
	level._zombie_boardtear[ "l" ][ 3 ] = %ai_zombie_boardtear_l_4;
	level._zombie_boardtear[ "l" ][ 4 ] = %ai_zombie_boardtear_l_5;
	level._zombie_boardtear[ "l" ][ 5 ] = %ai_zombie_boardtear_l_6;

	level._zombie_boardtear[ "r" ] = [];
	level._zombie_boardtear[ "r" ][ 0 ] = %ai_zombie_boardtear_r_1;
	level._zombie_boardtear[ "r" ][ 1 ] = %ai_zombie_boardtear_r_2;
	level._zombie_boardtear[ "r" ][ 2 ] = %ai_zombie_boardtear_r_3;
	level._zombie_boardtear[ "r" ][ 3 ] = %ai_zombie_boardtear_r_4;
	level._zombie_boardtear[ "r" ][ 4 ] = %ai_zombie_boardtear_r_5;
	level._zombie_boardtear[ "r" ][ 5 ] = %ai_zombie_boardtear_r_6;

	level._zombie_boardtear_crawl = [];
	level._zombie_boardtear_crawl[ "m" ] = [];
	level._zombie_boardtear_crawl[ "m" ][ 0 ] = %ai_zombie_boardtear_crawl_m_1;
	level._zombie_boardtear_crawl[ "m" ][ 1 ] = %ai_zombie_boardtear_crawl_m_2;
	level._zombie_boardtear_crawl[ "m" ][ 2 ] = %ai_zombie_boardtear_crawl_m_3;
	level._zombie_boardtear_crawl[ "m" ][ 3 ] = %ai_zombie_boardtear_crawl_m_4;
	level._zombie_boardtear_crawl[ "m" ][ 4 ] = %ai_zombie_boardtear_crawl_m_5;
	level._zombie_boardtear_crawl[ "m" ][ 5 ] = %ai_zombie_boardtear_crawl_m_6;

	level._zombie_boardtear_crawl[ "l" ] = [];
	level._zombie_boardtear_crawl[ "l" ][ 0 ] = %ai_zombie_boardtear_crawl_l_1;
	level._zombie_boardtear_crawl[ "l" ][ 1 ] = %ai_zombie_boardtear_crawl_l_2;
	level._zombie_boardtear_crawl[ "l" ][ 2 ] = %ai_zombie_boardtear_crawl_l_3;
	level._zombie_boardtear_crawl[ "l" ][ 3 ] = %ai_zombie_boardtear_crawl_l_4;
	level._zombie_boardtear_crawl[ "l" ][ 4 ] = %ai_zombie_boardtear_crawl_l_5;
	level._zombie_boardtear_crawl[ "l" ][ 5 ] = %ai_zombie_boardtear_crawl_l_6;

	level._zombie_boardtear_crawl[ "r" ] = [];
	level._zombie_boardtear_crawl[ "r" ][ 0 ] = %ai_zombie_boardtear_crawl_r_1;
	level._zombie_boardtear_crawl[ "r" ][ 1 ] = %ai_zombie_boardtear_crawl_r_2;
	level._zombie_boardtear_crawl[ "r" ][ 2 ] = %ai_zombie_boardtear_crawl_r_3;
	level._zombie_boardtear_crawl[ "r" ][ 3 ] = %ai_zombie_boardtear_crawl_r_4;
	level._zombie_boardtear_crawl[ "r" ][ 4 ] = %ai_zombie_boardtear_crawl_r_5;
	level._zombie_boardtear_crawl[ "r" ][ 5 ] = %ai_zombie_boardtear_crawl_r_6;

	// Barricade bash, for a barrier slot with no tear clip.  T5
	// get_tear_anim falls back to these.
	level._zombie_boardbash = [];
	level._zombie_boardbash[ 0 ] = %ai_zombie_boardbash_l;
	level._zombie_boardbash[ 1 ] = %ai_zombie_boardbash_m;
	level._zombie_boardbash[ 2 ] = %ai_zombie_boardbash_r;

	// Reaching through a torn barricade at a player.  T5 spawner :917
	// should_attack_player_thru_boards.
	level._zombie_window_attack = [];
	level._zombie_window_attack[ 0 ] = %ai_zombie_window_attack_arm_L_out;
	level._zombie_window_attack[ 1 ] = %ai_zombie_window_attack_arm_R_out;

	if ( isDefined( level.zombie_anim_override ) )
		[[ level.zombie_anim_override ]]();
}

// codoMP_319 diagnostic: what the map's entities are (classname | targetname | model), counted.
// 3.19's own zm_prototype_sh has no wall buys / perk machines of the 1.1.1.13 map (live 2026-11-18).
zm319_entity_report()
{
	wait 3;
	ents = getEntArray();
	counts = [];
	for ( i = 0; i < ents.size; i++ )
	{
		e = ents[ i ];
		cn = "-";
		tn = "-";
		mdl = "-";
		if ( isDefined( e.classname ) )
			cn = e.classname;
		if ( isDefined( e.targetname ) )
			tn = e.targetname;
		if ( isDefined( e.model ) )
			mdl = e.model;
		key = cn + " | " + tn + " | " + mdl;
		if ( !isDefined( counts[ key ] ) )
			counts[ key ] = 0;
		counts[ key ]++;
	}
	struct_names = [];
	struct_names[ 0 ] = "weapon_upgrade";
	struct_names[ 1 ] = "player_respawn_point";
	struct_names[ 2 ] = "zombie_spawner";
	struct_names[ 3 ] = "exterior_goal";
	struct_names[ 4 ] = "zombie_vending";
	for ( i = 0; i < struct_names.size; i++ )
		codolprintln( "CoDOL zm structs: " + struct_names[ i ] + " = " + get_struct_array( struct_names[ i ], "targetname" ).size );
	keys = getArrayKeys( counts );
	codolprintln( "CoDOL zm ents: " + ents.size + " entities, " + keys.size + " kinds" );
	for ( i = 0; i < keys.size; i++ )
		codolprintln( "CoDOL zm ent: " + counts[ keys[ i ] ] + " x " + keys[ i ] );
}
