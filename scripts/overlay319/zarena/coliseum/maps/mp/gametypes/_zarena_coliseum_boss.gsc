// Zombie Arena - Coliseum (za_coliseum) Aerial EXO Rocket Boss (boss_rocketman).
//
// Authentic retail aerial boss architecture:
//   - Two-entity airborne actor (hidden actor_enemy_zombie_zm with `nophysics`
//     + `teleport()` integrated by getTime() + col_is_aerial=true) synced to
//     `zombie_exo_fullbody_large` prop + thruster FX (switches to damaged
//     thruster below 50% HP) + hand-jet FX. Zero linkTo() on hidden actor.
//   - Flies exact retail cardinal splines:
//       boss_spawn(0,-1312,196) -> boss_intro_start(0,0,448) ->
//       boss_normal_attack_start (N/S/E/W @ R=704, Z=360) ->
//       boss_dive / boss_strafe_left / boss_strafe_right ->
//       boss_stage_attack_start (0,0,512)
//   - Normal weapons: 3x Boss Fireballs + Shootable Homing Head Missile
//     (`zombie_exo_head_missile`, single-settlement mutex).
//   - Stage skills driven strictly by CSV boss_skills:
//       * firestorm: Cross (firestorm1..4), Outer Ring (pattern_1), Converging (pattern_2)
//       * firebomb:  3-Stage Shootable/Breakable Sphere (fireBombColSphereSmall/Medium/Large)
//       * firewave:  Low-altitude 3-lane radial flame fan sweep
//       * firetwins: Twin Flame Meteors along twin_alpha / twin_beta + elite summons
// SPDX-License-Identifier: AGPL-3.0-or-later

precache()
{
	level.col_boss_model = undefined;
	if ( codol_isModelMounted( "zombie_exo_fullbody_large" ) )
	{
		precacheModel( "zombie_exo_fullbody_large" );
		level.col_boss_model = "zombie_exo_fullbody_large";
	}
	else if ( codol_isModelMounted( "zombie_exo_fullbody" ) )
	{
		precacheModel( "zombie_exo_fullbody" );
		level.col_boss_model = "zombie_exo_fullbody";
	}

	level.col_boss_missile_model = undefined;
	if ( codol_isModelMounted( "zombie_exo_head_missile" ) )
	{
		precacheModel( "zombie_exo_head_missile" );
		level.col_boss_missile_model = "zombie_exo_head_missile";
	}

	level.col_boss_firebomb_model = undefined;
	if ( codol_isModelMounted( "fx_za_firebomb_stage1" ) )
	{
		precacheModel( "fx_za_firebomb_stage1" );
		level.col_boss_firebomb_model = "fx_za_firebomb_stage1";
	}

	// 18 verified retail EXO Rocket Boss NCS18 + single-ATR (animtrees/zombie_rocketboss.atr) anims.
	precacheMpAnim( "zom_rocketboss_intro" );
	precacheMpAnim( "zom_rocketboss_idle" );
	precacheMpAnim( "zom_rocketboss_fly_f" );
	precacheMpAnim( "zom_rocketboss_fly_l" );
	precacheMpAnim( "zom_rocketboss_fly_r" );
	precacheMpAnim( "zom_rocketboss_atk_dive" );
	precacheMpAnim( "zom_rocketboss_atk_headthrow" );
	precacheMpAnim( "zom_rocketboss_atk_multi" );
	precacheMpAnim( "zom_rocketboss_special_atk_01_start" );
	precacheMpAnim( "zom_rocketboss_special_atk_01_loop" );
	precacheMpAnim( "zom_rocketboss_special_atk_01_fail" );
	precacheMpAnim( "zom_rocketboss_special_atk_01_success" );
	precacheMpAnim( "zom_rocketboss_special_atk_02_start" );
	precacheMpAnim( "zom_rocketboss_special_atk_02_loop" );
	precacheMpAnim( "zom_rocketboss_special_atk_02_finish" );
	precacheMpAnim( "zom_rocketboss_special_atk_03_circle_start" );
	precacheMpAnim( "zom_rocketboss_special_atk_03_circle_loop" );
	precacheMpAnim( "zom_rocketboss_special_atk_04_callin" );

	level.col_fx_boss_thruster = loadFX( "maps/zombie_arena/fx_za_boss_thruster" );
	level.col_fx_boss_thruster_dmg = loadFX( "maps/zombie_arena/fx_za_boss_thruster_damaged" );
	level.col_fx_boss_takeoff = loadFX( "maps/zombie_arena/fx_za_rocketboss_jetpack_takeoff" );
	level.col_fx_boss_hand_jet = loadFX( "maps/zombie_arena/fx_za_rocketboss_hand_jet_loop" );
	level.col_fx_boss_flame = loadFX( "maps/zombie_arena/fx_za_boss_flamethrower" );
	level.col_fx_boss_death = loadFX( "maps/zombie_arena/fx_za_boss_death_explosion" );
	level.col_fx_boss_firebomb1 = loadFX( "maps/zombie_arena/fx_za_boss_firebomb_stage1" );
	level.col_fx_boss_firebomb2 = loadFX( "maps/zombie_arena/fx_za_boss_firebomb_stage2" );
	level.col_fx_boss_firebomb3 = loadFX( "maps/zombie_arena/fx_za_boss_firebomb_stage3" );
	level.col_fx_boss_firestorm = loadFX( "maps/zombie_arena/fx_za_firestorm_vortex" );
	level.col_fx_boss_firestorm_cloud = loadFX( "maps/zombie_arena/fx_za_firestorm_fire_cloud" );
	level.col_fx_boss_firestorm_tell = loadFX( "zombie/arena/boss_firestorm_tell" );
	level.col_fx_boss_firewave = loadFX( "shrines/firewave_attack" );
	level.col_fx_boss_twin_trail = loadFX( "zombie/arena/teleport_trail" );
	level.col_fx_boss_twin_flash = loadFX( "zombie/arena/teleport_flash" );
	level.col_fx_fireworks_rocket = loadFX( "maps/zombie_arena/fx_za_fireworks_rocket" );

	// Cache authored firestorm cross points (firestorm1..4).
	level.col_boss_firestorm_pts = [];
	for ( g = 1; g <= 4; g++ )
	{
		arr = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "firestorm" + g, "targetname" );
		if ( isDefined( arr ) )
		{
			for ( i = 0; i < arr.size; i++ )
			{
				if ( isDefined( arr[ i ].origin ) )
					level.col_boss_firestorm_pts[ level.col_boss_firestorm_pts.size ] = arr[ i ].origin;
			}
		}
	}
	if ( level.col_boss_firestorm_pts.size < 1 )
	{
		level.col_boss_firestorm_pts[ 0 ] = ( 0, 560, 200 );
		level.col_boss_firestorm_pts[ 1 ] = ( 0, -560, 200 );
		level.col_boss_firestorm_pts[ 2 ] = ( 560, 0, 200 );
		level.col_boss_firestorm_pts[ 3 ] = ( -560, 0, 200 );
	}

	level.col_boss_impact_pt = ( -360, 0, 310 );
	imp = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "fireBombImpactPoint", "targetname" );
	if ( isDefined( imp ) && imp.size > 0 && isDefined( imp[ 0 ].origin ) )
		level.col_boss_impact_pt = ( imp[ 0 ].origin[ 0 ], imp[ 0 ].origin[ 1 ], 310 );

	level.col_boss_stage_pt = ( 0, 0, 480 );
	stg = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "boss_stage_attack_start", "targetname" );
	if ( isDefined( stg ) && stg.size > 0 && isDefined( stg[ 0 ].origin ) )
		level.col_boss_stage_pt = stg[ 0 ].origin;

	level.col_twin_alpha_start = ( 480, 864, 1100 );
	level.col_twin_alpha_end = ( 480, 864, 200 );
	level.col_twin_beta_start = ( -480, -864, 1100 );
	level.col_twin_beta_end = ( -480, -864, 200 );
	ta_s = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "twin_alpha_start", "targetname" );
	if ( isDefined( ta_s ) && ta_s.size > 0 && isDefined( ta_s[ 0 ].origin ) )
		level.col_twin_alpha_start = ta_s[ 0 ].origin;
	ta_e = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "twin_alpha_end", "targetname" );
	if ( isDefined( ta_e ) && ta_e.size > 0 && isDefined( ta_e[ 0 ].origin ) )
		level.col_twin_alpha_end = ta_e[ 0 ].origin + ( 0, 0, 8 );
	tb_s = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "twin_beta_start", "targetname" );
	if ( isDefined( tb_s ) && tb_s.size > 0 && isDefined( tb_s[ 0 ].origin ) )
		level.col_twin_beta_start = tb_s[ 0 ].origin;
	tb_e = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "twin_beta_end", "targetname" );
	if ( isDefined( tb_e ) && tb_e.size > 0 && isDefined( tb_e[ 0 ].origin ) )
		level.col_twin_beta_end = tb_e[ 0 ].origin + ( 0, 0, 8 );

	// Cache base-map shootable fireBombColSphereSmall/Medium/Large brushmodels.
	init_firebomb_spheres();
}

