// zarena PvE: authoritative wave actors, boss phases and downed/revive state.
//
// The client owns presentation (HUD, models, FX, audio). This module owns the
// match: which enemies exist, how many are left, when a wave clears, when the
// region changes and when the match ends. It reuses the native actor path the
// zm category already ships (spawnActorSpawner/spawnActor + zombie animscripts)
// instead of inventing a second enemy system.
//
// Evidence boundaries:
//   * recruit table (17 waves) is the shipped ZONE composition data.
//   * hero/veteran/unlimited tables are only partially extracted; they are not
//     treated as verified 17-wave schedules here.
//   * boss actors use the verified juggernaut species; the kraken model exists
//     in the island zone but has no verified actor species/animscript binding,
//     so the last boss is a scaled heavy actor with an explicit log line.

// The corpse is a static prop: no zombie body model can play a death clip on
// this island (the resolver refuses every one of them), so the body is laid
// down instead of posed.

/* ------------------------------------------------------------------ state */

init()
{
	level.zarena_pve_ready = false;
	level.zarena_alive = 0;
	level.zarena_killed = 0;
	level.zarena_spawned = 0;
	level.zarena_target_total = 0;
	level.zarena_wave_active = false;
	level.zarena_region = "beach";
	level.zarena_boss = undefined;
	level.zarena_boss_alive = false;
	level.zarena_boss_kind = "";
	level.zarena_team_downs = 0;

	if ( !isDefined( level.zombie_vars ) )
		level.zombie_vars = [];
	level.zombie_vars[ "zombie_health_start" ] = 150;
	level.zombie_vars[ "zombie_health_increase" ] = 25;
	level.zombie_vars[ "zombie_health_increase_multiplier" ] = 0.12;
	level.zombie_vars[ "zombie_max_ai" ] = 24;
	level.zombie_vars[ "zombie_ai_per_player" ] = 6;
	level.zombie_vars[ "zombie_spawn_delay" ] = 0.35;
	level.zombie_vars[ "zombie_use_failsafe" ] = true;
	level.zombie_vars[ "below_world_check" ] = -1000;
	level.zombie_vars[ "zombie_bleedout_time" ] = 45;
	level.zombie_vars[ "zombie_revive_time" ] = 3;
	level.zombie_vars[ "zombie_revive_trigger_radius" ] = 75;
	level.zombie_vars[ "zombie_token_limit" ] = 15;

	/* The island uses the gameplay EMP but does not mount the zm sonic FX.
	 * Share the status timers and cleanup without loading the zm assets. */
	level.zm_roarer_emp_radius = 400;
	level.zm_roarer_emp_duration = 5;
	level.zm_roarer_emp_cooldown = 10;
	level.zm_heavy_death_delay = 2.0;
	maps\mp\gametypes\_zombiemode_roarer_emp::start_player_effects( "zarena_end_game" );

	level.zarena_melee_weapon = resolve_melee_weapon();
	level.zarena_spawner = spawnActorSpawner( "actor_enemy_zombie_zm", ( 0, 0, 0 ) );
	if ( !isDefined( level.zarena_spawner ) )
	{
		codolprintln( "CoDOL zarena PvE: spawnactorspawner produced no zombie spawner; waves will be empty" );
		return;
	}
	level.zarena_spawner.targetname = "zarena_zombie_spawner";
	/* Team is inherited from the spawner at spawn time
	 * (codol_actor_spawn.cpp:127 `actor->team=spawner->team`), and the
	 * sentient record is allocated with the same value. The template seeds
	 * team NONE, which the client draws as a neutral blip; axis is what the
	 * compass and minimap paint as hostile. Setting ai.team after spawn only
	 * writes a script field and changes nothing on the wire. */
	set_enemy_spawner_team( level.zarena_spawner );

	/* Do not spawn the void fallback when neither island dog body is mounted. */
	dog_model = aitype\zombie_dog::body_model();
	if ( isDefined( dog_model ) )
		level.zarena_dog_spawner = spawnActorSpawner( "actor_zombie_dog", ( 0, 0, 0 ) );
	if ( isDefined( level.zarena_dog_spawner ) )
	{
		level.zarena_dog_spawner.targetname = "zarena_dog_spawner";
		set_enemy_spawner_team( level.zarena_dog_spawner );
		maps\mp\animscripts\zm_dog::precache_fire_breath();
		codolprintln( "CoDOL zarena PvE: dog spawner ready with " + dog_model );
	}
	else
		codolprintln( "CoDOL zarena PvE: authored dog unavailable; dog rows cannot spawn" );

	level.zarena_crab_model_ready = codol_isModelMounted( "za_island_crab_crawler" );
	if ( level.zarena_crab_model_ready )
	{
		precacheModel( "za_island_crab_crawler" );
		level.zarena_crab_dust_in = loadFX( "zombie/island/fx_zi_crawler_dirt_burrow" );
		level.zarena_crab_dust_out = loadFX( "zombie/island/fx_zi_crawler_dirt_emerge" );
	}
	codolprintln( "CoDOL zarena PvE: crab model mounted=" + level.zarena_crab_model_ready );
	maps\mp\animscripts\zarena_bugger::precache();
	maps\mp\gametypes\_zarena_cutlass::precache();
	maps\mp\gametypes\_zarena_events::init();
	maps\mp\animscripts\zarena_wraith::precache();

	/* THE ELITE SKULL PROBE. `zombie_skull_icon` is the only skull material the
	 * arena zones carry, but the client code that consumes it sits in the
	 * TP3-VM-encrypted region, so the field that selects it cannot be read
	 * statically. Register the material in the head-icon bank and publish two
	 * probe dvars the worker honours:
	 *   zarena_elite_icon     0 = off, 1..16 -> head-icon index 0..15
	 *   zarena_elite_compass  0 = off, 1..8  -> compass class 0..7
	 * Both are written as 0 here, which is the exact pre-probe behaviour. */
	skull = precacheHeadIcon( "zombie_skull_icon" );
	SetDvar( "zarena_elite_icon", 0 );
	SetDvar( "zarena_elite_compass", 0 );
	/* The head-icon sweep proved 0x090 is not the minimap ping source, so the
	 * elite head-icon stamp is parked at 0 while the class sweep runs. */
	SetDvar( "zarena_elite_skull", 0 );
	/* ELITE PING FLAG. The client's ping selector (0x51A4A3) picks
	 * compassping_jugg_enemy_mp -- the skull -- when bit 18 of the entity flag
	 * word is set. The frame builder marks the elite bodies with it. */
	SetDvar( "zarena_elite_flag", 0 );
	level thread elite_icon_sweep();
	if ( isDefined( skull ) )
	{
		level.zarena_skull_headicon = skull;
		codolprintln( "CoDOL zarena elite probe: zombie_skull_icon head-icon index=" + skull );
	}
	else
		codolprintln( "CoDOL zarena elite probe: zombie_skull_icon registered (no index returned)" );

	if ( codol_isModelMounted( "za_island_goliath_heavy_tourist" ) )
		level.zarena_heavy_spawner = spawnActorSpawner( "actor_zombie_juggernaut", ( 0, 0, 0 ) );
	level.zarena_suicide_spawner = spawnActorSpawner( "actor_zombie_juggernaut_melee", ( 0, 0, 0 ) );
	set_enemy_spawner_team( level.zarena_suicide_spawner );

	/* THE TWO ARMED GOLIATH BODIES. The island ships both, and each one carries
	 * its own weapon: za_island_goliath_cannon_pirate fires the cannonball
	 * (ncs_wep_level: cannonball_grenade_mp / cannonball_grenade_cannon_mp) and
	 * c_zom_goliath_melee_beach_sign swings the beach sign
	 * (zombie_goliath_melee_mp). Precache both here; setModel after the level
	 * runs would raise "model not precached". */
	if ( codol_isModelMounted( "za_island_goliath_cannon_pirate" ) )
		precacheModel( "za_island_goliath_cannon_pirate" );
	if ( codol_isModelMounted( "c_zom_goliath_melee_beach_sign" ) )
		precacheModel( "c_zom_goliath_melee_beach_sign" );
	if ( codol_isModelMounted( "za_island_goliath_pirateship_cannon" ) )
		precacheModel( "za_island_goliath_pirateship_cannon" );
	if ( codol_isModelMounted( "za_island_goliath_heavy_tourist" ) )
		precacheModel( "za_island_goliath_heavy_tourist" );
	/* FX paths taken verbatim from the island zone's own FX list: the stomp is
	 * maps/zombie_arena/fx_za_goliath_stomp, the smash and the cannon flash are
	 * zombie/island/fx_zi_*. A wrong path draws the client's red "Missing FX"
	 * plate, which is what the first attempt produced. */
	level.zarena_goliath_stomp_fx = loadFX( "maps/zombie_arena/fx_za_goliath_stomp" );
	level.zarena_goliath_smash_fx = loadFX( "zombie/island/fx_zi_heavy_smash" );
	level.zarena_goliath_flash_fx = loadFX( "zombie/island/fx_zi_cannon_flash" );
	level.zarena_cannonball_fx = loadFX( "zombie/island/fx_zi_cannonball_explosion" );
	level.zarena_cannonball_impact_fx = loadFX( "zombie/island/fx_zi_cannonball_impact" );

	/* THE KRAKEN SPAWNER. Retail authors actor_zombie_kaiju_boss as a spawner
	   (spawnflags 7) in the addon mapents; this builds the same template so
	   spawnActor has authored fields to duplicate. It appears only when the
	   engine loaded the kaiju species AND the boss model is mounted. */
	level.zarena_kaiju_spawner_ready = false;
	if ( codol_isModelMounted( "za_island_zombieboss_kaiju" ) )
	{
		level.zarena_kaiju_spawner = spawnActorSpawner( "actor_zombie_kaiju_boss", ( 0, 0, 0 ) );
		if ( isDefined( level.zarena_kaiju_spawner ) )
		{
			level.zarena_kaiju_spawner.targetname = "zarena_kaiju_spawner";
			set_enemy_spawner_team( level.zarena_kaiju_spawner );
			level.zarena_kaiju_spawner_ready = true;
			codolprintln( "CoDOL zarena PvE: kraken spawner ready" );
		}
		else
			codolprintln( "CoDOL zarena PvE: kraken species did not load; kaiju wave will abort" );
	}
	else
		codolprintln( "CoDOL zarena PvE: kraken model not mounted" );

	level.zarena_keg_blast_fx = loadFX( "zombie/island/fx_zi_powderkeg_explosion" );
	if ( isDefined( level.zarena_heavy_spawner ) )
	{
		level.zarena_heavy_spawner.targetname = "zarena_heavy_spawner";
		set_enemy_spawner_team( level.zarena_heavy_spawner );
		codolprintln( "CoDOL zarena PvE: heavy spawner ready" );
	}
	else
		codolprintln( "CoDOL zarena PvE: island giant unavailable; heavy rows cannot spawn" );

	level.zarena_pve_ready = true;
	codolprintln( "CoDOL zarena PvE: zombie spawner ready" );

	/* OFFICIAL BOSS BAR CHANNEL (3448/3449). Fresh-match zeroes go out here,
	 * before any owner exists; the Kraken publishes through the same module. */
	maps\mp\gametypes\_zarena_boss_hud::init();
	level.zarena_arena_hud_owner = undefined;
}

/* The aiweapon every zombie needs before melee() will do anything.
   `zombie_melee` ships in common_gametype_zm, which a zarena match does NOT
   mount; `dog_bite` is the melee-shaped WeaponDef the arena zone itself
   carries (ncs_wep_common_gametype_zombie_arena). The zm-only names are kept
   as fallbacks so the same module still works if a zm zone is mounted. */
set_enemy_spawner_team( spawner )
{
	if ( isDefined( spawner ) )
		spawner setSpawnerTeam( "axis" );
}

resolve_melee_weapon()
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
			codolprintln( "CoDOL zarena PvE: zombie melee weapon " + candidates[ i ] );
			return candidates[ i ];
		}
	}

	codolprintln( "CoDOL zarena PvE: no zombie melee WeaponDef is present; zombies cannot damage anyone" );
	return undefined;
}

/* --------------------------------------------------------------- regions */

pve_is_coliseum()
{
	return getDvar( "mapname" ) == "za_coliseum";
}

region_for_wave( wave )
{
	if ( pve_is_coliseum() )
		return "beach";
	if ( wave <= 4 )
		return "beach";
	if ( wave <= 8 )
		return "jungle";
	if ( wave <= 12 )
		return "cavern";
	if ( wave <= 16 )
		return "fortress";
	return "final_beach";
}

publish_region( wave )
{
	region = region_for_wave( wave );
	if ( region == level.zarena_region )
		return;
	level.zarena_region = region;
	SetDvar( "ui_zarena_region", region );
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) )
			players[ i ] setClientDvar( "ui_zarena_region", region );
	}
	codolprintln( "CoDOL zarena region: " + region + " at wave " + wave );
}

/* ------------------------------------------------------------ spawn sites */

/* The island's authored fixed entrance coordinates. These are copied from
 * zarena_addon_za_island.ff.zone's script_struct rows at build time because
 * the addon entities are not included in the server's level.struct load (the
 * live server reports 115 main-map structs and zero of these tags). */
coliseum_spawn_points()
{
	/* The coliseum's six perimeter lanes are opened by its own arena module;
	 * without that module the shared PvE loop places the horde on the arena
	 * floor ring around the centre instead of behind closed lane panels. */
	points = [];
	points[ points.size ] = ( 504, 0, 220 );
	points[ points.size ] = ( -664, 0, 220 );
	points[ points.size ] = ( 216, 664, 220 );
	points[ points.size ] = ( 216, -680, 220 );
	points[ points.size ] = ( -520, -216, 220 );
	points[ points.size ] = ( 504, 368, 220 );
	points[ points.size ] = ( 368, -528, 220 );
	points[ points.size ] = ( -368, 360, 220 );
	points[ points.size ] = ( 648, 216, 220 );
	points[ points.size ] = ( 104, 512, 220 );
	points[ points.size ] = ( 104, -528, 220 );
	points[ points.size ] = ( -520, 216, 220 );
	codolprintln( "CoDOL zarena PvE: coliseum arena spawn ring " + points.size );
	return points;
}