boss_play_anim( anim_name )
{
	maps\mp\gametypes\_zarena_coliseum_specials::play_prop_anim( self, anim_name );
}

init_firebomb_spheres()
{
	level.col_fb_spheres = [];
	names = [];
	names[ 0 ] = "fireBombColSphereSmall";
	names[ 1 ] = "fireBombColSphereMedium";
	names[ 2 ] = "fireBombColSphereLarge";
	for ( i = 0; i < names.size; i++ )
	{
		arr = getEntArray( names[ i ], "targetname" );
		if ( isDefined( arr ) && arr.size > 0 )
		{
			s = arr[ 0 ];
			s.col_parked_origin = s.origin;
			s notSolid();
			s setCanDamage( false );
			s hide();
			level.col_fb_spheres[ i ] = s;
		}
	}
}

park_all_firebomb_spheres()
{
	if ( !isDefined( level.col_fb_spheres ) )
		return;
	for ( i = 0; i < level.col_fb_spheres.size; i++ )
	{
		s = level.col_fb_spheres[ i ];
		if ( !isDefined( s ) )
			continue;
		s notify( "col_fb_stage_done" );
		s setCanDamage( false );
		s notSolid();
		s hide();
		if ( isDefined( s.col_parked_origin ) )
			s.origin = s.col_parked_origin;
	}
}

boss_hud_update( boss )
{
	level endon( "zarena_end_game" );
	last_pct = -1;
	damaged_fx_switched = false;

	while ( !level.gameEnded && isDefined( boss ) && isAlive( boss ) &&
	        isDefined( level.zarena_boss_alive ) && level.zarena_boss_alive )
	{
		pct = 0;
		if ( isDefined( boss.maxhealth ) && boss.maxhealth > 0 && isDefined( boss.health ) && boss.health > 0 )
			pct = int( boss.health * 100 / boss.maxhealth );
		if ( pct < 0 )
			pct = 0;
		if ( pct > 100 )
			pct = 100;
		if ( pct != last_pct )
		{
			last_pct = pct;
			maps\mp\gametypes\_zarena_coliseum::coliseum_set_dvar( "3449", pct );
			maps\mp\gametypes\_zarena_coliseum::coliseum_set_dvar( "3448", 1 );
		}
		// Switch thruster visual to damaged smoking jet below 50% HP.
		if ( !damaged_fx_switched && pct <= 50 && isDefined( boss.col_fx_carrier ) &&
		     isDefined( level.col_fx_boss_thruster_dmg ) && level.col_fx_boss_thruster_dmg > 0 )
		{
			damaged_fx_switched = true;
			if ( isDefined( boss.col_fx_handle ) && boss.col_fx_handle > 0 )
				stopFxOnTag( boss.col_fx_handle, boss.col_fx_carrier, "tag_origin" );
			playFxOnTag( level.col_fx_boss_thruster_dmg, boss.col_fx_carrier, "tag_origin" );
			boss.col_fx_handle = level.col_fx_boss_thruster_dmg;
		}
		wait( 0.1 );
	}
	maps\mp\gametypes\_zarena_coliseum::coliseum_set_dvar( "3448", 0 );
	maps\mp\gametypes\_zarena_coliseum::coliseum_set_dvar( "3449", 0 );
}