fixed_spawn_points()
{
	if ( pve_is_coliseum() )
		return coliseum_spawn_points();

	/* THE SPAWN LANES. The map authors its enemy entrances as
	 * `info_volume_zaspawnroom` volumes tagged script_noteworthy lane_N, one
	 * set per region. These are the authored "zombies come from here" points,
	 * and the beach set is where they walk out of the sea: lane_7 sits at
	 * (-11032, -456, -92), i.e. below sea level off the west shore, and
	 * lane_4 at (-11068, -1264, 16) is the surf line.
	 *
	 * The earlier build used only the script_struct entrance coordinates,
	 * which put every spawn in the island interior -- reported as "在地图中央
	 * 的丧尸应该是从海里走上来的 并不是刷在地图中间的". spawn_candidates()
	 * prefers this list and only falls back to the interior structs when no
	 * lane point is on the player's nav component. */
	points = fixed_lane_points();
	interior = fixed_interior_points();
	for ( i = 0; i < interior.size; i++ )
		points[ points.size ] = interior[ i ];
	return points;
}

/* The authored lane/beach entrance coordinates, exactly as the zone's
   info_volume_zaspawnroom volumes list them. */
fixed_lane_points()
{
	points = [];
	points[ points.size ] = ( -11032, -456, -92 );
	points[ points.size ] = ( -11068, -1264, 16 );
	points[ points.size ] = ( -10465, -1973, 44 );
	points[ points.size ] = ( -9104, -1540, 108 );
	points[ points.size ] = ( -8464, -1740, 108 );
	points[ points.size ] = ( -8544, 976, 108 );
	points[ points.size ] = ( -7848, 1064, 340 );
	points[ points.size ] = ( -6488, 48, 424 );
	points[ points.size ] = ( -6112, -472, 444 );
	points[ points.size ] = ( -6480, 48, 664 );
	points[ points.size ] = ( -6112, -472, 664 );
	points[ points.size ] = ( -6256, 560, 504 );
	points[ points.size ] = ( -5856, -1636, 504 );
	points[ points.size ] = ( -6040, 1180, 504 );
	points[ points.size ] = ( -4420, 1072, 680 );
	points[ points.size ] = ( -3580, 1008, 688 );
	points[ points.size ] = ( -2620, -736, 688 );
	points[ points.size ] = ( -4644, -784, 688 );
	points[ points.size ] = ( -3772, -1868, 580 );
	points[ points.size ] = ( -1596, -852, 620 );
	points[ points.size ] = ( -1556, 196, 716 );
	points[ points.size ] = ( -1000, -556, 716 );
	points[ points.size ] = ( -1000, -1108, 716 );
	points[ points.size ] = ( -1636, -1784, 716 );
	points[ points.size ] = ( -2332, -664, 672 );
	return points;
}

/* The authored script_struct entrances, kept as the interior fallback. */
fixed_interior_points()
{
	points = [];
	points[ points.size ] = ( -9148, -1544.6, 106 );
	points[ points.size ] = ( -8272, -1554.6, 152 );
	points[ points.size ] = ( -8480, 1071.4, 130 );
	points[ points.size ] = ( -9093.5, 1495.4, 82.5 );
	points[ points.size ] = ( -6357.5, 1383.4, 594.5 );
	points[ points.size ] = ( -1031.4, -549.5, 386.5 );
	points[ points.size ] = ( -7736, 1076.9, 449 );
	points[ points.size ] = ( -5706.5, -1863.4, 562.5 );
	points[ points.size ] = ( -999.4, -1077.5, 418.5 );
	points[ points.size ] = ( -4471.4, 1130.5, 658.5 );
	points[ points.size ] = ( -3591.4, 1018.5, 658.5 );
	points[ points.size ] = ( -4714.5, -807.4, 642.5 );
	points[ points.size ] = ( -2650.5, -727.4, 642.5 );
	points[ points.size ] = ( -1506.5, -1831.4, 674.5 );
	points[ points.size ] = ( -1496, 220.9, 674.5 );
	points[ points.size ] = ( -2375.4, -800, 634.5 );

	points[ points.size ] = ( -5702, -668, 631.6 );
	points[ points.size ] = ( -5874, -772, 661.1 );
	points[ points.size ] = ( -7096, 696, 536.9 );
	points[ points.size ] = ( -7040, 816, 526.5 );
	points[ points.size ] = ( -6588, 4, 760.7 );
	points[ points.size ] = ( -6588, 120, 754 );
	points[ points.size ] = ( -6042, -334, 732 );
	points[ points.size ] = ( -6416, 504, 824 );
	points[ points.size ] = ( -5148, 352, 876 );
	points[ points.size ] = ( -6416, 928, 732 );
	points[ points.size ] = ( -6128, 724, 604 );
	points[ points.size ] = ( -6544, 948, 800 );
	points[ points.size ] = ( -5308, 820, 824 );
	points[ points.size ] = ( -6376, 124, 762.9 );
	points[ points.size ] = ( -7040, 8, 518 );
	points[ points.size ] = ( -6276, -476, 528 );
	points[ points.size ] = ( -5668, -608, 623.5 );
	points[ points.size ] = ( -6278, -328, 528 );
	points[ points.size ] = ( -5164, 420, 788 );
	points[ points.size ] = ( -5180, 40, 728 );
	points[ points.size ] = ( -5148, -28, 1042 );
	points[ points.size ] = ( -5160, -220, 752 );
	points[ points.size ] = ( -5196, 644, 712 );
	points[ points.size ] = ( -5368, 864, 764 );
	points[ points.size ] = ( -5444, 920, 880 );
	points[ points.size ] = ( -5648, -1236, 764 );
	points[ points.size ] = ( -5552, -1036, 740 );
	points[ points.size ] = ( -6476, -92, 735.3 );
	points[ points.size ] = ( -6584, -96, 788.1 );
	points[ points.size ] = ( -6368, 200, 796.9 );
	points[ points.size ] = ( -6504, 200, 759.9 );
	points[ points.size ] = ( -6376, 8, 770.5 );
	points[ points.size ] = ( -6200, -1180, 579.9 );
	points[ points.size ] = ( -6320, -1196, 605.8 );
	points[ points.size ] = ( -6648, -1020, 651.4 );
	points[ points.size ] = ( -6784, -888, 563.4 );
	points[ points.size ] = ( -6832, -792, 715.4 );
	points[ points.size ] = ( -6960, -728, 831.4 );
	points[ points.size ] = ( -7000, -640, 767.4 );
	points[ points.size ] = ( -6976, 200, 627.4 );
	points[ points.size ] = ( -6976, 280, 635.4 );
	points[ points.size ] = ( -6968, 368, 651.4 );
	points[ points.size ] = ( -6138, -338, 732 );

	points[ points.size ] = ( -9336, 48, 51.6 );
	points[ points.size ] = ( -9312, 0, 53.3 );
	points[ points.size ] = ( -9336, -40, 47.3 );
	points[ points.size ] = ( -9280, -56, 55.1 );
	points[ points.size ] = ( -510.9, -805.1, 696 );
	points[ points.size ] = ( -475.3, -845.3, 696 );
	points[ points.size ] = ( -488.1, -890.1, 696 );
	points[ points.size ] = ( -429.9, -891.1, 696 );
	points[ points.size ] = ( -5369.8, 66.5, 496.4 );
	points[ points.size ] = ( -5393.8, 114.5, 491.9 );
	points[ points.size ] = ( -5369.8, 154.5, 495.3 );
	points[ points.size ] = ( -5425.8, 170.5, 486.4 );
	points[ points.size ] = ( -2889.8, 106.5, 618 );
	points[ points.size ] = ( -2913.8, 154.5, 619.8 );
	points[ points.size ] = ( -2889.8, 194.5, 618 );
	points[ points.size ] = ( -2945.8, 210.5, 622.3 );
	return points;
}

/* Reachable spawn candidates.
 *
 * The island's authored spawn coordinates are spread over the whole level, but
 * the native waypoint graph this server builds from the map's 1391 node_pathnode
 * entities is NOT one connected piece. The live log measures it exactly:
 *
 *   CoDOL waypoint graph: ... 6 components (main 467 nodes, 924 off it)
 *   CoDOL actor: ent 300 route context: ... start_component=4 goal_component=0
 *   CoDOL actor: ent 301 route context: ... start_component=3 goal_component=0
 *   CoDOL actor: ent 300 route FAILED (no path between nearest nodes) x28 ...
 *
 * The player stands on the main component (0), so an actor spawned on
 * component 1/3/4 can never path to it: the route fails, the actor is left
 * standing, and the physics pass then reports it as embedded (phys ok 0,
 * rej 20, startsolid 1) because those authored points sit inside geometry the
 * actor hull cannot occupy. That is the whole of "zombies spawn in the wrong
 * place and never chase".
 *
 * codol_navcomponent( origin ) returns the component of the nearest waypoint
 * within 256 units, or -1 when the origin is off the graph entirely
 * (codol_script_zm_compat.c CODOL_Scr_ZmNavComponent). Filtering the authored
 * list to the component the PLAYER is standing on keeps the authored
 * coordinates -- which is what the user asked for -- while guaranteeing the
 * actor can actually reach the fight. */
spawn_candidates()
{
	points = fixed_spawn_points();
	if ( level.zarena_region != "beach" && level.zarena_region != "final_beach" )
	{
		local_points = [];
		for ( i = 0; i < points.size; i++ )
		{
			x = points[ i ][ 0 ];
			if ( ( level.zarena_region == "jungle" && x > -7500 && x < -4800 ) ||
			     ( level.zarena_region == "cavern" && x >= -4800 && x < -2400 ) ||
			     ( level.zarena_region == "fortress" && x >= -2400 ) )
				local_points[ local_points.size ] = points[ i ];
		}
		points = local_points;
	}

	/* The player's component is the only one an enemy may be placed on. With
	 * no player yet (wave 1 starts before the first spawn completes) fall
	 * back to the component the insertion pods sit in, which is where the
	 * player will be. */
	anchor = undefined;
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) && isAlive( players[ i ] ) )
		{
			anchor = players[ i ].origin;
			break;
		}
	}
	if ( !isDefined( anchor ) )
	{
		pods = get_pod_surface_positions();
		anchor = pods[ 0 ];
	}
	component = codol_navcomponent( anchor );
	if ( component < 0 )
	{
		/* Off the graph: keep the authored list rather than drop everything.
		 * The actor layer still reports the failure per entity. */
		codolprintln( "CoDOL zarena PvE: " + points.size + " fixed spawn candidates (player off the nav graph)" );
		return points;
	}

	reachable = [];
	rejected = 0;
	for ( i = 0; i < points.size; i++ )
	{
		if ( codol_navcomponent( points[ i ] ) == component )
			reachable[ reachable.size ] = points[ i ];
		else
			rejected = rejected + 1;
	}
	if ( reachable.size < 1 )
	{
		codolprintln( "CoDOL zarena PvE: no fixed spawn point on nav component " + component + "; using the authored list" );
		return points;
	}

	/* PREFER THE LANE ENTRANCES. The reachable set mixes the authored lane
	 * rooms (including the beach/sea entrances) with the interior
	 * script_struct fallbacks; picking uniformly over both is what still
	 * dropped zombies in the map centre. When any lane point is on the
	 * player's component the interior points are only a fallback for a lane
	 * point that fails its own floor trace. */
	lane_points = fixed_lane_points();
	lane_reachable = [];
	for ( i = 0; i < reachable.size; i++ )
	{
		for ( j = 0; j < lane_points.size; j++ )
		{
			if ( reachable[ i ][ 0 ] == lane_points[ j ][ 0 ] &&
			     reachable[ i ][ 1 ] == lane_points[ j ][ 1 ] &&
			     reachable[ i ][ 2 ] == lane_points[ j ][ 2 ] )
			{
				lane_reachable[ lane_reachable.size ] = reachable[ i ];
				break;
			}
		}
	}
	codolprintln( "CoDOL zarena PvE: " + reachable.size + " of " + points.size + " fixed spawn candidates on nav component " + component + " (" + rejected + " on other components), " + lane_reachable.size + " lane entrances" );
	if ( lane_reachable.size > 0 && level.zarena_region != "fortress" )
		return lane_reachable;
	if ( level.zarena_region != "fortress" )
		return reachable;

	/* Keep authored interior points after the preferred fortress entrances. */
	for ( i = 0; i < reachable.size; i++ )
	{
		is_lane = false;
		for ( j = 0; j < lane_reachable.size; j++ )
		{
			if ( reachable[ i ] == lane_reachable[ j ] )
				is_lane = true;
		}
		if ( !is_lane )
			lane_reachable[ lane_reachable.size ] = reachable[ i ];
	}
	return lane_reachable;
}

/* A spawn point is usable when there is walkable floor under it.
 *
 * canspawn() is the PLAYER spawn validator: it traces a 30x30x70 humanoid box
 * against the point and reports allsolid (codol_script_native_batch2.c:75).
 * The map's torch nodes are wall-mounted models, so their origin is inside
 * geometry and canspawn rejects every one of them -- which is exactly the
 * "no valid spawn origin" abort in the live log. An actor only needs floor,
 * so this traces down from well above the node and lands the actor on the
 * first walkable surface instead. */
pick_spawn_origin( points, species, rejected_flyer_origins )
{
	if ( !isDefined( points ) || points.size < 1 )
	{
		codolprintln( "CoDOL zarena PvE: spawn candidate list is empty" );
		return undefined;
	}
	/* THE BEACH MARCH PICKS ITS OWN WAY. Waves 14-16 carry outer-shoreline
	 * lanes (sea level, off the fort nav island); the fortress branch's narrow
	 * trace band, canSpawn and same-component gate reject every one of them,
	 * which aborted the whole wave after 15 s of "no usable floor". They take
	 * the ordinary trace path instead. */
	flyer = isDefined( species ) && species == "bugger";
	fortress = level.zarena_region == "fortress" && ( flyer || !beach_wave( level.zarena_current_wave ) );
	limit = 16;
	lane_count = 0;
	if ( fortress )
	{
		limit = points.size;
		lanes = fixed_lane_points();
		// spawn_candidates puts authored entrances before interior fallbacks.
		for ( i = 0; i < points.size; i++ )
		{
			is_lane = false;
			for ( j = 0; j < lanes.size; j++ )
			{
				if ( points[ i ] == lanes[ j ] )
				{
					is_lane = true;
					break;
				}
			}
			if ( !is_lane )
				break;
			lane_count++;
		}
		if ( !isDefined( level.zarena_fortress_lane_cursor ) )
			level.zarena_fortress_lane_cursor = 0;
	}
	for ( attempt = 0; attempt < limit; attempt++ )
	{
		index = attempt;
		if ( fortress )
		{
			if ( attempt < lane_count )
				index = ( level.zarena_fortress_lane_cursor + attempt ) % lane_count;
			base = points[ index ];
			if ( base == ( -2332, -664, 672 ) || base == ( -1000, -1108, 716 ) )
				continue;
			top = base + ( 0, 0, 24 );
			bottom = base - ( 0, 0, 96 );
		}
		/* GSC compares types: a call outside the march waves (the Kraken's dog
		 * summons runs during the boss wave) leaves this flag undefined, and
		 * `undefined && ...` aborts the whole picker. Guard before reading. */
		else if ( isDefined( level.zarena_march_lane_rotate ) && level.zarena_march_lane_rotate &&
		          points.size > 1 )
		{
			/* THE THREE PASSAGES TAKE EQUAL SHARES. Each body advances a shared
			 * cursor, so successive spawns cycle lane 0, 1, 2, 0, 1, 2 ... and
			 * the horde arrives through all three passages in equal numbers
			 * instead of clustering on whichever the RNG picked. The index is
			 * published so the march can send each body through its own hole. */
			if ( !isDefined( level.zarena_march_lane_cursor ) )
				level.zarena_march_lane_cursor = 0;
			index = level.zarena_march_lane_cursor % points.size;
			level.zarena_march_lane_cursor = index + 1;
			level.zarena_march_lane_current = index;
			base = points[ index ];
			top = base + ( 0, 0, 160 );
			bottom = base - ( 0, 0, 320 );
		}
		else
		{
			base = points[ randomInt( points.size ) ];
			top = base + ( 0, 0, 160 );
			bottom = base - ( 0, 0, 320 );
		}
		trace = bulletTrace( top, bottom, false, undefined );
		if ( !isDefined( trace ) )
		{
			codolprintln( "CoDOL zarena PvE: trace undefined at " + base );
			continue;
		}
		if ( trace[ "fraction" ] >= 1 )
		{
			codolprintln( "CoDOL zarena PvE: no floor under " + base );
			continue;
		}
		if ( trace[ "normal" ][ 2 ] < 0.5 )
		{
			codolprintln( "CoDOL zarena PvE: steep floor under " + base );
			continue;
		}
		origin = trace[ "position" ] + ( 0, 0, 8 );
		/* THE POINT MUST BE FREE. The authored entrance coordinates include
		 * points inside rock (the cavern set especially); an actor spawned on
		 * one is embedded, cannot path, and the wave waits out its 180 s
		 * failsafe -- the user's "第10波有一只丧尸卡在墙里". The MARCH WAVES are
		 * exempt: their landings are the fort's own sand, where the passage
		 * mouths are narrow enough that canSpawn (a 30x30x70 humanoid box)
		 * refuses them, and a body only needs floor to walk out of a gap. */
		if ( !fortress && level.zarena_region != "beach" && level.zarena_region != "final_beach" &&
		     !beach_wave( level.zarena_current_wave ) )
		{
			if ( !canSpawn( origin ) )
			{
				codolprintln( "CoDOL zarena PvE: spawn blocked at " + origin + " from " + base );
				continue;
			}
		}
		if ( fortress )
		{
			/* A ray-prefiltered lane can still reject the real actor hull.
			 * Do not keep rotating through those same lanes forever: during this
			 * one flyer spawn request, continue to the remaining authored points. */
			if ( isDefined( species ) && species == "bugger" && isDefined( rejected_flyer_origins ) )
			{
				rejected = false;
				for ( failure = 0; failure < rejected_flyer_origins.size; failure++ )
				{
					if ( distanceSquared( origin, rejected_flyer_origins[ failure ] ) < 1 )
					{
						rejected = true;
						break;
					}
				}
				if ( rejected )
					continue;
			}
			if ( !canSpawn( origin ) )
			{
				codolprintln( "CoDOL zarena PvE: fortress entrance blocked at " + origin );
				continue;
			}
			anchor = closest_player( origin );
			component = codol_navcomponent( origin );
			if ( isDefined( anchor ) && component != codol_navcomponent( anchor.origin ) )
			{
				codolprintln( "CoDOL zarena PvE: fortress entrance unreachable at " + origin );
				continue;
			}
			// A ground-valid entrance may have no airborne route. Keep looking
			// through the same authored list before advancing the lane cursor.
			if ( isDefined( species ) && species == "bugger" &&
			     getDvarInt( "zarena_bat_probe", 0 ) != 1 )
			{
				flight = maps\mp\animscripts\zarena_bugger::fortress_route( origin );
				if ( flight.size < 2 )
					continue;
			}
			if ( index < lane_count )
				level.zarena_fortress_lane_cursor = ( index + 1 ) % lane_count;
			codolprintln( "CoDOL zarena PvE: fortress spawn from " + base + " at " + origin );
		}
		return origin;
	}
	codolprintln( "CoDOL zarena PvE: no usable floor among " + points.size + " candidates" );
	return undefined;
}

/* ------------------------------------------------------- defense staging */

/* THE FORTRESS DEFENSE WAVE. The retail fortress wave is not streamed in from
 * the entrances: the squad arrives with the horde already standing around the
 * fort, the ready window holds the squad, and clearing that roster ends the
 * wave. */
defense_wave( wave )
{
	return wave == 13;
}

/* THE MAP'S OWN NODES. The minimap outline is not a placeable coordinate set,
 * and every earlier guess (footprint grid, interior rows, the six mouths) put
 * bodies off the outline or stacked on a door. The only coordinates the map
 * itself guarantees are its authored nav nodes, so `codol_navnode` draws from
 * the whole fortress component and the filter keeps the squad's floor level.
 * Random draws spread the horde across the fort; duplicates are the expected
 * case, so the loop keeps drawing until enough distinct nodes survive the
 * 64-unit spacing. */
defense_points()
{
	anchor = closest_player( ( -2068.2, 323.8, 631.7 ) );
	if ( !isDefined( anchor ) )
		return [];
	reference_z = anchor.origin[ 2 ];
	component = codol_navcomponent( anchor.origin );

	points = [];
	for ( i = 0; i < 900 && points.size < 120; i++ )
	{
		node = codol_navnode( anchor.origin, 6000 );
		if ( !isDefined( node ) )
			break;
		if ( abs( node[ 2 ] - reference_z ) > 110 )
			continue;
		dup = false;
		for ( j = 0; j < points.size; j++ )
		{
			if ( distanceSquared( points[ j ], node ) < 64 * 64 )
			{
				dup = true;
				break;
			}
		}
		if ( dup )
			continue;
		points[ points.size ] = node;
	}
	codolprintln( "CoDOL zarena PvE: defense anchors " + points.size + " nav nodes (component " + component + ")" );
	return points;
}

/* The six fortress mouths, kept as a fallback in case the pathnodes are not
 * spawned as script-visible entities on this map build. */
defense_mouths()
{
	points = [];
	lanes = fixed_lane_points();
	for ( i = 0; i < lanes.size; i++ )
	{
		if ( lanes[ i ][ 0 ] >= -2400 )
			points[ points.size ] = lanes[ i ];
	}
	return points;
}

/* A validated standing spot for the defense roster.
 *
 * A pathnode is already a walkable map position, so the jitter is tiny (the
 * point is only there to keep two bodies off the exact same coordinate) and
 * the trace snaps it to the local floor. Separation 64 keeps the horde from
 * stacking. THE FLOOR GATE is what keeps a body out of the walls: the nav
 * component test alone answers yes for a rooftop 160 units above the fort
 * floor (the nearest ground node is still inside its 256-unit snap radius),
 * which is how two of the first nav-placed bodies ended up standing on a
 * canopy and had to be rescued back to the mouths. */
defense_origin( points, reference_z, prefer_far )
{
	if ( !isDefined( points ) || points.size < 1 )
		return undefined;

	base = points[ randomInt( points.size ) ];
	/* THE 胖子 DOES NOT STAND IN THE SQUAD'S LAP. Wave 13's specials used the
	 * same random anchor as the grunts, so a cannon heavy could open the wave a
	 * few hundred units away ("13局开局海盗胖子不要刷在玩家附近 离远点"). When
	 * the caller asks for it, take the anchor FARTHEST from the squad instead of
	 * a random one, skipping anchors another body already holds. */
	if ( isDefined( prefer_far ) && prefer_far )
	{
		best_score = -1;
		players = getPlayers();
		for ( i = 0; i < points.size; i++ )
		{
			taken = false;
			if ( isDefined( level.zarena_defense_used ) )
			{
				for ( j = 0; j < level.zarena_defense_used.size; j++ )
				{
					if ( distanceSquared( points[ i ], level.zarena_defense_used[ j ] ) < 160 * 160 )
					{
						taken = true;
						break;
					}
				}
			}
			if ( taken )
				continue;
			score = 0;
			for ( j = 0; j < players.size; j++ )
			{
				if ( isDefined( players[ j ] ) && isAlive( players[ j ] ) )
					score = score + distanceSquared( points[ i ], players[ j ].origin );
			}
			if ( score > best_score )
			{
				best_score = score;
				base = points[ i ];
			}
		}
	}
	angle = randomInt( 360 );
	radius = randomInt( 48 );
	offset = ( cos( angle ) * radius, sin( angle ) * radius, 0 );

	top = ( base[ 0 ], base[ 1 ], base[ 2 ] + 160 ) + offset;
	bottom = ( base[ 0 ], base[ 1 ], base[ 2 ] - 200 ) + offset;
	trace = bulletTrace( top, bottom, false, undefined );
	if ( !isDefined( trace ) || trace[ "fraction" ] >= 1 || trace[ "normal" ][ 2 ] < 0.6 )
		return undefined;
	origin = trace[ "position" ] + ( 0, 0, 8 );
	if ( abs( origin[ 2 ] - reference_z ) > 110 )
		return undefined;
	if ( !canSpawn( origin ) )
		return undefined;

	component = codol_navcomponent( origin );
	if ( component < 0 )
		return undefined;
	anchor = closest_player( origin );
	if ( isDefined( anchor ) && component != codol_navcomponent( anchor.origin ) )
		return undefined;

	/* THE RESPAWN SAFE ZONE. The squad lands mid-fort, and a body placed next
	 * to that landing point spawns on top of the player -- the whole team got
	 * pinned in place by a heavy standing in the respawn bubble. Keep a
	 * 400-unit clear ring around every living player. */
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) && isAlive( players[ i ] ) &&
		     distanceSquared( players[ i ].origin, origin ) < 400 * 400 )
			return undefined;
	}

	/* Keep bodies apart: two actors inside one 64-unit circle read as a stack. */
	if ( isDefined( level.zarena_defense_used ) )
	{
		for ( i = 0; i < level.zarena_defense_used.size; i++ )
		{
			if ( distanceSquared( level.zarena_defense_used[ i ], origin ) < 64 * 64 )
				return undefined;
		}
	}
	return origin;
}

/* Places the whole defense roster inside the fortress before the ready window
 * opens. The actors are frozen (ignoreall, no pursuit thread) until
 * release_defense_wave, so the countdown holds both sides. */
stage_defense_wave( wave, total )
{
	if ( !defense_wave( wave ) || !level.zarena_pve_ready )
		return false;
	if ( isDefined( level.zarena_staged_wave ) )
		return false;

	level.zarena_staged_wave = wave;
	level.zarena_staged = [];
	level.zarena_target_total = total;
	level.zarena_killed = 0;
	level.zarena_spawned = 0;
	level.zarena_alive = 0;
	level.zarena_enemies = [];
	level.zarena_stage_special = 0;
	level.zarena_stage_grunt = 0;

	/* The field comes first: the horde stands spread across the fort, not on
	 * the two entrances the streaming picker is limited to. */
	level.zarena_defense_used = [];
	points = defense_points();
	if ( points.size < 8 )
	{
		codolprintln( "CoDOL zarena PvE: defense anchors too few (" + points.size + "); falling back to the mouth rows" );
		points = defense_mouths();
	}
	/* The floor gate inside defense_origin measures against the squad's level;
	 * the mouths fallback needs the same reference to stay on the fort floor. */
	reference_z = 650;
	anchor = closest_player( ( -2068.2, 323.8, 631.7 ) );
	if ( isDefined( anchor ) )
		reference_z = anchor.origin[ 2 ];
	spawned = 0;
	attempt = 0;
	/* Wave 13's authored special is the cannon 胖子, and it is staged FIRST. It
	 * is the one body that must not start the siege inside the squad's bubble. */
	specials = maps\mp\gametypes\_zarena_waves::wave_specials( wave );
	/* Randomised placement means a rejection costs one slot, not the attempt
	 * budget, so the loop retries until the roster is full or the anchors are
	 * exhausted. */
	limit = total * 40;
	while ( spawned < total && attempt < limit && !level.gameEnded )
	{
		attempt++;
		elite_anchor = false;
		if ( level.zarena_stage_special < specials.size )
		{
			if ( species_for_token( specials[ level.zarena_stage_special ] ) == "heavy" )
				elite_anchor = true;
		}
		origin = defense_origin( points, reference_z, elite_anchor );
		if ( !isDefined( origin ) )
			continue;
		if ( !isDefined( stage_one( wave, origin ) ) )
			continue;
		level.zarena_defense_used[ level.zarena_defense_used.size ] = origin;
		spawned++;
	}
	level.zarena_defense_used = undefined;

	level.zarena_target_total = spawned;
	codolprintln( "CoDOL zarena PvE: defense wave " + wave + " staged " + spawned + " of " + total +
		" inside " + level.zarena_region );
	return spawned > 0;
}