spawn_rocket_boss( boss_skills_str, mode_key )
{
	if ( !isDefined( level.zarena_spawner ) )
		return undefined;
	boss = level.zarena_spawner spawnActor();
	if ( !isDefined( boss ) )
		return undefined;

	players = getPlayers();
	pcount = 1;
	if ( isDefined( players ) && players.size > 1 )
		pcount = players.size;

	hp = 4800 + ( pcount - 1 ) * 2400;
	mk = "recruit";
	if ( isDefined( mode_key ) )
		mk = toLower( "" + mode_key );
	if ( mk == "veteran" || mk == "1" )
		hp = int( hp * 1.35 );
	else if ( mk == "hero" || mk == "unlimited" || mk == "2" || mk == "3" )
		hp = int( hp * 1.65 );

	spawn_pt = ( 0, -1100, 260 );
	boss hide();
	boss detachAll();
	boss forceTeleport( spawn_pt, ( 0, 90, 0 ) );
	boss.col_last_origin = spawn_pt;
	boss.targetname = "zarena_skill_special";
	boss.is_zombie = true;
	boss.zarena_species = "boss_rocketman";
	boss.zarena_is_elite = true;
	boss.zarena_is_boss = true;
	boss.col_is_aerial = true;
	boss.col_transformed = true;
	boss.zarena_spawn_wave = level.zarena_current_wave;
	boss.zarena_death_counted = false;
	boss.maxhealth = hp;
	boss.health = hp;
	boss.ignoreSuppression = true;
	boss.suppressionThreshold = 1;
	boss.noDodgeMove = true;
	boss.disableArrivals = true;
	boss.disableExits = true;
	boss.grenadeawareness = 0;
	boss.badplaceawareness = 0;
	boss.dropweapon = false;
	boss.allowdeath = true;
	// Disable ground locomotion so scripted 3D flight splines own Boss coordinates.
	boss.ignoreall = true;
	boss.ignoreme = false;
	boss.meleeAttackDist = 0;
	boss.pathEnemyFightDist = 0;
	boss.stopAnimDistSq = 0;
	if ( !isDefined( boss.animname ) )
		boss.animname = "zombie";
	if ( !isDefined( boss.has_legs ) )
		boss.has_legs = true;
	boss animmode( "nophysics" );

	if ( isDefined( level.col_boss_model ) )
	{
		prop = spawn( "script_model", boss.origin );
		if ( isDefined( prop ) )
		{
			prop setModel( level.col_boss_model );
			prop notSolid();
			prop.angles = boss.angles;
			boss.col_visual_prop = prop;
			boss boss_play_anim( "zom_rocketboss_intro" );
			level thread maps\mp\gametypes\_zarena_coliseum_specials::sync_follower_prop( boss, prop, 0, false );
			level thread maps\mp\gametypes\_zarena_coliseum_specials::visual_prop_guard( boss );
		}
		else
		{
			boss show();
		}
	}
	else
	{
		boss show();
	}

	carrier = spawn( "script_model", boss.origin + ( 0, 0, 64 ) );
	if ( isDefined( carrier ) )
	{
		carrier setModel( "tag_origin" );
		carrier notSolid();
		boss.col_fx_carrier = carrier;
		level thread maps\mp\gametypes\_zarena_coliseum_specials::sync_follower_prop( boss, carrier, 64, false );
		level thread attach_boss_thruster_fx( boss );
	}

	level.zarena_boss = boss;
	level.zarena_boss_alive = true;
	level.zarena_enemies[ level.zarena_enemies.size ] = boss;
	level.zarena_alive = level.zarena_alive + 1;
	level.zarena_spawned = level.zarena_spawned + 1;
	maps\mp\gametypes\_zarena_coliseum::coliseum_update_remaining();

	if ( isDefined( level.col_fx_boss_takeoff ) && level.col_fx_boss_takeoff > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_boss_takeoff, spawn_pt, ( 0, 0, 0 ), 2.0 );
	if ( soundExists( "title_slam" ) )
	{
		foreach ( p in getPlayers() )
		{
			if ( isDefined( p ) )
				p playLocalSound( "title_slam" );
		}
	}
	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p iPrintLnBold( "最终首领：EXO 火箭领主升空降临！" );
	}
	codolprintln( "CoDOL zarena coliseum boss: spawned aerial boss_rocketman hp=" + hp + " skills=[" + boss_skills_str + "]" );

	level thread boss_hud_update( boss );
	level thread watch_boss_death( boss );
	boss thread maps\mp\gametypes\_zarena_coliseum_specials::keep_scripted_flight_mode();
	boss thread boss_aerial_fsm( boss_skills_str, mode_key );
	return boss;
}

attach_boss_thruster_fx( boss )
{
	boss endon( "death" );
	boss endon( "col_cleanup_props" );
	level endon( "zarena_end_game" );

	wait( 0.05 );
	if ( isDefined( boss ) && isAlive( boss ) && isDefined( boss.col_fx_carrier ) &&
	     isDefined( level.col_fx_boss_thruster ) && level.col_fx_boss_thruster > 0 )
	{
		playFxOnTag( level.col_fx_boss_thruster, boss.col_fx_carrier, "tag_origin" );
		boss.col_fx_handle = level.col_fx_boss_thruster;
	}
}

watch_boss_death( boss )
{
	boss waittill( "death", attacker );
	park_all_firebomb_spheres();
	maps\mp\gametypes\_zarena_coliseum::coliseum_reset_vision( 0.8 );

	if ( isDefined( boss ) && ( ( isDefined( boss.zarena_culled ) && boss.zarena_culled ) ||
	                            ( isDefined( boss.zarena_death_counted ) && boss.zarena_death_counted ) ) )
		return;

	death_pos = ( 0, 0, 360 );
	if ( isDefined( boss ) )
	{
		if ( isDefined( boss.origin ) )
			death_pos = boss.origin + ( 0, 0, 48 );
		else if ( isDefined( boss.col_last_origin ) )
			death_pos = boss.col_last_origin + ( 0, 0, 48 );
		boss.zarena_death_counted = true;
		boss.ignoreme = true;
		boss hide();
		maps\mp\gametypes\_zarena_coliseum_specials::cleanup_visual_props( boss );
		if ( isDefined( boss.col_firestorm_carriers ) )
		{
			for ( i = 0; i < boss.col_firestorm_carriers.size; i++ )
				maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( boss.col_firestorm_carriers[ i ] );
			boss.col_firestorm_carriers = undefined;
		}
	}

	level.zarena_boss_alive = false;
	level.zarena_boss = undefined;
	maps\mp\gametypes\_zarena_coliseum::coliseum_set_dvar( "3448", 0 );
	maps\mp\gametypes\_zarena_coliseum::coliseum_set_dvar( "3449", 0 );

	if ( level.zarena_alive > 0 )
		level.zarena_alive = level.zarena_alive - 1;
	level.zarena_killed = level.zarena_killed + 1;
	maps\mp\gametypes\_zarena_coliseum::coliseum_remove_enemy( boss );
	maps\mp\gametypes\_zarena_coliseum::coliseum_update_remaining();

	if ( isDefined( level.col_fx_boss_death ) && level.col_fx_boss_death > 0 )
		playFx( level.col_fx_boss_death, death_pos );

	credited = maps\mp\gametypes\_zarena_coliseum::coliseum_resolve_kill_attacker( boss, attacker );
	if ( isDefined( credited ) && isPlayer( credited ) )
	{
		if ( !isDefined( credited.kills ) )
			credited.kills = 0;
		credited.kills = credited.kills + 1;
		payer = credited common_scripts\_pve_companion::walletOwner();
		if ( isDefined( payer ) )
		{
			if ( !isDefined( payer.score ) )
				payer.score = 0;
			payer.score = payer.score + 1500;
		}
	}

	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p iPrintLnBold( "EXO 火箭领主已被彻底击毁！" );
	}
	codolprintln( "CoDOL zarena coliseum boss: aerial boss_rocketman defeated" );
	level notify( "coliseum_boss_dead" );
}