stage_one( wave, origin )
{
	specials = maps\mp\gametypes\_zarena_waves::wave_specials( wave );
	elite = level.zarena_stage_special < specials.size;
	species = grunt_species( wave, level.zarena_stage_grunt );
	health = health_for_wave( wave );
	actor_health = health;
	if ( elite )
	{
		species = species_for_token( specials[ level.zarena_stage_special ] );
		actor_health = health * 3;
	}

	ai = spawn_enemy( origin, actor_health, species, "walk", true, false );
	if ( !isDefined( ai ) )
		return undefined;

	if ( elite )
	{
		mark_elite( ai, species, wave, actor_health );
		level.zarena_stage_special = level.zarena_stage_special + 1;
	}
	else
		level.zarena_stage_grunt = level.zarena_stage_grunt + 1;
	return ai;
}

/* Unfreezes the staged roster. The wave identity stays set: run_wave still
 * has to know the roster was staged so it does not reset the counters or
 * stream a second batch in. */
release_defense_wave()
{
	/* THE ROSTER IS FOUND BY TARGETNAME, NOT ONLY BY THE ARRAY. The staged
	 * actors were kept in `level.zarena_staged`, but the sweep has to work even
	 * when that array no longer holds them: 32 bodies were left with ignoreall
	 * set and stood frozen for the rest of the match ("some bodies just do not
	 * move"). GSC passes arrays by value, so an append made in another frame
	 * does not survive here. Every arena enemy wears this targetname. */
	released = 0;
	frozen = getEntArray( "zarena_enemy", "targetname" );
	elites = getEntArray( "zarena_skill_special", "targetname" );
	for ( i = 0; i < elites.size; i++ )
		frozen[ frozen.size ] = elites[ i ];
	for ( i = 0; i < frozen.size; i++ )
	{
		ai = frozen[ i ];
		if ( !isDefined( ai ) )
			continue;
		if ( !isDefined( ai.health ) || ai.health <= 0 )
			continue;
		if ( !isDefined( ai.ignoreall ) || !ai.ignoreall )
			continue;
		ai.ignoreall = false;
		ai thread chase_player();
		released++;
	}
	if ( isDefined( level.zarena_staged ) )
	{
		for ( i = 0; i < level.zarena_staged.size; i++ )
		{
			ai = level.zarena_staged[ i ];
			if ( !isDefined( ai ) )
				continue;
			if ( !isDefined( ai.health ) || ai.health <= 0 )
				continue;
			ai.ignoreall = false;
			ai thread chase_player();
			released++;
		}
	}
	level.zarena_staged = undefined;
	codolprintln( "CoDOL zarena PvE: defense roster released " + released );
}

/* The elite bookkeeping both spawn paths share: the skull/compass flag, the
 * one-per-species callout and the health line. The heavy health bar is owned
 * by spawn_enemy itself (every heavy gets one). */
mark_elite( ai, species, wave, actor_health )
{
	ai.zarena_is_elite = true;
	ai.targetname = "zarena_skill_special";
	codolprintln( "CoDOL zarena PvE: wave " + wave + " special " + species + " hp " + actor_health );
	if ( !isDefined( level.zarena_callout_species ) )
		level.zarena_callout_species = [];
	if ( !isDefined( level.zarena_callout_species[ species ] ) )
	{
		level.zarena_callout_species[ species ] = true;
		level thread maps\mp\gametypes\_zarena_announcer::spawn_callout( species );
	}
}

get_pod_surface_positions()
{
	if ( pve_is_coliseum() )
		return maps\mp\gametypes\_zarena::coliseum_start_positions();
	pods = [];
	pods[ 0 ] = ( -8832, -130, 140 );
	pods[ 1 ] = ( -8704, 30, 140 );
	pods[ 2 ] = ( -8576, -130, 140 );
	pods[ 3 ] = ( -8704, -290, 140 );
	return pods;
}

/* ---------------------------------------------------------------- actors */

/* Per-wave enemy health. The island ships an authored ladder (150, 175, 200,
   200, 200, 225 ... 300 at wave 17); the earlier build derived it instead
   (start + 25/wave, x1.12 past wave 10), which produced different numbers from
   wave 3 on. The schedule's own values are authoritative here. */
health_for_wave( wave )
{
	return maps\mp\gametypes\_zarena_waves::wave_health_total( level.zarena_difficulty, wave );
}

/* Composition token -> actor species. Only species with a loaded aitype are
   used; anything else falls back to the ordinary zombie. */
species_for_token( token )
{
	if ( isSubStr( token, "Crab" ) )
		return "crab";
	if ( isSubStr( token, "Bugger" ) )
		return "bugger";
	if ( isSubStr( token, "Dog" ) )
		return "dog";
	if ( isSubStr( token, "Heavy" ) )
		return "heavy";
	if ( isSubStr( token, "Keggernaut" ) )
		return "suicide";
	if ( isSubStr( token, "Cannoneer" ) )
		return "cannon";
	return "zombie";
}

spawn_enemy( origin, health, species, speed, frozen, march, admission )
{
	if ( !level.zarena_pve_ready )
		return undefined;

	/* The island species tables name crabs, flyers and dogs that the coliseum
	 * zone does not bind to the shared actor spawner. The arena's native
	 * zombie spawner is live here, so keep its ordinary actor body for every
	 * roster entry instead of dropping the whole wave on unavailable aitypes. */
	if ( pve_is_coliseum() )
		species = "zombie";

	flight = [];
	fortress_flyer = false;
	cavern_flyer = false;
	flight_origin = origin;
	if ( species == "bugger" )
	{
		/* Cave entries keep their authored routes. The package's wave16 also
		 * requires a fortress flyer, so that region validates a local airborne
		 * route from the selected authored ground entrance before spawning.
		 *
		 * zarena_bat_probe (default 0) still waives it, with a local circuit
		 * around the nearest player, for testing presentation on an early
		 * wave in any region. It used to default to 1, which put a bat in the
		 * player's face on wave 1 of every match; that was a test harness, not
		 * the arena's composition, so the default is now off. */
		probe = ( getDvarInt( "zarena_bat_probe", 0 ) == 1 );
		if ( !level.zarena_bugger_ready )
			return undefined;
		if ( level.zarena_region == "fortress" && !probe )
		{
			fortress_flyer = true;
			flight = maps\mp\animscripts\zarena_bugger::fortress_route( origin );
			if ( flight.size < 2 )
				return undefined;
		}
		else if ( level.zarena_region != "cavern" && !probe )
			return undefined;
		if ( probe && level.zarena_region != "cavern" )
		{
			/* The authored routes are cavern coordinates. Outside the cavern they
			 * would put the actor inside terrain and flight_leg would abort on the
			 * first bulletTrace, so build a short local circuit around the nearest
			 * player. Points must stay >= 2: fly() indexes points[1] and modulos
			 * by size-1. */
			anchor = maps\mp\gametypes\_zarena_pve::closest_player( origin );
			if ( isDefined( anchor ) && isDefined( anchor.origin ) )
			{
				base = anchor.origin + ( 0, 0, 140 );
				flight[ 0 ] = base + ( 220, 0, 90 );
				flight[ 1 ] = base + ( -220, 140, 60 );
				flight[ 2 ] = base + ( -220, -140, 60 );
			}
		}
		if ( flight.size < 2 )
			flight = maps\mp\animscripts\zarena_bugger::route( level.zarena_spawned );
		origin = flight[ 0 ];
		cavern_flyer = ( level.zarena_region == "cavern" );
		if ( probe )
			codolprintln( "CoDOL zarena BAT PROBE: bugger waived into region " + level.zarena_region + " at wave " + level.zarena_current_wave );
	}
	spawner = level.zarena_spawner;
	if ( species == "dog" )
	{
		if ( !isDefined( level.zarena_dog_spawner ) )
			return undefined;
		spawner = level.zarena_dog_spawner;
	}
	else if ( species == "heavy" )
	{
		if ( !isDefined( level.zarena_heavy_spawner ) )
			return undefined;
		spawner = level.zarena_heavy_spawner;
	}
	else if ( species == "crab" && !level.zarena_crab_model_ready )
		return undefined;
	else if ( ( species == "suicide" || species == "cannon" ) && isDefined( level.zarena_suicide_spawner ) )
		spawner = level.zarena_suicide_spawner;

	ai = spawner spawnActor();
	if ( !isDefined( ai ) )
		return undefined;

	ai hide();
	if ( !fortress_flyer )
		ai forceTeleport( origin, ( 0, randomInt( 360 ), 0 ) );
	ai.zarena_species = species;
		ai.targetname = "zarena_enemy";
		ai.is_zombie = true;
	/* Team comes from the spawner (set once in init via setSpawnerTeam);
	 * writing ai.team here would only touch a script field. */
	ai.maxhealth = health;
	ai.health = health;
	ai.ignoreSuppression = true;
	ai.suppressionThreshold = 1;
	ai.noDodgeMove = true;
	ai.disableArrivals = true;
	ai.disableExits = true;
	ai.grenadeawareness = 0;
	ai.badplaceawareness = 0;
	ai.dropweapon = false;
	ai.allowdeath = true;
	ai.ignoreall = false;
	ai.ignoreme = false;
	ai.meleeAttackDist = 64;
	ai.pathEnemyFightDist = 64;
	if ( isDefined( level.zarena_melee_weapon ) )
		ai.aiweapon = level.zarena_melee_weapon;

	/* THE RUN CYCLE. zombie_move.gsc reads current_run_anim() from
	 * self.run_combatanim / self.run_noncombatanim; without the pick below
	 * both are undefined, the move script holds its init pose forever and the
	 * actor physics log reads "anim none (tree ... has no infos) moved 0/s" --
	 * the "丧尸只会站在原地" report. zombie_init already created self.a and
	 * set animname "zombie" through the aitype chain; re-asserting the fields
	 * here is only insurance for a species row that skipped that path. */
	if ( !isDefined( ai.animname ) )
		ai.animname = "zombie";
	if ( !isDefined( ai.has_legs ) )
		ai.has_legs = true;
	ai thread maps\mp\gametypes\_zarena_anims::set_zombie_run_cycle( speed );

	/* Inland grunts use the same actor tree with a matched body and head. */
	if ( species == "tourist" || species == "pirate" )
		ai character\character_zm_zombie::set_family( species == "pirate" );
	else if ( species == "bugger" )
	{
		/* The flyer is TWO entities (see zarena_bugger.gsc): the visible one is
		 * a script_model wearing c_zom_parasite and its own pose, and this actor
		 * is the invisible brain/hitbox that flies and fires.
		 *
		 * The actor must therefore keep a HUMANOID model. Pairing the quadruped
		 * c_zom_parasite with this actor's generic_human tree is exactly what
		 * aborts the client with "25 j_spine4 <ent>" -- the client looks for a
		 * humanoid spine bone on a 124-bone quadruped. fly() hides this actor
		 * immediately and the prop carries the silhouette. */
		ai character\character_zm_zombie::set_family( false );
		ai.zarena_is_bugger = true;
		ai.allowpain = true;
	}
	else if ( species == "crab" )
	{
		ai detachAll();
		ai setModel( "za_island_crab_crawler" );
		ai.zarena_is_crab = true;
		ai.zarena_crab_next_burrow = getTime() + 6000;
	}
	else if ( species == "suicide" )
	{
		ai setModel( "za_island_powderkeg_pirate_fullbody" );
		ai.zarena_keggernaut = true;
	}
	else if ( species == "cannon" )
		ai setModel( "za_island_goliath_cannon_pirate" );
	else if ( species == "heavy" )
	{
		/* THE GOLIATH BODIES. The island ships two armed goliath models --
		 * c_zom_goliath_melee_beach_sign (the beach-sign bruiser) and
		 * za_island_goliath_cannon_pirate (the crew-served cannon) -- plus a
		 * plain tourist body. A heavy without an explicit model keeps the
		 * ordinary zombie body, which is "胖子模型缺少武器".
		 *
		 * GATED (zarena_goliath_model, default 0): a model swap onto the actor
		 * rig is the one change that can abort the CLIENT when the model's
		 * skeleton does not match the actor's anim tree (the parasite model did
		 * exactly that: "25 j_spine4"). Ship it off by default so the default
		 * build cannot regress, and turn it on with one dvar for the look test. */
		ai.zarena_is_heavy = true;
		/* THE TWO 胖子, AS THE PLAYER DESCRIBES THEM:
		 *   cannon -> za_island_goliath_cannon_pirate, the PIRATE goliath whose
		 *             cannon is part of the body (no attached prop, so nothing
		 *             clips through the chest);
		 *   melee  -> za_island_goliath_heavy_tourist, the fat tourist body, with
		 *             the beach sign (c_zom_goliath_melee_beach_sign) carried in
		 *             the right hand. The sign is a WEAPON PROP, not a body: used
		 *             as the actor model it renders as a floating sign with no
		 *             body ("拿路牌的胖子没有模型 只有路牌"). */
		if ( getDvarInt( "zarena_goliath_model", 1 ) == 1 )
		{
			/* NO detachAll HERE. detachAll was stripping the pirate goliath's own
			 * attached parts -- the cannon IS one of them -- which is why the
			 * cannon heavy stood there with no weapon ("海盗胖子没拿炮"). */
			forced = undefined;
			if ( isDefined( level.zarena_heavy_force_kind ) )
			{
				forced = level.zarena_heavy_force_kind;
				level.zarena_heavy_force_kind = undefined;
			}
			if ( !isDefined( forced ) )
			{
				forced = "melee";
				if ( randomInt( 2 ) == 0 )
					forced = "cannon";
			}
			if ( forced == "cannon" )
			{
				ai.zarena_heavy_kind = "cannon";
				if ( codol_isModelMounted( "za_island_goliath_cannon_pirate" ) )
					ai setModel( "za_island_goliath_cannon_pirate" );
				else if ( codol_isModelMounted( "za_island_goliath_heavy_tourist" ) )
					ai setModel( "za_island_goliath_heavy_tourist" );
			}
			else
			{
				ai.zarena_heavy_kind = "melee";
				if ( codol_isModelMounted( "za_island_goliath_heavy_tourist" ) )
					ai setModel( "za_island_goliath_heavy_tourist" );
			}
			/* THE WEAPON IS MOUNTED IN A LATER FRAME. codol_hasTag resolves the
			 * tag against the entity's DObj, and right after setModel the DObj
			 * still carries the OLD skeleton -- every tag query answered false,
			 * which is why the cannon was never attached and the sign fell back
			 * to the shoulder. heavy_equip waits one frame and then uses the
			 * rig's real weapon tags (the humanoid rig has tag_weapon_right and
			 * j_wrist_ri, not j_hand_ri). */
			ai thread heavy_equip();
			codolprintln( "CoDOL zarena heavy: kind " + ai.zarena_heavy_kind +
				" for " + ai getEntityNumber() );
		}
		if ( isDefined( ai.zarena_heavy_kind ) )
			ai thread heavy_think();
	}

	if ( fortress_flyer )
	{
		/* canSpawn is only the picker prefilter: its player hull and mask are
		 * different from this real actor. Plan again before counting or showing
		 * the actor; a collision rejection preserves the original spawn budget. */
		flight = maps\mp\animscripts\zarena_bugger::fortress_route( flight_origin, ai );
		if ( flight.size < 2 )
		{
			if ( isDefined( admission ) )
				admission.reject_flyer_origin = true;
			ai delete();
			return undefined;
		}
		origin = flight[ 0 ];
		ai forceTeleport( origin, ( 0, randomInt( 360 ), 0 ) );
		if ( distanceSquared( ai.origin, origin ) > 16 )
		{
			codolprintln( "CoDOL zarena flyer: refused shifted native spawn " + origin + " -> " + ai.origin );
			if ( isDefined( admission ) )
				admission.reject_flyer_origin = true;
			ai delete();
			return undefined;
		}
	}
	if ( cavern_flyer )
	{
		// Native placement may refuse or move the requested authored entrance.
		// Admit the real actor only after its complete live hull route passes;
		// rejection deletes this hidden candidate without spending wave counts.
		if ( distanceSquared( ai.origin, origin ) > 16 )
		{
			codolprintln( "CoDOL zarena flyer: refused shifted cavern spawn " + origin + " -> " + ai.origin );
			if ( isDefined( admission ) )
				admission.reject_flyer_origin = true;
			ai delete();
			return undefined;
		}
		anchor = closest_player( ai.origin );
		entry = ai maps\mp\animscripts\zarena_bugger::cavern_entry_path( flight, anchor );
		if ( entry.size < 2 || distanceSquared( entry[ 0 ], ai.origin ) > 0 )
		{
			codolprintln( "CoDOL zarena flyer: refused cavern spawn without complete live entry " + origin + " actual " + ai.origin );
			if ( isDefined( admission ) )
				admission.reject_flyer_origin = true;
			ai delete();
			return undefined;
		}
		ai.zarena_bugger_admitted_entry = entry;
		codolprintln( "CoDOL zarena flyer: admitted cavern actor " + ai getEntityNumber() + " authored " + origin + " actual " + ai.origin + " entry_points " + entry.size + " before wave counts" );
	}
	ai show();

	level.zarena_alive = level.zarena_alive + 1;
	level.zarena_spawned = level.zarena_spawned + 1;
	level.zarena_enemies[ level.zarena_enemies.size ] = ai;
	ai thread maps\mp\gametypes\_zarena_gambler::watch_enemy();
	if ( ai.targetname != "zarena_skill_special" )
		ai.targetname = "zarena_enemy";

	update_remaining_dvar();

	if ( frozen )
	{
		/* HELD FOR THE DEFENSE COUNTDOWN. ignoreall keeps the actor from
		 * acquiring a target (CODOL_ActorSetEnemy is cleared), and no pursuit
		 * thread runs, so the body stands still while the body is still
		 * published and the minimap shows the horde. */
		ai.ignoreall = true;
		level.zarena_staged[ level.zarena_staged.size ] = ai;
	}
	else if ( species == "bugger" )
		ai thread maps\mp\animscripts\zarena_bugger::fly( flight );
	else if ( march )
	{
		/* The spawn loop records which landing lane this body came from; the
		 * march uses it to pick the wall hole, so the three routes stay spread
		 * instead of all funnelling through the nearest corner. */
		lane = 0;
		if ( isDefined( level.zarena_march_lane_current ) )
			lane = level.zarena_march_lane_current;
		ai thread march_into_fort( lane );
	}
	else
		ai thread chase_player();
	level thread watch_enemy_death( ai );
	return ai;
}