// ---------------------------------------------------------------------------
// Retail Boss Cardinal Hover & Dive/Strafe Splines
// ---------------------------------------------------------------------------
cardinal_hover_pt( dir_idx )
{
	// 0=North(0,-704), 1=East(-704,0), 2=South(0,704), 3=West(704,0) @ Z=340
	if ( dir_idx == 0 )
		return ( 0, -704, 340 );
	if ( dir_idx == 1 )
		return ( -704, 0, 340 );
	if ( dir_idx == 2 )
		return ( 0, 704, 340 );
	return ( 704, 0, 340 );
}

run_cardinal_spline( dir_idx, mode )
{
	self endon( "death" );
	self endon( "col_cleanup_props" );
	level endon( "zarena_end_game" );

	pts = [];
	if ( mode == 0 )
	{
		// Retail boss_dive across arena center (Z=360 -> 330 -> opposite side).
		self boss_play_anim( "zom_rocketboss_atk_dive" );
		start_p = cardinal_hover_pt( dir_idx );
		end_p = cardinal_hover_pt( ( dir_idx + 2 ) % 4 );
		pts[ 0 ] = start_p;
		pts[ 1 ] = ( start_p[ 0 ] * 0.5, start_p[ 1 ] * 0.5, 320 );
		pts[ 2 ] = ( 0, 0, 310 );
		pts[ 3 ] = ( end_p[ 0 ] * 0.5, end_p[ 1 ] * 0.5, 330 );
		pts[ 4 ] = end_p;
	}
	else if ( mode == 1 )
	{
		// Retail boss_strafe_left (90 deg arc around R=620, Z=312..340).
		self boss_play_anim( "zom_rocketboss_fly_l" );
		a = cardinal_hover_pt( dir_idx );
		b = cardinal_hover_pt( ( dir_idx + 1 ) % 4 );
		pts[ 0 ] = a;
		pts[ 1 ] = ( ( a[ 0 ] + b[ 0 ] ) * 0.72, ( a[ 1 ] + b[ 1 ] ) * 0.72, 312 );
		pts[ 2 ] = b;
	}
	else
	{
		// Retail boss_strafe_right (90 deg arc opposite).
		self boss_play_anim( "zom_rocketboss_fly_r" );
		a = cardinal_hover_pt( dir_idx );
		b = cardinal_hover_pt( ( dir_idx + 3 ) % 4 );
		pts[ 0 ] = a;
		pts[ 1 ] = ( ( a[ 0 ] + b[ 0 ] ) * 0.72, ( a[ 1 ] + b[ 1 ] ) * 0.72, 312 );
		pts[ 2 ] = b;
	}

	for ( i = 0; i < pts.size; i++ )
	{
		if ( !isAlive( self ) || level.gameEnded )
			return;
		self maps\mp\gametypes\_zarena_coliseum_specials::aerial_glide_to( pts[ i ], 420 );
		// Drop a strafing fireball at midpoint of dive/strafe.
		if ( i == 1 || ( mode == 0 && i == 2 ) )
		{
			t = maps\mp\gametypes\_zarena_coliseum::coliseum_closest_player( self.origin );
			if ( isDefined( t ) && isAlive( self ) && self.health > 0 )
				level thread maps\mp\gametypes\_zarena_coliseum_specials::launch_fx_fireball(
					self, self.origin + ( 0, 0, 24 ), t.origin + ( 0, 0, 24 ), 24, 125, true
				);
		}
	}
}

boss_face_closest_player()
{
	t = maps\mp\gametypes\_zarena_coliseum::coliseum_closest_player( self.origin );
	if ( isDefined( t ) )
	{
		ang = vectorToAngles( t.origin - self.origin );
		self teleport( self.origin, ( 0, ang[ 1 ], 0 ) );
	}
}

// ---------------------------------------------------------------------------
// Main Aerial Boss FSM: INTRO -> HOVER_ENGAGE -> SPLINE -> STAGE_ATTACK -> RECOVER
// ---------------------------------------------------------------------------
boss_aerial_fsm( boss_skills_str, mode_key )
{
	self endon( "death" );
	self endon( "col_cleanup_props" );
	level endon( "zarena_end_game" );

	raw_skills = strTok( boss_skills_str, " " );
	enabled_skills = [];
	for ( i = 0; i < raw_skills.size; i++ )
	{
		sk = raw_skills[ i ];
		if ( sk == "firestorm" || sk == "firebomb" || sk == "firewave" || sk == "firetwins" )
			enabled_skills[ enabled_skills.size ] = sk;
	}

	// INTRO ascent to boss_intro_start (0, 0, 448) then cardinal hover.
	self boss_play_anim( "zom_rocketboss_intro" );
	self maps\mp\gametypes\_zarena_coliseum_specials::aerial_glide_to( ( 0, 0, 448 ), 360 );
	self boss_face_closest_player();
	self boss_play_anim( "zom_rocketboss_idle" );
	wait( 1.5 );

	dir_idx = 0;
	skill_cursor = 0;
	firestorm_pattern = 0;

	for ( ;; )
	{
		if ( !isAlive( self ) || level.gameEnded )
			return;

		// 1. HOVER_ENGAGE at cardinal position (clear DPS window + volley / head missile).
		hover = cardinal_hover_pt( dir_idx );
		self boss_play_anim( "zom_rocketboss_fly_f" );
		self maps\mp\gametypes\_zarena_coliseum_specials::aerial_glide_to( hover, 360 );
		if ( !isAlive( self ) || level.gameEnded )
			return;
		self boss_face_closest_player();

		t = maps\mp\gametypes\_zarena_coliseum::coliseum_closest_player( self.origin );
		if ( isDefined( t ) )
		{
			if ( skill_cursor % 2 == 0 )
			{
				// 3-round Boss fireball volley.
				self boss_play_anim( "zom_rocketboss_atk_multi" );
				for ( s = 0; s < 3; s++ )
				{
					if ( !isAlive( self ) || self.health <= 0 || level.gameEnded )
						return;
					self boss_face_closest_player();
					spread = ( ( s - 1 ) * 75, ( s - 1 ) * 45, 0 );
					level thread maps\mp\gametypes\_zarena_coliseum_specials::launch_fx_fireball(
						self, self.origin + ( 0, 0, 32 ), t.origin + spread + ( 0, 0, 24 ), 28, 135, true
					);
					wait( 0.4 );
				}
			}
			else
			{
				// Shootable Homing Head Missile (zombie_exo_head_missile).
				self boss_play_anim( "zom_rocketboss_atk_headthrow" );
				level thread launch_homing_head_missile( self, t, mode_key );
			}
		}

		self boss_play_anim( "zom_rocketboss_idle" );
		wait( 2.0 );
		if ( !isAlive( self ) || level.gameEnded )
			return;

		// 2. SPLINE_MANEUVER: dive or strafe left/right around the arena.
		maneuver = skill_cursor % 3;
		self run_cardinal_spline( dir_idx, maneuver );
		if ( maneuver == 0 )
			dir_idx = ( dir_idx + 2 ) % 4;
		else if ( maneuver == 1 )
			dir_idx = ( dir_idx + 1 ) % 4;
		else
			dir_idx = ( dir_idx + 3 ) % 4;

		if ( !isAlive( self ) || level.gameEnded )
			return;

		// 3. STAGE_ATTACK at boss_stage_attack_start (0, 0, 512) + info_card_stageattack.
		if ( enabled_skills.size > 0 )
		{
			chosen = enabled_skills[ skill_cursor % enabled_skills.size ];
			stage_pt = ( 0, 0, 480 );
			if ( isDefined( level.col_boss_stage_pt ) )
				stage_pt = level.col_boss_stage_pt;
			self boss_play_anim( "zom_rocketboss_fly_f" );
			self maps\mp\gametypes\_zarena_coliseum_specials::aerial_glide_to( stage_pt, 380 );
			if ( !isAlive( self ) || level.gameEnded )
				return;
			self boss_face_closest_player();
			level thread maps\mp\gametypes\_zarena_coliseum_spectacle::show_info_card( "stageattack", 4.5 );

			if ( chosen == "firestorm" )
			{
				self exec_skill_firestorm( firestorm_pattern );
				firestorm_pattern++;
			}
			else if ( chosen == "firebomb" )
				self exec_skill_firebomb( mode_key );
			else if ( chosen == "firewave" )
				self exec_skill_firewave();
			else if ( chosen == "firetwins" )
				self exec_skill_firetwins( mode_key );
			maps\mp\gametypes\_zarena_coliseum::coliseum_reset_vision( 0.8 );
		}
		skill_cursor++;

		// 4. RECOVER: hover lower at Z=310 for a generous 3.5s player DPS window.
		if ( !isAlive( self ) || level.gameEnded )
			return;
		self boss_play_anim( "zom_rocketboss_fly_f" );
		self maps\mp\gametypes\_zarena_coliseum_specials::aerial_glide_to( ( 0, 0, 310 ), 320 );
		self boss_face_closest_player();
		self boss_play_anim( "zom_rocketboss_idle" );
		wait( 3.5 );
	}
}

// ---------------------------------------------------------------------------
// Shootable Homing Head Missile (zombie_exo_head_missile, single-settlement)
// ---------------------------------------------------------------------------
launch_homing_head_missile( boss, target, mode_key )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );
	wave = level.zarena_current_wave;

	if ( !isDefined( boss ) || !isAlive( boss ) || !isDefined( target ) )
		return;
	start = boss.origin + ( 0, 0, 56 );

	missile = spawn( "script_model", start );
	if ( !isDefined( missile ) )
		return;
	if ( isDefined( level.col_boss_missile_model ) )
		missile setModel( level.col_boss_missile_model );
	else
		missile setModel( "tag_origin" );
	missile solid();
	missile.health = 100000;
	missile setCanDamage( true );
	missile.col_resolved = false;
	missile.col_hp_left = 120;
	if ( mode_key == "veteran" )
		missile.col_hp_left = 160;
	else if ( mode_key == "hero" || mode_key == "unlimited" )
		missile.col_hp_left = 200;

	maps\mp\gametypes\_zarena_coliseum::coliseum_register_fx_carrier( missile, 0, wave );
	level thread watch_missile_shootdown( missile );

	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p iPrintLnBold( "警告：追踪导弹已发射！可开火击落或机动闪避！" );
	}

	wait( 0.05 );
	if ( !isDefined( missile ) || missile.col_resolved || level.gameEnded )
		return;
	if ( isDefined( level.col_fx_fireball_proj ) && level.col_fx_fireball_proj > 0 )
	{
		playFxOnTag( level.col_fx_fireball_proj, missile, "tag_origin" );
		if ( isDefined( missile.col_fx_rec ) )
			missile.col_fx_rec.fx = level.col_fx_fireball_proj;
	}

	// Track target up to 7.0s at 340 u/s (retail 400 u/s, tuned so players can shoot/dodge).
	deadline = getTime() + 7000;
	last = getTime();
	while ( isDefined( missile ) && !missile.col_resolved && !level.gameEnded &&
	        level.zarena_wave_active && level.zarena_current_wave == wave && getTime() < deadline )
	{
		if ( !isDefined( target ) || !isAlive( target ) || maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( target ) )
		{
			target = maps\mp\gametypes\_zarena_coliseum::coliseum_closest_player( missile.origin );
			if ( !isDefined( target ) )
				break;
		}
		dest = target.origin + ( 0, 0, 42 );
		delta = dest - missile.origin;
		dist = length( delta );
		if ( dist <= 48 )
		{
			// Single-settlement mutex: only detonate if not already shot down.
			if ( !missile.col_resolved )
			{
				missile.col_resolved = true;
				missile notify( "col_missile_done" );
				detonate_head_missile( boss, missile.origin, 42, 115 );
				maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( missile );
			}
			return;
		}
		now = getTime();
		dt = ( now - last ) / 1000.0;
		last = now;
		if ( dt < 0.016 )
			dt = 0.05;
		if ( dt > 0.2 )
			dt = 0.2;
		step = 340.0 * dt;
		if ( step > dist )
			step = dist;
		next = missile.origin + vectorNormalize( delta ) * step;
		missile moveTo( next, 0.05, 0, 0 );
		missile.angles = vectorToAngles( delta );
		wait( 0.05 );
	}

	if ( isDefined( missile ) && !missile.col_resolved )
	{
		missile.col_resolved = true;
		missile notify( "col_missile_done" );
		if ( isDefined( level.col_fx_fireball_exp ) && level.col_fx_fireball_exp > 0 )
			playFx( level.col_fx_fireball_exp, missile.origin );
		maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( missile );
	}
}

watch_missile_shootdown( missile )
{
	missile endon( "col_missile_done" );
	missile endon( "death" );
	level endon( "zarena_end_game" );

	while ( isDefined( missile ) && !missile.col_resolved )
	{
		missile waittill( "damage", amount, attacker );
		if ( !isDefined( missile ) || missile.col_resolved )
			return;
		if ( !isDefined( attacker ) || !isPlayer( attacker ) || !isAlive( attacker ) || amount <= 0 )
		{
			missile.health = 100000;
			continue;
		}
		missile.health = 100000;
		missile.col_hp_left = missile.col_hp_left - amount;
		killed = ( missile.col_hp_left <= 0 );
		attacker thread maps\mp\gametypes\_zarena_coliseum::coliseum_show_hitmarker( false, killed );
		attacker maps\mp\gametypes\_zarena_coliseum::coliseum_record_damage_popup( missile, amount, missile.origin + ( 0, 0, 16 ), false, killed );
		if ( killed && !missile.col_resolved )
		{
			missile.col_resolved = true;
			missile notify( "col_missile_done" );
			pos = missile.origin;
			if ( isDefined( level.col_fx_fireball_exp ) && level.col_fx_fireball_exp > 0 )
				playFx( level.col_fx_fireball_exp, pos );
			if ( soundExists( "shroom_fire" ) )
				playSoundAtPosition( "shroom_fire", pos );
			payer = attacker common_scripts\_pve_companion::walletOwner();
			if ( isDefined( payer ) )
			{
				if ( !isDefined( payer.score ) )
					payer.score = 0;
				payer.score = payer.score + 200;
				payer iPrintLn( "成功击落追踪导弹！+200 分" );
			}
			maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( missile );
			return;
		}
	}
}