/* THE FORTRESS SAND MARCH (waves 14-16), AFTER THE MAP'S OWN ROUTE.
 *
 * The sand is NOT nav-connected to the fort: the zone's pathnode field has the
 * sand as its own component (z 262..500) and the fort interior as another
 * (z 488..716), so a body told to walk at the squad can never arrive.
 *
 * The map authors the transition the retail waves use:
 *   - four `fort_ingress_vol` info_volumes are the holes in the wall. Each has a
 *     sand pathnode within 19..56 units, and the sand is ONE component with all
 *     three landings (BFS verified), so walking to a hole is real.
 *   - each hole pairs with an upper exit ~213..251 units away and ~270 higher
 *     that lies on the FORT component. Those are the points bodies come up on.
 *
 * LANES ARE ASSIGNED, NOT NEAREST-PICKED. Nearest-hole selection sent every
 * body through hole 0 (the sand landings are all closer to that corner), so only
 * one side of the fort ever received attackers. The lane index now picks the
 * hole, which spreads the three routes across the wall. */
march_into_fort( lane )
{
	self endon( "death" );
	level endon( "zarena_end_game" );

	holes = fort_holes();
	if ( holes.size < 1 )
	{
		self thread chase_player();
		return;
	}
	if ( !isDefined( lane ) )
		lane = index_of_nearest( holes, self.origin );
	/* THE ROUTE PAIRING IS EXPLICIT. The three landings are the ones a live run
	 * walked 13/13, 10/10 and 9/9, and each is paired with the passage it proved
	 * it can reach. Nearest-hole picking would send every east-end anchor to
	 * hole 0, which is the "all of them use one passage" report. */
	hole = march_hole_for_lane( lane );

	/* THE ENGINE MUST NOT PURSUE ON THE SAND. The sand and the fort are
	 * different nav components, so an actor that targets the squad asks for an
	 * impossible route and its move script answers by leaping (the physics log
	 * shows vel z 490 / -787 / 717). ignoreall clears the enemy so the body
	 * walks the hole route instead. */
	self.ignoreall = true;
	self.ignoreme = false;

	start = getTime();
	last_pos = self.origin;
	stuck_since = start;
	/* These landings are 1873..2502 units from their own hole, so the walk takes
	 * a while by design. A stuck body is still lifted after 6 seconds rather than
	 * parked on the beach. */
	walk_deadline = getDvarInt( "zarena_march_walk_seconds", 90 ) * 1000;
	stuck_limit = getDvarInt( "zarena_march_stuck_ms", 6000 );
	at_hole = false;
	while ( isAlive( self ) && self.health > 0 && !level.gameEnded )
	{
		if ( distanceSquared( self.origin, holes[ hole ] ) < 100 * 100 )
		{
			at_hole = true;
			break;
		}
		if ( getTime() - start > walk_deadline )
			break;
		/* NO PROGRESS = LIFT. A route-less setGoalPos leaves the body motionless
		 * on the sand forever (the user: "最右侧原地不过来"). Watch the origin,
		 * not the route counter, because route counters only exist on some
		 * builds; if it has not moved for the limit, use the same fallback as the
		 * deadline instead of parking it on the beach. */
		if ( distanceSquared( self.origin, last_pos ) > 32 * 32 )
		{
			last_pos = self.origin;
			stuck_since = getTime();
		}
		if ( getTime() - stuck_since > stuck_limit )
			break;
		self setGoalPos( holes[ hole ] );
		wait( 0.4 );
	}

	/* THROUGH THE HOLE: the upper exit of the same hole. Whether the body got
	 * there by walking or the walk timed out, it enters the fort here -- the
	 * retail transition, and the only way across the two nav components. */
	exit_point = fort_hole_exit( hole );
	self forceTeleport( exit_point, ( 0, randomInt( 360 ), 0 ) );
	codolprintln( "CoDOL zarena PvE: sand march ent " + self getEntityNumber() +
		" lane " + lane + " hole " + hole + " walked " + at_hole + " up to " + exit_point );

	self.ignoreall = false;
	self thread chase_player();
}

/* The passage each far-shore landing proved it can reach (live log: 13/13,
 * 10/10, 9/9 walked). Holes are indexed in fort_holes() order; hole 1 is left
 * out because the only anchor that reached it was the one that timed out. */
march_hole_for_lane( lane )
{
	routes = [];
	routes[ 0 ] = 0;
	routes[ 1 ] = 2;
	routes[ 2 ] = 3;
	if ( lane < 0 || lane >= routes.size )
		return 0;
	return routes[ lane ];
}

/* The four wall holes: the sand-side approach of each `fort_ingress_vol`
 * (zone coordinates, each within one pathnode of the authored volume). */
fort_holes()
{
	points = [];
	points[ points.size ] = ( -700, -1732, 476 );
	points[ points.size ] = ( -988, -1100, 406 );
	points[ points.size ] = ( -1008, -564, 398 );
	points[ points.size ] = ( -708, 192, 466 );
	return points;
}

/* Where each hole comes out: the neighbouring pathnode on the FORT component,
 * ~270 above and ~250 inboard of the hole. */
fort_hole_exit( hole )
{
	exits = [];
	exits[ 0 ] = ( -776, -1768, 676 );
	exits[ 1 ] = ( -968, -1168, 676 );
	exits[ 2 ] = ( -968, -616, 676 );
	exits[ 3 ] = ( -776, 136, 676 );
	if ( hole < 0 || hole >= exits.size )
		return exits[ 0 ];
	return exits[ hole ];
}

/* Index of the list entry nearest a reference point. */
index_of_nearest( points, reference )
{
	best = -1;
	index = 0;
	for ( i = 0; i < points.size; i++ )
	{
		d = distanceSquared( points[ i ], reference );
		if ( best < 0 || d < best )
		{
			best = d;
			index = i;
		}
	}
	return index;
}

/* The fortress sand — where the waves 14-16 horde lands.
 *
 * THREE FAR-SHORE ROUTES, EACH VERIFIED BY A LIVE RUN.
 *
 * The short-walk landings used previously were 243..937 units from the wall
 * mouths, which is why the user again saw bodies "at the teleport door". The
 * far shore is the right place: it is the sand's ocean end (`fort_ocean_spawns`
 * is authored at (1472,-1024,352)), and bodies visibly cross the beach.
 *
 * The earlier far-shore set had one bad anchor, (1312,-1368), whose route timed
 * out 8/8. These are the other three anchors, all of which walked successfully
 * in that same live log:
 *
 *   lane 0  (1168,-1648,372) -> hole 0   13 / 13 walked
 *   lane 1  (1464, -952,372) -> hole 2   10 / 10 walked
 *   lane 2  (1464, -680,372) -> hole 3    9 /  9 walked
 *
 * They are 1873..2502 units from their own hole, so the body does not rise at
 * the door. The pairing is explicit in march_hole_for_lane; nearest-hole picking
 * would funnel the east-end anchors back onto hole 0 and lose the spread. */
beach_spawn_points()
{
	points = [];
	points[ points.size ] = ( 1168, -1648, 372 );   // far shore, south
	points[ points.size ] = ( 1464,  -952, 372 );   // far shore, centre
	points[ points.size ] = ( 1464,  -680, 372 );   // far shore, north
	return points;
}

/* Waves 14-16 are the fortress siege proper: the horde marches in from the
 * beach and the squad's captured cannons shell it on the way in. */
beach_wave( wave )
{
	if ( pve_is_coliseum() )
		return false;
	return wave >= 14 && wave <= 16;
}

/* Pursuit owns navigation. Each combat animation owns its contact event. */
chase_player()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	last = self.origin;
	stuck = 0;
	for ( ;; )
	{
		player = closest_player( self.origin );
		if ( isDefined( player ) )
		{
			if ( isDefined( self.zarena_is_crab ) && self.zarena_is_crab )
				self maps\mp\animscripts\zarena_crab::try_burrow( player );
			if ( isDefined( player ) && isAlive( player ) )
				self setGoalPos( player.origin );
			/* EMBEDDED RESCUE. A spawn point inside geometry leaves the actor
			 * unable to move and the wave waits out its failsafe. If a ground
			 * actor has not moved for eight seconds while far from the fight,
			 * put it back on a validated spawn origin. Flying and burrowing
			 * species are exempt: hovering in place is their normal state. */
			if ( !( isDefined( self.zarena_is_bugger ) && self.zarena_is_bugger ) &&
			     !( isDefined( self.zarena_is_crab ) && self.zarena_is_crab ) )
			{
				if ( distanceSquared( self.origin, last ) < 64 )
					stuck++;
				else
					stuck = 0;
				last = self.origin;
				if ( stuck >= 16 && distanceSquared( self.origin, player.origin ) > 600 * 600 )
				{
					origin = pick_spawn_origin( spawn_candidates() );
					if ( isDefined( origin ) )
					{
						self forceTeleport( origin, ( 0, randomInt( 360 ), 0 ) );
						codolprintln( "CoDOL zarena PvE: relocated embedded actor " + self getEntityNumber() + " to " + origin );
					}
					stuck = 0;
				}
			}
		}
		wait( 0.5 );
	}
}

closest_player( origin )
{
	players = getPlayers();
	best = undefined;
	best_dist = 0;
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) || !isAlive( player ) )
			continue;
		d = maps\mp\gametypes\_zarena_team_skills::priority_distance( player, distanceSquared( origin, player.origin ) );
		if ( !isDefined( best ) || d < best_dist )
		{
			best = player;
			best_dist = d;
		}
	}
	return best;
}

watch_enemy_death( ai )
{
	ai waittill( "death", attacker );
	/* THE BODY IS A PROP, NOT AN ACTOR. Every published-field experiment (reveal
	 * bit, head-icon team, head-icon index) still left the client drawing its
	 * blue friendly marker on the corpse, so the actor corpse is not published
	 * at all: a script_model at the same spot keeps the body on the ground with
	 * no compass source and no collision, and the round sweep deletes it. */
	if ( isDefined( ai ) )
	{
		/* THE ACTOR CORPSE STAYS. Its own animscript death clip is the body the
		 * player sees, and the corpse entity keeps its compass entry (published
		 * on the axis team in the collector, so the marker is red like the live
		 * zombie). Nothing retires it here; the round sweep clears the table. */
		ai.ignoreme = true;
	}
	/* The flyer's visible body is a separate linked prop, so it must be torn
	 * down here as well as in its own death(): a retirement that skips the
	 * animscript would otherwise leave the model standing with its idle
	 * animation running (observed in game as a corpse that kept flapping).
	 * is_true() lives in _zombiemode_utility, which this root does not
	 * include, so the plain flag test is used. */
	if ( isDefined( ai.zarena_is_bugger ) && ai.zarena_is_bugger )
		ai maps\mp\animscripts\zarena_bugger::destroy_visual();
	if ( !isDefined( attacker ) || !isPlayer( attacker ) )
		attacker = ai.zarena_last_attacker;
	if ( isDefined( attacker ) && isPlayer( attacker ) )
	{
		attacker maps\mp\gametypes\_zarena_team_skills::on_kill( ai );
		if ( !isDefined( ai.zarena_last_derived_hit ) || !ai.zarena_last_derived_hit )
			attacker maps\mp\gametypes\_zarena_gambler::on_kill( ai );
		attacker maps\mp\gametypes\_zarena_area_skills::on_kill( ai );
	}
	level.zarena_alive = level.zarena_alive - 1;
	if ( level.zarena_alive < 0 )
		level.zarena_alive = 0;
	level.zarena_killed = level.zarena_killed + 1;
	update_remaining_dvar();
	remove_enemy( ai );
	if ( isDefined( attacker ) && isPlayer( attacker ) )
	{
		if ( !isDefined( attacker.kills ) )
			attacker.kills = 0;
		attacker.kills = attacker.kills + 1;
		if ( !isDefined( attacker.score ) )
			attacker.score = 0;
		attacker.score = attacker.score + 10;
	}
}

remove_enemy( ai )
{
	if ( !isDefined( level.zarena_enemies ) )
		return;
	kept = [];
	for ( i = 0; i < level.zarena_enemies.size; i++ )
	{
		if ( level.zarena_enemies[ i ] != ai )
			kept[ kept.size ] = level.zarena_enemies[ i ];
	}
	level.zarena_enemies = kept;
}

update_remaining_dvar()
{
	remaining = level.zarena_target_total - level.zarena_killed;
	if ( remaining < 0 )
		remaining = 0;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", remaining );
}

/* ------------------------------------------------------------------ waves */

/* Runs one wave to completion. Returns when every spawned enemy is dead or the
   bounded failsafe expires. */
run_wave( wave, rows, target_total )
{
	level endon( "zarena_end_game" );
	if ( level.gameEnded )
		return false;

	/* THE STAGED DEFENSE ROSTER. stage_defense_wave already placed the horde
	 * inside the fortress and owns the counters; resetting them here would
	 * orphan those actors, and the streaming loop below must not add more. */
	staged = ( isDefined( level.zarena_staged_wave ) && level.zarena_staged_wave == wave );

	publish_region( wave );
	if ( !staged )
	{
		level.zarena_target_total = target_total;
		level.zarena_killed = 0;
		level.zarena_spawned = 0;
		level.zarena_alive = 0;
		level.zarena_enemies = [];
	}
	/* THE FORTRESS BEACH LANDINGS. Waves 14-16 march in from the shoreline the
	 * player can see below the fort: they spawn on the outer beach lanes, walk
	 * to the foot of the castle, and come up through the 1..6 mouths. */
	march = !staged && beach_wave( wave );
	level.zarena_wave_active = true;
	update_remaining_dvar();
	maps\mp\gametypes\_zarena_events::start_wave( wave );
	codolprintln( "CoDOL zarena PvE: wave " + wave + " begin target " + target_total +
		" staged " + staged + " march " + march + " region " + level.zarena_region );

	if ( staged )
		release_defense_wave();

	points = [];
	level.zarena_march_lane_rotate = false;
	level.zarena_march_second_batch = undefined;
	if ( !staged )
	{
		if ( march )
		{
			points = beach_spawn_points();
			/* Three passages, equal shares: the picker cycles the lanes instead
			 * of drawing at random. */
			level.zarena_march_lane_rotate = true;
			level.zarena_march_lane_cursor = 0;
			landing = "";
			for ( i = 0; i < points.size; i++ )
				landing = landing + " " + points[ i ];
			codolprintln( "CoDOL zarena PvE: wave " + wave + " sand landing lanes " + points.size + ":" + landing );
		}
		else
			points = spawn_candidates();
	}
	health = health_for_wave( wave );
	spawned = 0;
	fail_started = -1;

	/* THE WAVE BURST. Retail waves open with several zombies at once; the old
	   one-actor-every-6/15s serial pacing read as "杀一只出一只". The wave
	   now opens with a burst of up to CONCURRENCY actors (authored specials
	   first, 0.8 s apart), then keeps the field at that concurrency with a
	   0.8 s refill per kill until the wave's total is spent.
	 *
	   MARCH WAVES DO NOT TRICKLE: they release half the roster as one block. */
	spawn_gap = 0.8;
	concurrency = 5;
	if ( march )
	{
		spawn_gap = 0.15;
		concurrency = 64;
	}

	/* Keep the roster separate from the live-actor concurrency limit. */
	specials = maps\mp\gametypes\_zarena_waves::wave_specials( wave );
	special_index = 0;
	rejected_flyer_origins = [];
	flyer_points = [];
	if ( level.zarena_region == "fortress" )
		flyer_points = spawn_candidates();
	grunt_index = 0;
	wave_speed = maps\mp\gametypes\_zarena_anims::zombie_speed_for_wave( wave );

	while ( !staged && spawned < target_total && !level.gameEnded )
	{
		/* THE TWO HALVES. Half the roster lands, then the other half, and each
		 * half is released as one block instead of a five-deep trickle. (See the
		 * spawn gate below: march waves skip the concurrency wait entirely.) */
		if ( march && !isDefined( level.zarena_march_second_batch ) &&
		     spawned >= int( target_total / 2 ) )
		{
			level.zarena_march_second_batch = true;
			codolprintln( "CoDOL zarena PvE: wave " + wave + " sand march first half done (" +
				spawned + "/" + target_total + "), holding for the second push" );
			hold_until = getTime() + 3000;
			while ( getTime() < hold_until && !level.gameEnded && level.zarena_wave_active )
				wait( 0.25 );
			codolprintln( "CoDOL zarena PvE: wave " + wave + " sand march second half begins" );
		}
		/* Keep the field at the burst concurrency: wait for a kill before the
		   next grunt, so the wave opens wide instead of trailing one actor
		   across the beach. MARCH WAVES ARE EXEMPT: they are written as two
		   blocks of half the roster, and the kill-gate was what turned each
		   block into a slow line. */
		while ( !march && level.zarena_alive >= concurrency && spawned < target_total &&
			!level.gameEnded && level.zarena_wave_active )
			wait( 0.25 );
		if ( spawned >= target_total || level.gameEnded )
			break;
		elite = special_index < specials.size;
		speed = wave_speed;
		actor_health = health;
		species = grunt_species( wave, grunt_index );
		if ( elite )
		{
			species = species_for_token( specials[ special_index ] );
			actor_health = health * 3;
		}
		/* ALL OF 14-16 RUNS. The march is the assault on the walls, so every body
		 * charges: no walking stragglers ("14-16的怪全部改为奔跑").
		 *
		 * THE ROSTER COMES IN TWO PUSHES OF HALF EACH. The old split was also
		 * half-and-half, but it held up to 8 s between the halves AND throttled
		 * every spawn to the concurrency window, which is the "节奏太慢" the user
		 * called out. The halves are now dumped whole: both bursts ignore the
		 * concurrency gate, so the squad faces one wave of bodies, then the
		 * second, with no trickle in between. */
		else if ( wave >= 14 && wave <= 16 )
			speed = "inland_run";
		else if ( wave >= 5 && wave <= 13 )
		{
			speed = "inland_run";
			if ( grunt_index % 4 < 2 )
				speed = "walk";
		}

		spawn_points = points;
		// Flyers enter from validated fortress entrances, independently of the beach march.
		if ( species == "bugger" && level.zarena_region == "fortress" )
			spawn_points = flyer_points;
		origin = pick_spawn_origin( spawn_points, species, rejected_flyer_origins );
		if ( !isDefined( origin ) )
		{
			if ( fail_started < 0 )
				fail_started = getTime();
			if ( getTime() - fail_started > 15000 )
			{
				codolprintln( "CoDOL zarena PvE: no valid spawn origin; wave " + wave + " aborted after " + spawned );
				break;
			}
			wait( 0.25 );
			continue;
		}
		admission = spawnStruct();
		admission.reject_flyer_origin = false;
		ai = spawn_enemy( origin, actor_health, species, speed, false, march, admission );
		if ( !isDefined( ai ) && admission.reject_flyer_origin &&
		     species == "bugger" && level.zarena_region == "fortress" &&
		     rejected_flyer_origins.size < spawn_points.size )
		{
			rejected_flyer_origins[ rejected_flyer_origins.size ] = origin;
			codolprintln( "CoDOL zarena flyer: retry another authored entrance after hull rejection" );
		}
		if ( isDefined( ai ) )
		{
			spawned++;
			rejected_flyer_origins = [];
			fail_started = -1;
			if ( elite )
			{
				mark_elite( ai, species, wave, actor_health );
				special_index++;
			}
			else
				grunt_index++;
		}
		else if ( admission.reject_flyer_origin )
		{
			if ( fail_started < 0 )
				fail_started = getTime();
			if ( getTime() - fail_started > 15000 )
			{
				codolprintln( "CoDOL zarena PvE: flyer admission exhausted; wave " + wave );
				break;
			}
		}
		else if ( elite )
		{
			special_index++;
			target_total--;
			level.zarena_target_total = target_total;
			update_remaining_dvar();
			codolprintln( "CoDOL zarena PvE: wave " + wave + " could not spawn " + species );
		}
		else
		{
			if ( fail_started < 0 )
				fail_started = getTime();
			if ( getTime() - fail_started > 15000 )
				break;
		}
		wait( spawn_gap );
	}

	// Bounded clear wait: normal kills end the wave early; the failsafe keeps a
	// stuck actor from freezing the match forever.
	deadline = getTime() + 180000;
	while ( level.zarena_alive > 0 && getTime() < deadline && !level.gameEnded )
		wait( 0.25 );

	if ( level.zarena_alive > 0 )
	{
		codolprintln( "CoDOL zarena PvE: wave " + wave + " failsafe culling " + level.zarena_alive + " actors" );
		cull_enemies();
	}
	level.zarena_wave_active = false;
	sweep_corpses();
	maps\mp\gametypes\_zarena_events::end_wave();
	level.zarena_target_total = 0;
	level.zarena_killed = 0;
	update_remaining_dvar();
	return !level.gameEnded;
}

/* Rotate the two body families independently of the movement bucket. */
grunt_species( wave, ordinal )
{
	if ( wave >= 5 && wave <= 16 )
	{
		if ( ordinal % 2 == 0 )
			return "tourist";
		return "pirate";
	}
	return "zombie";
}

cull_enemies()
{
	if ( !isDefined( level.zarena_enemies ) )
		return;
	for ( i = 0; i < level.zarena_enemies.size; i++ )
	{
		ai = level.zarena_enemies[ i ];
		if ( isDefined( ai ) )
		{
			ai.no_powerup_drop = true;
			ai.zarena_crab_cleanup = true;
			ai doDamage( ai.health + 100, ( 0, 0, 0 ) );
		}
	}
	level.zarena_alive = 0;
	level.zarena_enemies = [];
}

/* ------------------------------------------------------------------- boss */

/* THE KRAKEN. The island authors a real boss: actor_zombie_kaiju_boss with
   model za_island_zombieboss_kaiju, animtree animtrees/zombie_kaiju.atr and a
   full clip set (intro / idle / slam / breath / rockthrow / swipe / outro)
   at origin (-13592 -192 -60).

   It cannot be spawned as a combat actor: the engine's species table has no
   kaiju row and the client zone ships no aitype/zombie_kaiju, so
   spawnActorSpawner refuses it. It is therefore driven the way _zarena_host
   already drives the idle setpiece - a script model playing named clips -
   with damage and attack timing owned by this module. That is the first
   stage the research notes prescribe: model, tree and idle first, then the
   hit proxy, then attack windows.

   The boss is NOT the scaled-down heavy zombie this used to be. */