detonate_head_missile( boss, pos, dmg, radius )
{
	if ( isDefined( level.col_fx_fireball_exp ) && level.col_fx_fireball_exp > 0 )
		playFx( level.col_fx_fireball_exp, pos );
	if ( soundExists( "shroom_fire" ) )
		playSoundAtPosition( "shroom_fire", pos );

	r2 = radius * radius;
	foreach ( player in getPlayers() )
	{
		if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
			continue;
		if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
			continue;
		if ( distanceSquared( player.origin, pos ) <= r2 )
			player doDamage( dmg, pos, boss, boss, 0, "MOD_PROJECTILE_SPLASH", 0, "none" );
	}
}

// ---------------------------------------------------------------------------
// Stage Skill 1: Firestorm (rotates Cross / Outer Ring pattern_1 / Converging pattern_2)
// ---------------------------------------------------------------------------
firestorm_pattern_pts( pattern_idx )
{
	pts = [];
	m = pattern_idx % 3;
	if ( m == 1 )
	{
		// Retail pattern_1 outer ring (R=1024, 8 spaced points so gaps stay dodgeable).
		pts[ 0 ] = ( 0, -960, 200 );
		pts[ 1 ] = ( -720, -720, 200 );
		pts[ 2 ] = ( -960, 0, 200 );
		pts[ 3 ] = ( -720, 720, 200 );
		pts[ 4 ] = ( 0, 960, 200 );
		pts[ 5 ] = ( 720, 720, 200 );
		pts[ 6 ] = ( 960, 0, 200 );
		pts[ 7 ] = ( 720, -720, 200 );
		return pts;
	}
	if ( m == 2 )
	{
		// Retail pattern_2 converging mid-ring (R=620, 6 points).
		pts[ 0 ] = ( 0, 620, 200 );
		pts[ 1 ] = ( 540, 310, 200 );
		pts[ 2 ] = ( 540, -310, 200 );
		pts[ 3 ] = ( 0, -620, 200 );
		pts[ 4 ] = ( -540, -310, 200 );
		pts[ 5 ] = ( -540, 310, 200 );
		return pts;
	}
	// Retail firestorm1..4 cross (6 spaced points from authored array).
	total = level.col_boss_firestorm_pts.size;
	stride = int( total / 6 );
	if ( stride < 1 )
		stride = 1;
	offset = randomInt( total );
	for ( k = 0; k < 6 && k < total; k++ )
		pts[ pts.size ] = level.col_boss_firestorm_pts[ ( offset + k * stride ) % total ];
	return pts;
}

exec_skill_firestorm( pattern_idx )
{
	self endon( "death" );
	level endon( "zarena_end_game" );

	pts = firestorm_pattern_pts( pattern_idx );
	self boss_play_anim( "zom_rocketboss_special_atk_03_circle_start" );
	maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "boss_firestorm", 0.8 );

	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p iPrintLnBold( "舞台大招：烈焰风暴预警！寻找安全缺口！" );
	}
	for ( i = 0; i < pts.size; i++ )
	{
		if ( isDefined( level.col_fx_boss_firestorm_tell ) && level.col_fx_boss_firestorm_tell > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_boss_firestorm_tell, pts[ i ], ( 0, 0, 0 ), 2.0 );
	}

	wait( 2.0 );
	if ( !isAlive( self ) || level.gameEnded )
		return;
	self boss_play_anim( "zom_rocketboss_special_atk_03_circle_loop" );

	wave = level.zarena_current_wave;
	carriers = [];
	self.col_firestorm_carriers = [];
	for ( i = 0; i < pts.size; i++ )
	{
		c = spawn( "script_model", pts[ i ] );
		if ( isDefined( c ) )
		{
			c setModel( "tag_origin" );
			c notSolid();
			maps\mp\gametypes\_zarena_coliseum::coliseum_register_fx_carrier( c, 0, wave );
			carriers[ carriers.size ] = c;
			self.col_firestorm_carriers[ self.col_firestorm_carriers.size ] = c;
		}
	}
	wait( 0.05 );
	if ( !isAlive( self ) || level.gameEnded )
	{
		for ( i = 0; i < carriers.size; i++ )
			maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( carriers[ i ] );
		self.col_firestorm_carriers = undefined;
		return;
	}
	if ( isDefined( level.col_fx_boss_firestorm ) && level.col_fx_boss_firestorm > 0 )
	{
		for ( i = 0; i < carriers.size; i++ )
		{
			if ( isDefined( carriers[ i ] ) )
			{
				playFxOnTag( level.col_fx_boss_firestorm, carriers[ i ], "tag_origin" );
				if ( isDefined( carriers[ i ].col_fx_rec ) )
					carriers[ i ].col_fx_rec.fx = level.col_fx_boss_firestorm;
			}
		}
	}

	end_time = getTime() + 4500;
	while ( isAlive( self ) && !level.gameEnded && getTime() < end_time )
	{
		foreach ( player in getPlayers() )
		{
			if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
				continue;
			if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
				continue;
			for ( i = 0; i < pts.size; i++ )
			{
				if ( distanceSquared( player.origin, pts[ i ] ) <= 120 * 120 )
				{
					player doDamage( 15, pts[ i ], self, self, 0, "MOD_GRENADE_SPLASH", 0, "none" );
					break;
				}
			}
		}
		wait( 0.5 );
	}

	for ( i = 0; i < carriers.size; i++ )
		maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( carriers[ i ] );
	self.col_firestorm_carriers = undefined;
}