run_boss_wave( wave, kind )
{
	level endon( "zarena_end_game" );
	if ( level.gameEnded )
		return false;

	publish_region( wave );
	level.zarena_target_total = 1;
	level.zarena_killed = 0;
	level.zarena_spawned = 0;
	level.zarena_alive = 0;
	level.zarena_enemies = [];
	level.zarena_wave_active = true;
	update_remaining_dvar();
	maps\mp\gametypes\_zarena_events::start_wave( wave );

	/* THE BOSS IS SPAWNED HERE, ON ITS OWN WAVE. An actor created during
	 * gametype init cannot bind the visual mirror or resolve its animation
	 * state, which is what an earlier "island on the horizon" attempt produced:
	 * a body with no animation at all. */
	boss = spawn_boss_actor( kind );
	if ( !isDefined( boss ) )
	{
		codolprintln( "CoDOL zarena PvE: boss spawn failed for wave " + wave + " kind " + kind );
		level.zarena_wave_active = false;
		maps\mp\gametypes\_zarena_events::end_wave();
		return false;
	}

	/* WAIT ON THE FLAG, NOT THE POINTER. The boss's animscript sets
	 * level.zarena_boss and level.zarena_boss_alive in its own init(), which can
	 * run after this function already stored them, and its death() clears both.
	 * Waiting for the pointer to become undefined therefore raced the init: if
	 * init ran after spawn_boss_actor returned, the pointer was re-set and the
	 * loop sat there until the ten-minute deadline even after the boss died.
	 * The alive flag is the state the fight actually ends on. */
	deadline = getTime() + 600000;
	while ( isDefined( level.zarena_boss_alive ) && level.zarena_boss_alive &&
	        !level.gameEnded && getTime() < deadline )
		wait( 0.25 );

	level.zarena_boss_alive = false;
	level.zarena_boss = undefined;
	level.zarena_wave_active = false;
	sweep_corpses();
	maps\mp\gametypes\_zarena_events::end_wave();
	level.zarena_target_total = 0;
	level.zarena_killed = 0;
	update_remaining_dvar();
	return !level.gameEnded;
}

/* ------------------------------------------------------------ kraken boss */

/* Authored facts, all measured from the shipped zones (2026-11-24):
     model   za_island_zombieboss_kaiju      island zone
     animtree animtrees/zombie_kaiju.atr     island zone
     origin  (-13592 -192 -60)               zarena_addon entity block
   The clip names below are the shipped strings; the tree is what decides
   whether a clip actually resolves at runtime. */
KRAKEN_MODEL()      { return "za_island_zombieboss_kaiju"; }

/* THE SPAWN SPOT IS THE AUTHORED ONE.
 *
 * MEASURED 2026-11-24 from the mounted zone, model za_island_zombieboss_kaiju:
 *   134 bones, radius 4535,
 *   mins (-3884.443, -1825.365, -211.582)
 *   maxs ( 2238.780,  1825.365, 4412.411)
 * so the model is 6123 x 3651 x 4624 units and its authored origin sits near
 * the FEET (only 212 units of it are below the origin).
 *
 * (-13592, -192, -60) is where the map authors the fight, and it is where the
 * boss belongs: the offshore setpiece the encounter was designed around.
 * Several moves and waterlines were tried while the fight was unstable (the
 * waterline is a dvar, so all of it was tunable without a rebuild) and the
 * operator's verdict was to put it back here. Do not relocate it again without
 * the same explicit instruction -- an earlier pass "helpfully" moved it 4700
 * units closer to the player to make it shootable, which threw away the
 * authored framing.
 *
 * The waterline is settled at -1500: the operator walked the value down from
 * -60 (whole body out of the water) through -900 and -1200 and picked -1500,
 * which puts the waist at the surface with the legs under it. Do not re-derive
 * it from the model geometry -- the number came from looking at it in game.
 *
 *     zarena_kraken_x  (default -13592)
 *     zarena_kraken_y  (default   -192)
 *     zarena_kraken_z  (default  -1500) */
KRAKEN_ORIGIN()
{
	x = getDvarInt( "zarena_kraken_x", -13592 );
	y = getDvarInt( "zarena_kraken_y", -192 );
	z = getDvarInt( "zarena_kraken_z", -1500 );
	return ( x, y, z );
}
KRAKEN_MAX_HP()     { return getDvarInt( "zarena_kraken_hp", 40000 ); }

/* One attack beat. Each entry is the windup / impact / recovery split the
   notes require, so damage can never land before the clip has swung. */
kraken_attacks()
{
	attacks = [];

	a = spawnStruct();
	a.clip = "zom_kaiju_atk_swipe";
	a.line = "ZA_m1_kraken_swipe";
	a.windup = 0.8;
	a.hit_at = 1.1;
	a.recovery = 1.6;
	a.radius = 340;
	a.damage = 55;
	attacks[ attacks.size ] = a;

	a = spawnStruct();
	a.clip = "zom_kaiju_atk_breath";
	a.line = "ZA_m1_kraken_breath1";
	a.windup = 1.2;
	a.hit_at = 1.8;
	a.recovery = 2.4;
	a.radius = 420;
	a.damage = 40;
	attacks[ attacks.size ] = a;

	a = spawnStruct();
	a.clip = "zom_kaiju_atk_slam_mid";
	a.line = "ZA_m1_kraken_slam";
	a.windup = 1.4;
	a.hit_at = 2.0;
	a.recovery = 2.8;
	a.radius = 380;
	a.damage = 70;
	attacks[ attacks.size ] = a;

	a = spawnStruct();
	a.clip = "zom_kaiju_atk_rockthrow";
	a.line = "ZA_m1_kraken_rocks1";
	a.windup = 1.0;
	a.hit_at = 1.7;
	a.recovery = 2.2;
	a.radius = 300;
	a.damage = 45;
	attacks[ attacks.size ] = a;

	return attacks;
}

spawn_boss_actor( kind )
{
	level endon( "zarena_end_game" );

	if ( kind != "kraken" )
	{
		/* The pirate wraith still resolves through the actor path. */
		points = spawn_candidates();
		origin = pick_spawn_origin( points );
		if ( !isDefined( origin ) )
			return undefined;
		ai = spawn_enemy( origin, health_for_wave( level.zarena_current_wave ) * 20, "heavy", "run", false, false );
		if ( !isDefined( ai ) )
			return undefined;
		ai.zarena_is_elite = true;
		ai.targetname = "zarena_skill_special";
		ai.zarena_species = kind;
		level.zarena_boss = ai;
		level.zarena_boss_alive = true;
		level.zarena_boss_kind = kind;
		ai thread boss_attack_loop();
		return ai;
	}

	/* THE KRAKEN: retail authors actor_zombie_kaiju_boss with spawnflags 7, so
	   it is a real actor. The species row (engine) loads aitype/
	   zombie_kaiju_boss + its nine animscripts, and those own the intro, every
	   attack beat, damage and outro. Nothing here drives its animation. */
	if ( !level.zarena_kaiju_spawner_ready )
	{
		codolprintln( "CoDOL zarena PvE: kraken species unavailable; wave aborted" );
		return undefined;
	}

	spawner = level.zarena_kaiju_spawner;
	ai = spawner spawnActor();
	if ( !isDefined( ai ) )
	{
		codolprintln( "CoDOL zarena PvE: kraken actor spawn failed" );
		return undefined;
	}

	/* PUBLISH THE HOME POINT BEFORE THE BOSS CAN MOVE. The animscript's
	 * kraken_hold_position() snaps the boss back to zarena_boss_home on every
	 * tick, and it cannot read the position from init() -- init runs inside
	 * spawnActor, before this teleport. Stamped here, after the boss is placed,
	 * so the hold thread has the real waterline to hold. */
	home = KRAKEN_ORIGIN();
	ai forceTeleport( home, ( 0, 0, 0 ) );
	ai.zarena_boss_home = home;
	ai.maxhealth = KRAKEN_MAX_HP();
	ai.health = KRAKEN_MAX_HP();
	ai.zarena_boss_hp = KRAKEN_MAX_HP();
	ai.zarena_boss_max = KRAKEN_MAX_HP();
	ai.zarena_boss_kind = kind;
	ai.zarena_is_elite = true;
	ai.targetname = "zarena_skill_special";
	/* THE DAMAGE CONTRACT. allowdeath must be on or G_Damage never reaches the
	 * death path and the boss is unkillable; allowpain off because the kraken has
	 * no flinch clip and must never interrupt an attack windup. ignoreall keeps
	 * the native locomotion from walking it off its waterline. */
	ai.allowdeath = true;
	ai.takedamage = true;
	ai.allowpain = false;
	ai.ignoreall = true;
	ai.ignoreSuppression = true;
	ai.noDodgeMove = true;
	ai.disableArrivals = true;
	ai.disableExits = true;
	ai.grenadeawareness = 0;
	ai.badplaceawareness = 0;
	ai.dropweapon = false;
	ai.meleeAttackDist = 0;
	ai.pathEnemyFightDist = 0;
	ai.stopAnimDistSq = 0;
	if ( !isDefined( ai.animname ) )
		ai.animname = "zombie";
	if ( !isDefined( ai.has_legs ) )
		ai.has_legs = false;
	if ( isDefined( ai.a ) )
	{
		ai.a.pose = "stand";
		ai.a.movement = "idle";
	}
	ai show();

	level.zarena_boss = ai;
	level.zarena_boss_alive = true;
	level.zarena_boss_kind = kind;
	codolprintln( "CoDOL zarena PvE: kraken actor spawned at " + KRAKEN_ORIGIN() + " hp " + KRAKEN_MAX_HP() );
	return ai;
}

boss_attack_loop()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	wait( 5 );
	phase = 0;
	for ( ;; )
	{
		if ( level.gameEnded )
			return;
		player = closest_player( self.origin );
		if ( isDefined( player ) )
		{
			show_boss_hint();
			/* Announcer: the boss's own attack callout, cycling through the
			 * shipped lines for this boss (breath / cannons / swipe / rocks for
			 * the kraken, powers / chest for the pirate). */
			line = maps\mp\gametypes\_zarena_announcer::boss_attack_line( level.zarena_boss_kind, phase % 4 );
			if ( isDefined( line ) && line != "" )
				maps\mp\gametypes\_zarena_announcer::announce_all( line );
			phase = phase + 1;
			codol_radiusdamage( player.origin, 220, 90, 25, self, "zombie_melee", "MOD_MELEE" );
			wait( 2 );
			hide_boss_hint();
		}
		wait( 6 );
	}
}

show_boss_hint()
{
	ents = getEntArray( "boss_hitzone_hint", "targetname" );
	for ( i = 0; i < ents.size; i++ )
		ents[ i ] show();
}

hide_boss_hint()
{
	ents = getEntArray( "boss_hitzone_hint", "targetname" );
	for ( i = 0; i < ents.size; i++ )
		ents[ i ] hide();
}

/* --------------------------------------------------------------- endgame */

finish_match( win, reason )
{
	if ( level.gameEnded )
		return;
	level.gameEnded = true;
	/* THE BOSS BAR CLEARS WITH THE MATCH through its own module, so the owner
	 * and every client cache are released before the notify. */
	maps\mp\gametypes\_zarena_boss_hud::arena_clear_health( level.zarena_arena_hud_owner );
	hide_boss_hint();
	level.zarena_wave_active = false;
	maps\mp\gametypes\_zarena_events::end_wave();
	level.zarena_target_total = 0;
	level.zarena_killed = 0;
	cull_enemies();
	if ( win )
		setWinningTeam( "allies" );
	else
		setWinningTeam( "axis" );
	/* THE NATIVE OUTCOME RECORD. exitLevel closes this worker the moment the
	 * notify lands, so the record must be written before it; the helper is a
	 * no-op outside platform-managed matches. Without it the platform reads a
	 * normal exit with no receipt ("normal_exit_without_result_receipt"). */
	SetDvar( "scr_gameended", 1 );
	if ( win )
		codol_recordFinalOutcome( "allies" );
	else
		codol_recordFinalOutcome( "axis" );
	/* Announcer: the shipped outcome call, split by difficulty for a win. */
	if ( win )
		maps\mp\gametypes\_zarena_announcer::victory();
	else
		maps\mp\gametypes\_zarena_announcer::defeat();

	/* THE RESULT RECEIPT AND THE EXIT.
	 *
	 * MEASURED 2026-11-29: the boss died, the outro played, the corpses were
	 * swept, and the match stopped with no result screen. Two defects:
	 *
	 * 1. This function was called DIRECTLY from threads that declare
	 *    endon("zarena_end_game"). The notify below terminates every thread
	 *    registered on that event -- including the caller, which is the thread
	 *    running this function -- so nothing after the notify ever executed.
	 *    All call sites now use `level thread`.
	 * 2. Even once it runs, exitLevel alone is not a settlement: the platform
	 *    needs the match data and the native result receipt first. This is the
	 *    same producer/gate pair a normal match uses. */
	level notify( "zarena_end_game" );
	codolprintln( "CoDOL zarena result: " + reason );

	sendClientMatchData();
	foreach ( player in getPlayers() )
		player prepare_match_intermission();
	// Retain the victory beat; defeat needs only a brief stable transition.
	if ( win )
		wait( 4 );
	else
		wait( 1 );
	/* The platform writes the receipt asynchronously. The shipped zm path waits
	 * without a bound; a bounded wait here keeps a broken platform from hanging
	 * the match forever while still covering the normal write. */
	deadline = getTime() + 15000;
	while ( !codolMatchResultReady() && getTime() < deadline )
		wait( 0.05 );
	codolprintln( "CoDOL zarena result: exit time " + getTime() + " ready " + codolMatchResultReady() );
	exitLevel( false );
}

prepare_match_intermission()
{
	self maps\mp\gametypes\_zarena::zarena_close_revive_panel();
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
	// Reuse the region's existing shot rather than the corpse origin.
	shot = maps\mp\gametypes\_zarena_host::region_camera_transform( level.zarena_region );
	self spawn( shot[ "origin" ], vectorToAngles( shot[ "focus" ] - shot[ "origin" ] ) );
	self freezeControls( true );
	codolprintln( "CoDOL zarena result: intermission time " + getTime() + " region " + level.zarena_region );
}