// ---------------------------------------------------------------------------
// Stage Skill 2: 3-Stage Shootable/Breakable Firebomb (fireBombColSphereSmall/Med/Large)
// Only the active stage sphere is damageable; shooting it down before Stage 3
// ends cancels the blast, awards +500 score, and staggers Boss for 2.5s!
// ---------------------------------------------------------------------------
exec_skill_firebomb( mode_key )
{
	self endon( "death" );
	level endon( "zarena_end_game" );

	impact = level.col_boss_impact_pt;
	players = getPlayers();
	pcount = 1;
	if ( isDefined( players ) && players.size > 1 )
		pcount = players.size;

	state = spawnStruct();
	state.hp_left = 320 + ( pcount - 1 ) * 160;
	if ( mode_key == "veteran" )
		state.hp_left = int( state.hp_left * 1.25 );
	else if ( mode_key == "hero" || mode_key == "unlimited" )
		state.hp_left = int( state.hp_left * 1.5 );
	state.destroyed = false;
	state.breaker = undefined;

	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p iPrintLnBold( "舞台大招：高能聚变火球成型中！集火打爆核心阻止爆炸！" );
	}
	self boss_play_anim( "zom_rocketboss_special_atk_01_start" );
	maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "boss_firebomb", 0.8 );

	// Visual core prop at fireBombImpactPoint.
	core = spawn( "script_model", impact );
	if ( isDefined( core ) )
	{
		if ( isDefined( level.col_boss_firebomb_model ) )
			core setModel( level.col_boss_firebomb_model );
		else
			core setModel( "tag_origin" );
		core notSolid();
		maps\mp\gametypes\_zarena_coliseum::coliseum_register_fx_carrier( core, 0, level.zarena_current_wave );
	}

	stage_fxs = [];
	stage_fxs[ 0 ] = level.col_fx_boss_firebomb1;
	stage_fxs[ 1 ] = level.col_fx_boss_firebomb2;
	stage_fxs[ 2 ] = level.col_fx_boss_firebomb3;

	for ( stage = 0; stage < 3; stage++ )
	{
		if ( !isAlive( self ) || level.gameEnded || state.destroyed )
			break;
		if ( stage == 1 )
			self boss_play_anim( "zom_rocketboss_special_atk_01_loop" );
		park_all_firebomb_spheres();
		if ( isDefined( stage_fxs[ stage ] ) && stage_fxs[ stage ] > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( stage_fxs[ stage ], impact, ( 0, 0, 0 ), 1.7 );

		// Activate only the current stage's brush collision sphere.
		if ( isDefined( level.col_fb_spheres ) && isDefined( level.col_fb_spheres[ stage ] ) )
		{
			sp = level.col_fb_spheres[ stage ];
			sp.origin = impact;
			sp show();
			sp solid();
			sp.health = 100000;
			sp setCanDamage( true );
			level thread watch_firebomb_sphere_damage( sp, state );
		}

		// Hold 1.6s per stage (4.8s total window to shoot it down).
		stage_end = getTime() + 1600;
		while ( isAlive( self ) && !level.gameEnded && !state.destroyed && getTime() < stage_end )
			wait( 0.05 );
	}

	park_all_firebomb_spheres();
	maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( core );

	if ( !isAlive( self ) || level.gameEnded )
		return;

	if ( state.destroyed )
	{
		self boss_play_anim( "zom_rocketboss_special_atk_01_fail" );
		if ( isDefined( level.col_fx_fireball_exp ) && level.col_fx_fireball_exp > 0 )
			playFx( level.col_fx_fireball_exp, impact );
		if ( isDefined( state.breaker ) && isPlayer( state.breaker ) )
		{
			payer = state.breaker common_scripts\_pve_companion::walletOwner();
			if ( isDefined( payer ) )
			{
				if ( !isDefined( payer.score ) )
					payer.score = 0;
				payer.score = payer.score + 500;
			}
		}
		foreach ( p in getPlayers() )
		{
			if ( isDefined( p ) )
			{
				p iPrintLnBold( "核心火球已被击碎！领主陷入短暂硬直！" );
				if ( soundExists( "crowd_cheer" ) )
					p playLocalSound( "crowd_cheer" );
			}
		}
		wait( 2.5 );
		return;
	}

	// Undestroyed -> full stage-3 detonation across the arena!
	self boss_play_anim( "zom_rocketboss_special_atk_01_success" );
	if ( isDefined( level.col_fx_boss_firestorm_cloud ) && level.col_fx_boss_firestorm_cloud > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_boss_firestorm_cloud, impact, ( 0, 0, 0 ), 2.2 );
	if ( isDefined( level.col_fx_fireball_exp ) && level.col_fx_fireball_exp > 0 )
		playFx( level.col_fx_fireball_exp, impact );
	if ( soundExists( "exp_airstrike_bomb" ) )
		playSoundAtPosition( "exp_airstrike_bomb", impact );

	foreach ( player in getPlayers() )
	{
		if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
			continue;
		if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
			continue;
		d2 = distanceSquared( player.origin, impact );
		if ( d2 <= 360 * 360 )
			player doDamage( 46, impact, self, self, 0, "MOD_GRENADE_SPLASH", 0, "none" );
		else if ( d2 <= 620 * 620 )
			player doDamage( 22, impact, self, self, 0, "MOD_GRENADE_SPLASH", 0, "none" );
	}
}

watch_firebomb_sphere_damage( sphere, state )
{
	sphere endon( "col_fb_stage_done" );
	level endon( "zarena_end_game" );

	while ( isDefined( sphere ) && !state.destroyed )
	{
		sphere waittill( "damage", amount, attacker );
		if ( !isDefined( sphere ) || state.destroyed )
			return;
		if ( !isDefined( attacker ) || !isPlayer( attacker ) || !isAlive( attacker ) || amount <= 0 )
		{
			sphere.health = 100000;
			continue;
		}
		sphere.health = 100000;
		state.hp_left = state.hp_left - amount;
		killed = ( state.hp_left <= 0 );
		attacker thread maps\mp\gametypes\_zarena_coliseum::coliseum_show_hitmarker( false, killed );
		attacker maps\mp\gametypes\_zarena_coliseum::coliseum_record_damage_popup( sphere, amount, sphere.origin + ( 0, 0, 28 ), false, killed );
		if ( killed && !state.destroyed )
		{
			state.destroyed = true;
			state.breaker = attacker;
			return;
		}
	}
}

// ---------------------------------------------------------------------------
// Stage Skill 3: Firewave (3-lane radial flame fan sweep)
// ---------------------------------------------------------------------------
exec_skill_firewave()
{
	self endon( "death" );
	level endon( "zarena_end_game" );

	target = maps\mp\gametypes\_zarena_coliseum::coliseum_closest_player( self.origin );
	if ( !isDefined( target ) )
		return;

	self maps\mp\gametypes\_zarena_coliseum_specials::aerial_glide_to( ( 0, 0, 270 ), 340 );
	if ( !isAlive( self ) || level.gameEnded )
		return;
	self boss_face_closest_player();

	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p iPrintLnBold( "舞台大招：扇形烈焰冲击波横扫！" );
	}
	self boss_play_anim( "zom_rocketboss_special_atk_02_start" );
	maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "boss_firewave", 0.6 );
	if ( isDefined( level.col_fx_boss_flame ) && level.col_fx_boss_flame > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_boss_flame, self.origin + ( 0, 0, 24 ), self.angles, 1.4 );

	base_yaw = vectorToAngles( ( target.origin[ 0 ] - self.origin[ 0 ], target.origin[ 1 ] - self.origin[ 1 ], 0 ) )[ 1 ];
	wait( 1.5 );
	if ( !isAlive( self ) || level.gameEnded )
		return;
	self boss_play_anim( "zom_rocketboss_special_atk_02_loop" );

	// Sweep 3 diverging firewave rays (-26 deg, 0 deg, +26 deg) out to 750u.
	yaws = [];
	yaws[ 0 ] = base_yaw - 26;
	yaws[ 1 ] = base_yaw;
	yaws[ 2 ] = base_yaw + 26;

	for ( step = 1; step <= 5; step++ )
	{
		if ( !isAlive( self ) || level.gameEnded )
			return;
		for ( r = 0; r < yaws.size; r++ )
		{
			dir = anglesToForward( ( 0, yaws[ r ], 0 ) );
			pt = ( self.origin[ 0 ], self.origin[ 1 ], 204 ) + dir * ( step * 145 );
			if ( isDefined( level.col_fx_boss_firewave ) && level.col_fx_boss_firewave > 0 )
				level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_boss_firewave, pt, ( 0, yaws[ r ], 0 ), 1.2 );
			foreach ( player in getPlayers() )
			{
				if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
					continue;
				if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
					continue;
				if ( distanceSquared( player.origin, pt ) <= 115 * 115 )
					player doDamage( 22, pt, self, self, 0, "MOD_GRENADE_SPLASH", 0, "none" );
			}
		}
		wait( 0.25 );
	}
	self boss_play_anim( "zom_rocketboss_special_atk_02_finish" );
}

// ---------------------------------------------------------------------------
// Stage Skill 4: Firetwins (Hero/Unlimited W15 exclusive)
// Exact retail drop pillars: twin_alpha(480,864,1192->192) & twin_beta(-480,-864,1192->192)
// ---------------------------------------------------------------------------
exec_skill_firetwins( mode_key )
{
	self endon( "death" );
	level endon( "zarena_end_game" );

	alpha_start = ( 480, 864, 1100 );
	alpha_end = ( 480, 864, 200 );
	beta_start = ( -480, -864, 1100 );
	beta_end = ( -480, -864, 200 );
	if ( isDefined( level.col_twin_alpha_start ) )
		alpha_start = level.col_twin_alpha_start;
	if ( isDefined( level.col_twin_alpha_end ) )
		alpha_end = level.col_twin_alpha_end;
	if ( isDefined( level.col_twin_beta_start ) )
		beta_start = level.col_twin_beta_start;
	if ( isDefined( level.col_twin_beta_end ) )
		beta_end = level.col_twin_beta_end;

	self boss_play_anim( "zom_rocketboss_special_atk_04_callin" );
	maps\mp\gametypes\_zarena_coliseum::coliseum_set_vision( "boss_firestorm", 0.7 );

	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
			p iPrintLnBold( "舞台大招：双子天火陨落！远离南北对角落点！" );
	}

	if ( isDefined( level.col_fx_boss_firestorm_tell ) && level.col_fx_boss_firestorm_tell > 0 )
	{
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_boss_firestorm_tell, alpha_end, ( 0, 0, 0 ), 1.9 );
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_boss_firestorm_tell, beta_end, ( 0, 0, 0 ), 1.9 );
	}

	level thread drop_firetwin_meteor( self, alpha_start, alpha_end, mode_key );
	level thread drop_firetwin_meteor( self, beta_start, beta_end, mode_key );
	wait( 3.0 );
}

drop_firetwin_meteor( boss, start_pt, end_pt, mode_key )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );
	wave = level.zarena_current_wave;

	meteor = spawn( "script_model", start_pt );
	if ( !isDefined( meteor ) )
		return;
	meteor setModel( "tag_origin" );
	meteor notSolid();
	maps\mp\gametypes\_zarena_coliseum::coliseum_register_fx_carrier( meteor, 0, wave );
	wait( 0.05 );
	if ( isDefined( meteor ) && !level.gameEnded && level.zarena_wave_active && level.zarena_current_wave == wave )
	{
		if ( isDefined( level.col_fx_boss_twin_trail ) && level.col_fx_boss_twin_trail > 0 )
		{
			playFxOnTag( level.col_fx_boss_twin_trail, meteor, "tag_origin" );
			if ( isDefined( meteor.col_fx_rec ) )
				meteor.col_fx_rec.fx = level.col_fx_boss_twin_trail;
		}
		meteor moveTo( end_pt, 1.8 );
		wait( 1.8 );
	}
	maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( meteor );

	if ( level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave )
		return;

	if ( isDefined( level.col_fx_boss_twin_flash ) && level.col_fx_boss_twin_flash > 0 )
		playFx( level.col_fx_boss_twin_flash, end_pt + ( 0, 0, 24 ) );
	if ( isDefined( level.col_fx_fire_shroom ) && level.col_fx_fire_shroom > 0 )
		playFx( level.col_fx_fire_shroom, end_pt + ( 0, 0, 16 ) );
	if ( soundExists( "shroom_fire" ) )
		playSoundAtPosition( "shroom_fire", end_pt );

	foreach ( player in getPlayers() )
	{
		if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
			continue;
		if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
			continue;
		if ( distanceSquared( player.origin, end_pt ) <= 220 * 220 )
			player doDamage( 40, end_pt, boss, boss, 0, "MOD_GRENADE_SPLASH", 0, "none" );
	}

	// Summon 1 fiery sprinter minion at impact if within active actor budget.
	if ( isDefined( boss ) && isAlive( boss ) && level.zarena_alive < 18 )
	{
		hp = maps\mp\gametypes\_zarena_coliseum_waves::wave_health( wave, mode_key );
		minion = maps\mp\gametypes\_zarena_coliseum_specials::spawn_species( "sprinter", end_pt + ( 0, 0, 12 ), hp, "sprint", undefined );
		if ( isDefined( minion ) )
		{
			level.zarena_target_total = level.zarena_target_total + 1;
			maps\mp\gametypes\_zarena_coliseum::coliseum_update_remaining();
		}
	}
}

play_victory_fireworks()
{
	pts = [];
	pts[ 0 ] = ( 260, 260, 280 );
	pts[ 1 ] = ( -260, 260, 280 );
	pts[ 2 ] = ( 260, -260, 280 );
	pts[ 3 ] = ( -260, -260, 280 );

	if ( soundExists( "firework_winner" ) )
	{
		foreach ( p in getPlayers() )
		{
			if ( isDefined( p ) )
				p playLocalSound( "firework_winner" );
		}
	}
	for ( i = 0; i < pts.size; i++ )
	{
		if ( isDefined( level.col_fx_fireworks_rocket ) && level.col_fx_fireworks_rocket > 0 )
			playFx( level.col_fx_fireworks_rocket, pts[ i ] );
		wait( 0.25 );
	}
}