/* TEMPORARY CLASS SWEEP. The head-icon sweep (0x090) changed nothing on the
 * minimap, so the ping icon is not that field. The client's compass writer at
 * 0x55C123 composes a small bit field from the actor class (class 3 -> bit 8,
 * class 4 -> bit 4, others -> bit 1), which is what the ping draw consumes, so
 * the next candidate is the class itself. Each class is held for three seconds
 * at the top of the first wave; class 3 is the normal red dot, and after the
 * sweep the probe returns to 0 (untouched).
 * zarena_elite_class_sweep 0 disables the sweep. */
elite_icon_sweep()
{
	level endon( "zarena_end_game" );
	if ( getDvarInt( "zarena_elite_class_sweep", 0 ) != 1 )
		return;
	wait 12;
	for ( i = 1; i <= 8; i++ )
	{
		if ( level.gameEnded )
			return;
		SetDvar( "zarena_elite_compass", i );
		codolprintln( "CoDOL elite sweep: compass class " + ( i - 1 ) );
		wait 3;
	}
	SetDvar( "zarena_elite_compass", 0 );
	codolprintln( "CoDOL elite sweep: done, class probe back to 0" );
}

/* ------------------------------------------------------------ the 胖子 (heavy)
 *
 * The island ships two armed goliath bodies and the weapons they were authored
 * with (ncs_wep_level in za_island.ff.zone):
 *
 *   za_island_goliath_cannon_pirate        cannonball_grenade_mp /
 *                                          cannonball_grenade_cannon_mp
 *   c_zom_goliath_melee_beach_sign         zombie_goliath_melee_mp
 *
 * The cannon body fires a real cannonball projectile (magicBullet with the
 * island's own cannonball weapon, so the explosion and its damage come from the
 * shipped weapon), and the sign body slams the ground: the authored stomp FX,
 * native radius damage and a camera quake for every nearby player.
 *
 * NO FLOATING HEALTH BAR. The heavy used to spawn one (_zarena_host::
 * track_heavy_health) and the boss had its own copy; both were removed on
 * request, so the 胖子 now carries no health readout at all. */

HEAVY_CANNON_PERIOD = 5500;
HEAVY_STOMP_RANGE = 280;
HEAVY_STOMP_PERIOD = 7000;
HEAVY_STOMP_RADIUS = 240;
HEAVY_STOMP_DAMAGE = 120;

/* The arm cannon's reach. 1600 was most of the map: the 胖子 could shell the
 * squad from across the fort the moment it spawned ("离很远就能射到玩家").
 * 700 keeps it a mid-range threat that has to close in, and it is hot-tunable. */
heavy_cannon_range()
{
	return getDvarInt( "zarena_heavy_cannon_range", 700 );
}

heavy_think()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	self.zarena_heavy_next = getTime() + 2500;
	for ( ;; )
	{
		wait( 0.5 );
		if ( level.gameEnded || !isAlive( self ) )
			return;
		/* A HELD 胖子 MUST NOT SHOOT. The wave 13 roster is staged inside the
		 * fort and frozen with ignoreall until the countdown ends, but this
		 * thread was started at spawn and never looked at the freeze, so the
		 * cannon heavy shelled the squad through the ready window ("冻结的时候
		 * 海盗胖子可以攻击玩家"). ignoreall is the frozen flag. */
		if ( isDefined( self.ignoreall ) && self.ignoreall )
			continue;
		if ( getTime() < self.zarena_heavy_next )
			continue;
		player = closest_player( self.origin );
		if ( !isDefined( player ) || !isAlive( player ) )
			continue;
		if ( self.zarena_heavy_kind == "cannon" )
		{
			if ( distance( self.origin, player.origin ) > heavy_cannon_range() )
				continue;
			self heavy_cannon_shot( player );
			self.zarena_heavy_next = getTime() + HEAVY_CANNON_PERIOD;
		}
		else
		{
			if ( distance( self.origin, player.origin ) > HEAVY_STOMP_RANGE )
				continue;
			self heavy_stomp();
			self.zarena_heavy_next = getTime() + HEAVY_STOMP_PERIOD;
		}
	}
}

/* The arm cannon: muzzle flash, the island's cannonball projectile toward the
 * player, and the cannon report. */
heavy_cannon_shot( player )
{
	start = self.origin + ( 0, 0, 72 );
	target = player.origin + ( 0, 0, 32 );
	if ( !sightTracePassed( start, target, false, undefined ) )
		return;
	if ( isDefined( level.zarena_goliath_flash_fx ) )
		playFX( level.zarena_goliath_flash_fx, start );
	self playSound( "cannon_fire" );
	self playSound( "zmb_vox_goliath_att" );
	/* Ask the animscript to swing the cannon arm; it plays
	 * zom_heavy_cannon_fire on the next locomotion tick. */
	self.zarena_heavy_fire_until = getTime() + 1500;
	/* NO magicBullet HERE. Logged verbatim: "magicBullet: Build164 weapon
	 * 'cannonball_grenade_mp'; native script projectile/turret capability is not
	 * implemented" -- the call throws, so the cannon never produced a projectile,
	 * an explosion or any damage ("炮弹命中爆炸动画没有"). The shot is delivered
	 * by the island's own FX plus native radius damage at the aim point. */
	if ( isDefined( level.zarena_cannonball_fx ) )
		playFX( level.zarena_cannonball_fx, target );
	else if ( isDefined( level.zarena_cannonball_impact_fx ) )
		playFX( level.zarena_cannonball_impact_fx, target );
	radiusDamage( target, 160, 90, 20, self, "MOD_GRENADE_SPLASH" );
	codolprintln( "CoDOL zarena heavy: cannon shot from " + self getEntityNumber() );
}

/* The beach-sign slam: authored stomp FX at the feet, radius damage around it
 * and a camera quake for everyone close enough to feel it. */
/* The beach-sign slam: the 胖子 JUMPS and comes down on the player. It used to be
 * a standing radius blast in place, which the player described as "放技能应该跳
 * 起来砸并且有动画". The hop is driven with scripted velocity so the authored
 * melee clip (played by zm_juggernaut's loops on the same stamp) lands together
 * with the impact. */
heavy_stomp()
{
	self.zarena_heavy_melee_until = getTime() + 1200;
	self playSound( "goliath_roar" );
	self playSound( "zmb_vox_goliath_att" );

	/* THE LEAP. The arc is real -- the log shows the actor travelling from the
	 * start to the requested landing -- but the animation kept the ground pose,
	 * so it read as "walked up and slammed". The island ships the airborne clip
	 * the zombie tree uses for exactly this (ai_zombie_jump_down_120), so the
	 * animscript is asked to play it for the whole arc. */
	self.zarena_heavy_leap_until = getTime() + 1200;
	player = closest_player( self.origin );
	if ( isDefined( player ) && isAlive( player ) )
	{
		landing = player.origin;
		to_player = distance( self.origin, landing );
		if ( to_player > HEAVY_STOMP_RADIUS * 0.5 )
		{
			dir = landing - self.origin;
			dir = ( dir[ 0 ], dir[ 1 ], 0 );
			dir = vectorNormalize( dir );
			landing = player.origin - dir * ( HEAVY_STOMP_RADIUS * 0.4 );
		}
		start = self.origin;
		steps = 18;
		codolprintln( "CoDOL zarena heavy leap: " + start + " -> " + landing );
		for ( k = 1; k <= steps; k++ )
		{
			t = k / steps;
			point = ( start[ 0 ] + ( landing[ 0 ] - start[ 0 ] ) * t,
				start[ 1 ] + ( landing[ 1 ] - start[ 1 ] ) * t,
				start[ 2 ] + ( landing[ 2 ] - start[ 2 ] ) * t + 150 * sin( 3.14159 * t ) );
			self forceteleport( point );
			wait( 0.05 );
		}
		codolprintln( "CoDOL zarena heavy leap end at " + self.origin +
			" (asked " + landing + ")" );
	}

	origin = self.origin + ( 0, 0, 24 );
	if ( isDefined( level.zarena_goliath_stomp_fx ) )
		playFX( level.zarena_goliath_stomp_fx, origin );
	else if ( isDefined( level.zarena_goliath_smash_fx ) )
		playFX( level.zarena_goliath_smash_fx, origin );
	radiusDamage( origin, HEAVY_STOMP_RADIUS, HEAVY_STOMP_DAMAGE, 20, self, "MOD_MELEE" );
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isDefined( p ) && isAlive( p ) && distance( p.origin, origin ) < 600 )
			p codol_cameraQuake( 0.55, 0.35 );
	}
	codolprintln( "CoDOL zarena heavy: stomp from " + self getEntityNumber() );
}

/* Mount the heavy's weapon one frame after the body swap, against the rig the
 * body really has. Candidate tags come from the island zone's own bone/tag list:
 * tag_weapon_right / tag_inhand / j_wrist_ri for a hand carry, j_arm_cannon for
 * the pirate cannon arm. The chosen tag is logged so a wrong one is visible. */
heavy_equip()
{
	wait( 0.1 );
	if ( !isAlive( self ) )
		return;
	tags = [];
	if ( self.zarena_heavy_kind == "cannon" )
	{
		if ( !codol_isModelMounted( "za_island_goliath_pirateship_cannon" ) )
			return;
		tags[ 0 ] = "j_arm_cannon";
		tags[ 1 ] = "tag_weapon_right";
		tags[ 2 ] = "tag_inhand";
		tags[ 3 ] = "j_wrist_ri";
		for ( i = 0; i < tags.size; i++ )
		{
			if ( self codol_hasTag( tags[ i ] ) )
			{
				self attach( "za_island_goliath_pirateship_cannon", tags[ i ], false );
				codolprintln( "CoDOL zarena heavy: cannon on tag '" + tags[ i ] + "'" );
				return;
			}
		}
		codolprintln( "CoDOL zarena heavy: no cannon tag on this body" );
		return;
	}
	if ( !codol_isModelMounted( "c_zom_goliath_melee_beach_sign" ) )
		return;
	/* THE SIGN GOES ON THE WEAPON TAG, per the island's own assembly contract:
	 *   setModel( "za_island_goliath_heavy_tourist" );
	 *   attach( "c_zom_goliath_melee_beach_sign", "tag_weapon_right", true );
	 * The third argument is ignoreCollision for an attachment. tag_weapon_right is
	 * the one tag the body really carries (the cannon path already resolves it),
	 * and an engine attachment follows the hand through every animation, which a
	 * script-moved prop can never do -- that was the "不跟手" report. */
	if ( self codol_hasTag( "tag_weapon_right" ) )
	{
		self attach( "c_zom_goliath_melee_beach_sign", "tag_weapon_right", true );
		codolprintln( "CoDOL zarena heavy: sign attached on tag_weapon_right for " +
			self getEntityNumber() );
		return;
	}
	codolprintln( "CoDOL zarena heavy: no tag_weapon_right on this body" );
}

heavy_sign_carrier( tag )
{
	/* NO endon "death" HERE. It ended this thread the instant the actor died, so
	 * the cleanup at the bottom never ran and the sign stayed standing next to
	 * the corpse ("尸体没了路牌还在"). The loop watches the actor itself and
	 * deletes the prop on the way out. */
	level endon( "zarena_end_game" );
	prop = spawn( "script_model", self.origin );
	if ( !isDefined( prop ) )
		return;
	prop setModel( "c_zom_goliath_melee_beach_sign" );
	prop notSolid();
	/* Registered on the level so the round sweep can retire it too. */
	if ( !isDefined( level.zarena_sign_props ) )
		level.zarena_sign_props = [];
	level.zarena_sign_props[ level.zarena_sign_props.size ] = prop;
	/* HELD IN FRONT OF THE BODY, not at a bone. The tag origin on this rig is up
	 * behind the head (the player's screenshot shows the sign over the shoulder),
	 * and getTagAngles throws here, so the prop also kept world angles and stood
	 * sideways. A fixed offset in front-right of the actor, rotated with its own
	 * angles, puts the sign in the hand and keeps it there while it runs. */
	ticks = 0;
	while ( isDefined( self ) && isAlive( self ) && !level.gameEnded )
	{
		prop.origin = heavy_hand_origin();
		prop.angles = self.angles;
		if ( ticks % 40 == 0 )
			codolprintln( "CoDOL zarena heavy sign at " + prop.origin );
		ticks++;
		wait( 0.05 );
	}
	/* Delete unconditionally on the way out, including the death case: the actor
	 * entity outlives its own death for a few frames as a corpse, so a `while
	 * isAlive` alone can still leave the sign behind. */
	if ( isDefined( prop ) )
		prop delete();
}

/* Where the sign carrier holds the sign: in front of the right hand, at the
 * body's own facing. The rig's own j_wrist_ri tag sits behind the shoulder in
 * this build, so a fixed body-relative offset is what actually reads as "held". */
heavy_hand_origin()
{
	forward = anglesToForward( self.angles );
	right = anglesToRight( self.angles );
	return self.origin + forward * 34 + right * 20 + ( 0, 0, 30 );
}

sweep_corpses()
{
	/* THE SIGN PROP DIES WITH THE BODY. The carrier thread above handles the
	 * normal case; this covers a carrier that was killed some other way (the
	 * animscript's `endon killanimscript`, a round end) so a stray sign can never
	 * outlive the round. */
	if ( isDefined( level.zarena_sign_props ) )
	{
		for ( i = 0; i < level.zarena_sign_props.size; i++ )
		{
			if ( isDefined( level.zarena_sign_props[ i ] ) )
				level.zarena_sign_props[ i ] delete();
		}
		level.zarena_sign_props = [];
	}
	cleared = codol_clearActorCorpses();
	if ( isDefined( level.zarena_corpses ) )
	{
		foreach ( body in level.zarena_corpses )
		{
			if ( isDefined( body ) )
				body delete();
		}
		level.zarena_corpses = [];
	}
	if ( cleared > 0 )
		codolprintln( "CoDOL zarena: swept " + cleared + " corpse(s)" );
}
