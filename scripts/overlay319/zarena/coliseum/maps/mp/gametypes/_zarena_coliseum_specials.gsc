// Zombie Arena - Coliseum (za_coliseum) special species factory, aerial flier,
// and Hero W7 / Unlimited W8 MiniBoss encounter.
//
// Covers all authentic Coliseum species:
//   - Grunts (4 civilian/zod/marines models with verified j_spine4)
//   - Dog (Hellhound flame breath + death explosion)
//   - Crawler (Quad wall-drop from crawler_start_lane_1..6 + trail + gas pop)
//   - Nova (Hazmat Smoke toxic cloud + radiation_low shellshock)
//   - Flaming Sprinter (napalm torso + napalm_step trail + blast)
//   - Heavy (Coliseum Goliath + hammer prop + stomp shockwave)
//   - Aerial Flier (Chomper flying via nophysics + teleport across 24 retail
//     flier_goal perches @ Z=464 + difficulty-scaled 1x/3x fireballs)
//   - MiniBoss (Armored Champion with 3448/3449 Boss bar + 50% HP shield phase)
// SPDX-License-Identifier: AGPL-3.0-or-later

precache()
{
	level.col_model_ok = [];
	level.col_model_has_eye = [];
	level.col_model_has_wep_tag = [];
	level.col_model_candidates = [];
	level.col_head_ok = [];

	candidates = [];
	candidates[ 0 ] = "zombie_civ_urban_male_fullbody";
	candidates[ 1 ] = "zombie_civ_female_a_fullbody";
	candidates[ 2 ] = "zombie_marines_fullbody";
	candidates[ 3 ] = "zombie_zod_male_fullbody";
	candidates[ 4 ] = "c_zom_sprinter_body";
	candidates[ 5 ] = "zombie_smoke_hazmat_fullbody";
	candidates[ 6 ] = "c_zom_goliath_melee";
	candidates[ 7 ] = "c_zom_quad_body";

	for ( i = 0; i < candidates.size; i++ )
	{
		m = candidates[ i ];
		if ( codol_isModelMounted( m ) )
		{
			precacheModel( m );
			level.col_model_candidates[ level.col_model_candidates.size ] = m;
		}
	}

	// Precache authentic species-matched head xmodels mounted in za_coliseum.
	heads = [];
	heads[ 0 ] = "zombie_civ_female_a_head";
	heads[ 1 ] = "zombie_smoke_hazmat_head";
	heads[ 2 ] = "c_zom_quad_head";
	heads[ 3 ] = "c_zom_sprinter_head";
	heads[ 4 ] = "c_zom_der_head_4";
	heads[ 5 ] = "c_zom_der_head_5";
	heads[ 6 ] = "zombie_crusader_head";
	for ( i = 0; i < heads.size; i++ )
	{
		hm = heads[ i ];
		if ( codol_isModelMounted( hm ) )
		{
			precacheModel( hm );
			level.col_head_ok[ hm ] = true;
		}
	}

	level.col_goliath_hammer_model = undefined;
	if ( codol_isModelMounted( "c_zom_goliath_melee_hammer" ) )
	{
		precacheModel( "c_zom_goliath_melee_hammer" );
		level.col_goliath_hammer_model = "c_zom_goliath_melee_hammer";
	}

	level.col_flier_model = undefined;
	if ( codol_isModelMounted( "c_zom_chomper_large" ) )
	{
		precacheModel( "c_zom_chomper_large" );
		level.col_flier_model = "c_zom_chomper_large";
	}
	else if ( codol_isModelMounted( "c_zom_chomper" ) )
	{
		precacheModel( "c_zom_chomper" );
		level.col_flier_model = "c_zom_chomper";
	}

	// 6 verified retail Chomper NCS18 + single-ATR (animtrees/zombie_flier.atr) animations.
	precacheMpAnim( "zom_chomper_idle" );
	precacheMpAnim( "zom_chomper_fly_f" );
	precacheMpAnim( "zom_chomper_fly_l" );
	precacheMpAnim( "zom_chomper_fly_r" );
	precacheMpAnim( "zom_chomper_fire" );
	precacheMpAnim( "zom_chomper_fire_multi" );

	precacheShellShock( "radiation_low" );

	// Authentic Coliseum FX verified in za_coliseum.ff.zone ncs_vfx_level.
	level.col_fx_dog_eyes = loadFX( "maps/zombie/fx_zombie_dog_eyes" );
	level.col_fx_dog_flame = loadFX( "maps/zombie_arena/fx_za_hellhound_flamethrower" );
	level.col_fx_dog_mouth = loadFX( "maps/zombie_arena/fx_za_hellhound_mouth_fire" );
	level.col_fx_dog_exp = loadFX( "zombie/arena/dog_explosion" );
	level.col_fx_quad_trail = loadFX( "maps/zombie/fx_zombie_quad_trail" );
	level.col_fx_nova_gas = loadFX( "maps/zombie/fx_zombie_quad_gas_nova6" );
	level.col_fx_nova_spew = loadFX( "zombie/arena/nova_spew_new" );
	level.col_fx_toxic_death = loadFX( "maps/zombie_arena/fx_za_toxic_zombie_death" );
	level.col_fx_napalm_torso = loadFX( "maps/zombie_temple/fx_ztem_napalm_zombie_torso" );
	level.col_fx_napalm_step = loadFX( "zombie/arena/napalm_step" );
	level.col_fx_napalm_impact = loadFX( "zombie/arena/napalm_impact" );
	level.col_fx_fire_shroom = loadFX( "zombie/arena/fire_shroom" );
	level.col_fx_goliath_stomp = loadFX( "maps/zombie_arena/fx_za_goliath_stomp" );
	level.col_fx_jugg_glow = loadFX( "maps/zombie_arena/fx_za_jugg_eye_glow_green" );
	level.col_fx_flier_mouth = loadFX( "maps/zombie_arena/fx_za_flier_mouth_fire" );
	level.col_fx_flier_mouth_lg = loadFX( "maps/zombie_arena/fx_za_flier_mouth_fire_large" );
	level.col_fx_fireball_proj = loadFX( "maps/zombie_arena/fx_za_fireball_projectile" );
	level.col_fx_fireball_proj_lg = loadFX( "maps/zombie_arena/fx_za_fireball_projectile_large" );
	level.col_fx_fireball_exp = loadFX( "maps/zombie_arena/fx_za_energy_ball_explosion" );

	level.col_dog_spawner = spawnActorSpawner( "actor_zombie_dog", ( 0, 0, 0 ) );
	if ( isDefined( level.col_dog_spawner ) )
	{
		level.col_dog_spawner.targetname = "zarena_dog_spawner";
		level.col_dog_spawner setSpawnerTeam( "axis" );
		codolprintln( "CoDOL zarena coliseum specials: dog spawner ready" );
	}
	else
	{
		codolprintln( "CoDOL zarena coliseum specials: dog spawner unavailable; dog will fall back to fast grunt" );
	}

	level.col_flier_spawns = [];
	fsp = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "flier_spawn", "targetname" );
	if ( isDefined( fsp ) )
	{
		for ( i = 0; i < fsp.size; i++ )
		{
			if ( isDefined( fsp[ i ].origin ) )
				level.col_flier_spawns[ level.col_flier_spawns.size ] = fsp[ i ].origin;
		}
	}
	if ( level.col_flier_spawns.size < 1 )
	{
		level.col_flier_spawns[ 0 ] = ( 0, 1400, 380 );
		level.col_flier_spawns[ 1 ] = ( 0, -1400, 380 );
		level.col_flier_spawns[ 2 ] = ( -1400, 128, 380 );
		level.col_flier_spawns[ 3 ] = ( 1400, 128, 380 );
	}

	level.col_flier_goals = [];
	fgoals = maps\mp\gametypes\_zombiemode_utility::get_struct_array( "flier_goal", "script_noteworthy" );
	if ( isDefined( fgoals ) && fgoals.size > 0 )
	{
		for ( i = 0; i < fgoals.size; i++ )
		{
			if ( !isDefined( fgoals[ i ].origin ) )
				continue;
			o = fgoals[ i ].origin;
			z = o[ 2 ];
			if ( z > 440 )
				z = 440;
			level.col_flier_goals[ level.col_flier_goals.size ] = ( o[ 0 ] * 0.85, o[ 1 ] * 0.85, z );
		}
	}
	if ( level.col_flier_goals.size < 4 )
		level.col_flier_goals = flier_ring_goals();
	level thread probe_humanoid_models();
}

play_prop_anim( ent, anim_name )
{
	if ( !isDefined( ent ) || !isDefined( ent.col_visual_prop ) || !isDefined( anim_name ) )
		return;
	if ( isDefined( ent.col_last_anim ) && ent.col_last_anim == anim_name )
		return;
	ent.col_last_anim = anim_name;
	ent.col_visual_prop scriptModelPlayAnim( anim_name );
}

// 12 evenly spaced retail flier_goal elevated ring perches from
// zarena_addon_za_coliseum.ff.type42.ents.txt (R ~ 920..1160, Z = 416..464),
// inset slightly (~0.82x) so every perch stays clear of outer ceiling arches.
flier_ring_goals()
{
	pts = [];
	pts[ 0 ]  = ( 920,  110, 420 );
	pts[ 1 ]  = ( 760,  580, 430 );
	pts[ 2 ]  = ( 360,  890, 420 );
	pts[ 3 ]  = ( -140, 940, 430 );
	pts[ 4 ]  = ( -600, 740, 420 );
	pts[ 5 ]  = ( -920, 360, 430 );
	pts[ 6 ]  = ( -940, -140, 420 );
	pts[ 7 ]  = ( -760, -590, 430 );
	pts[ 8 ]  = ( -380, -870, 420 );
	pts[ 9 ]  = ( 130, -940, 430 );
	pts[ 10 ] = ( 590, -750, 420 );
	pts[ 11 ] = ( 880, -370, 430 );
	return pts;
}

probe_humanoid_models()
{
	level endon( "zarena_end_game" );
	probes = [];
	names = [];
	for ( i = 0; i < level.col_model_candidates.size; i++ )
	{
		m = level.col_model_candidates[ i ];
		p = spawn( "script_model", ( 0, 0, -4096 ) );
		if ( !isDefined( p ) )
			continue;
		p hide();
		p setModel( m );
		probes[ probes.size ] = p;
		names[ names.size ] = m;
	}
	wait( 0.05 );
	passed = 0;
	for ( i = 0; i < probes.size; i++ )
	{
		p = probes[ i ];
		m = names[ i ];
		ok = isDefined( p ) && p codol_hasTag( "j_spine4" );
		has_eye = isDefined( p ) && p codol_hasTag( "tag_eye" );
		has_wep = isDefined( p ) && p codol_hasTag( "tag_weapon_right" );
		level.col_model_ok[ m ] = ok;
		level.col_model_has_eye[ m ] = has_eye;
		level.col_model_has_wep_tag[ m ] = has_wep;
		if ( ok )
			passed++;
		codolprintln( "CoDOL zarena coliseum probe: " + m + " spine4=" + int( ok ) + " eye=" + int( has_eye ) + " wep_r=" + int( has_wep ) );
		if ( isDefined( p ) )
			p delete();
	}
	codolprintln( "CoDOL zarena coliseum specials: humanoid j_spine4 probe passed=" + passed + "/" + probes.size );
}

model_verified_humanoid( name )
{
	return isDefined( level.col_model_ok ) && isDefined( level.col_model_ok[ name ] ) && level.col_model_ok[ name ];
}

model_has_builtin_head( name )
{
	return isDefined( level.col_model_has_eye ) && isDefined( level.col_model_has_eye[ name ] ) && level.col_model_has_eye[ name ];
}

model_has_wep_tag( name )
{
	return isDefined( level.col_model_has_wep_tag ) && isDefined( level.col_model_has_wep_tag[ name ] ) && level.col_model_has_wep_tag[ name ];
}

head_is_ready( name )
{
	return isDefined( level.col_head_ok ) && isDefined( level.col_head_ok[ name ] ) && level.col_head_ok[ name ];
}

// Authoritative body + matching head binding: ALWAYS detachAll() first so
// character_zm_zombie's default hazmat/female head never stays glued onto
// crawlers, goliaths, sprinters, or male grunts.
apply_species_appearance( ai, species, model )
{
	if ( !isDefined( ai ) )
		return;
	ai detachAll();
	ai.headModel = undefined;
	if ( !isDefined( model ) )
		return;
	ai setModel( model );

	head = undefined;
	if ( model == "c_zom_quad_body" )
	{
		if ( head_is_ready( "c_zom_quad_head" ) )
			head = "c_zom_quad_head";
	}
	else if ( model == "c_zom_sprinter_body" )
	{
		if ( head_is_ready( "c_zom_sprinter_head" ) )
			head = "c_zom_sprinter_head";
	}
	else if ( model == "zombie_smoke_hazmat_fullbody" )
	{
		if ( head_is_ready( "zombie_smoke_hazmat_head" ) )
			head = "zombie_smoke_hazmat_head";
	}
	else if ( model == "zombie_civ_female_a_fullbody" )
	{
		if ( head_is_ready( "zombie_civ_female_a_head" ) )
			head = "zombie_civ_female_a_head";
	}
	else if ( model == "c_zom_goliath_melee" )
	{
		if ( !model_has_builtin_head( model ) )
		{
			if ( head_is_ready( "zombie_crusader_head" ) )
				head = "zombie_crusader_head";
			else if ( head_is_ready( "c_zom_der_head_4" ) )
				head = "c_zom_der_head_4";
		}
	}
	else
	{
		// Civilian male / marines / zod bodies: attach a matching male zombie
		// head ONLY if the body mesh itself does not carry tag_eye.
		if ( !model_has_builtin_head( model ) )
		{
			if ( randomInt( 2 ) == 0 && head_is_ready( "c_zom_der_head_4" ) )
				head = "c_zom_der_head_4";
			else if ( head_is_ready( "c_zom_der_head_5" ) )
				head = "c_zom_der_head_5";
			else if ( head_is_ready( "c_zom_der_head_4" ) )
				head = "c_zom_der_head_4";
		}
	}

	if ( isDefined( head ) )
	{
		ai attach( head, "", true );
		ai.headModel = head;
	}
}

pick_grunt_model()
{
	pool = [];
	candidates = [];
	candidates[ 0 ] = "zombie_civ_urban_male_fullbody";
	candidates[ 1 ] = "zombie_civ_female_a_fullbody";
	candidates[ 2 ] = "zombie_marines_fullbody";
	candidates[ 3 ] = "zombie_zod_male_fullbody";
	for ( i = 0; i < candidates.size; i++ )
	{
		if ( model_verified_humanoid( candidates[ i ] ) )
			pool[ pool.size ] = candidates[ i ];
	}
	if ( pool.size < 1 )
		return undefined;
	return pool[ randomInt( pool.size ) ];
}

cleanup_visual_props( ai )
{
	if ( !isDefined( ai ) )
		return;
	if ( isDefined( ai.col_props_cleaned ) && ai.col_props_cleaned )
		return;
	ai.col_props_cleaned = true;
	ai notify( "col_cleanup_props" );

	if ( isDefined( ai.col_fx_carrier ) )
	{
		if ( isDefined( ai.col_fx_handle ) && ai.col_fx_handle > 0 )
			stopFxOnTag( ai.col_fx_handle, ai.col_fx_carrier, "tag_origin" );
		ai.col_fx_carrier delete();
		ai.col_fx_carrier = undefined;
	}
	if ( isDefined( ai.col_fx_carrier2 ) )
	{
		if ( isDefined( ai.col_fx_handle2 ) && ai.col_fx_handle2 > 0 )
			stopFxOnTag( ai.col_fx_handle2, ai.col_fx_carrier2, "tag_origin" );
		ai.col_fx_carrier2 delete();
		ai.col_fx_carrier2 = undefined;
	}
	if ( isDefined( ai.col_visual_prop ) )
	{
		ai.col_visual_prop delete();
		ai.col_visual_prop = undefined;
	}
	if ( isDefined( ai.col_weapon_prop ) )
	{
		ai.col_weapon_prop delete();
		ai.col_weapon_prop = undefined;
	}
}

// Level-owned guard ensuring no visual/FX prop can ever outlive an actor even
// if its animscript aborts or the actor entity itself is externally deleted.
visual_prop_guard( ai )
{
	level endon( "zarena_end_game" );
	prop = undefined;
	wep = undefined;
	fx1 = undefined;
	fx2 = undefined;
	h1 = 0;
	h2 = 0;

	while ( isDefined( ai ) && isAlive( ai ) && !( isDefined( ai.col_props_cleaned ) && ai.col_props_cleaned ) )
	{
		if ( isDefined( ai.col_visual_prop ) )
			prop = ai.col_visual_prop;
		if ( isDefined( ai.col_weapon_prop ) )
			wep = ai.col_weapon_prop;
		if ( isDefined( ai.col_fx_carrier ) )
			fx1 = ai.col_fx_carrier;
		if ( isDefined( ai.col_fx_carrier2 ) )
			fx2 = ai.col_fx_carrier2;
		if ( isDefined( ai.col_fx_handle ) )
			h1 = ai.col_fx_handle;
		if ( isDefined( ai.col_fx_handle2 ) )
			h2 = ai.col_fx_handle2;
		wait( 0.15 );
	}
	if ( isDefined( ai ) )
		cleanup_visual_props( ai );

	// Defensive orphan sweep in case ai was deleted before cleanup_visual_props ran.
	if ( isDefined( fx1 ) )
	{
		if ( h1 > 0 )
			stopFxOnTag( h1, fx1, "tag_origin" );
		fx1 delete();
	}
	if ( isDefined( fx2 ) )
	{
		if ( h2 > 0 )
			stopFxOnTag( h2, fx2, "tag_origin" );
		fx2 delete();
	}
	if ( isDefined( prop ) )
		prop delete();
	if ( isDefined( wep ) )
		wep delete();
}

// Reasserts script-owned nophysics flight mode every 0.1s so native animscript
// switches never restore gravity or ground-goal walking on aerial actors.
keep_scripted_flight_mode()
{
	self endon( "death" );
	self endon( "col_cleanup_props" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		if ( level.gameEnded || !isAlive( self ) )
			return;
		self animmode( "nophysics" );
		wait( 0.1 );
	}
}

// Smoothly moves a non-solid follower prop to an actor without linkTo() so
// hidden-parent actors (Flier/Boss) never trigger snapshot parent-missing rejects.
sync_follower_prop( ai, prop, z_offset, use_hand_offset )
{
	ai endon( "death" );
	ai endon( "col_cleanup_props" );
	level endon( "zarena_end_game" );

	while ( isDefined( ai ) && isAlive( ai ) && isDefined( prop ) )
	{
		if ( isDefined( use_hand_offset ) && use_hand_offset )
		{
			fwd = anglesToForward( ai.angles );
			rt = anglesToRight( ai.angles );
			dest = ai.origin + fwd * 32 + rt * 18 + ( 0, 0, 34 );
		}
		else
		{
			dest = ai.origin + ( 0, 0, z_offset );
		}
		if ( distanceSquared( prop.origin, dest ) > 4 )
			prop moveTo( dest, 0.05, 0, 0 );
		prop.angles = ai.angles;
		wait( 0.05 );
	}
}

spawn_species( species, origin, base_health, base_speed, lane )
{
	if ( species == "dog" && isDefined( level.col_dog_spawner ) )
		return spawn_dog( origin, base_health, lane, false );
	if ( species == "flier" )
		return spawn_flier( origin, base_health, false );
	return spawn_humanoid_species( species, origin, base_health, base_speed, lane, false );
}

// Atomic Green-Circle Transform entry point: marks col_transformed = true so
// the mutated actor can NEVER transform again, and starts fliers smoothly
// rising from the transform spot.
spawn_transformed_species( species, origin, buffed_health, base_speed )
{
	if ( species == "dog" && isDefined( level.col_dog_spawner ) )
		return spawn_dog( origin, buffed_health, undefined, true );
	if ( species == "flier" )
		return spawn_flier( origin, buffed_health, true );
	return spawn_humanoid_species( species, origin, buffed_health, base_speed, undefined, true );
}

// ---------------------------------------------------------------------------
// Hellhound Dog: fast melee + periodic flame breath + fiery death explosion.
// ---------------------------------------------------------------------------
spawn_dog( origin, base_health, lane, transformed )
{
	ai = level.col_dog_spawner spawnActor();
	if ( !isDefined( ai ) )
		return undefined;

	hp = int( base_health * 0.78 );
	if ( hp < 95 )
		hp = 95;

	ai hide();
	ai forceTeleport( origin, ( 0, randomInt( 360 ), 0 ) );
	ai.col_last_origin = origin;
	ai.targetname = "zarena_skill_special";
	ai.is_zombie = true;
	ai.zarena_species = "dog";
	ai.zarena_is_elite = transformed;
	ai.col_transformed = transformed;
	ai.zarena_spawn_wave = level.zarena_current_wave;
	ai.zarena_death_counted = false;
	ai.maxhealth = hp;
	ai.health = hp;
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
	ai show();

	if ( soundExists( "zmb_hellhound_spawn" ) )
		ai playSound( "zmb_hellhound_spawn" );

	maps\mp\gametypes\_zarena_coliseum::coliseum_register_enemy( ai, lane );
	ai thread dog_hellhound_think();
	level thread dog_death_explosion_watch( ai );
	return ai;
}

dog_hellhound_think()
{
	self endon( "death" );
	self endon( "col_cleanup_props" );
	level endon( "zarena_end_game" );

	next_breath = getTime() + 4500;
	for ( ;; )
	{
		wait( 0.4 );
		if ( !isAlive( self ) || level.gameEnded )
			return;
		if ( getTime() < next_breath )
			continue;
		target = maps\mp\gametypes\_zarena_coliseum::coliseum_closest_player( self.origin );
		if ( !isDefined( target ) )
			continue;
		d2 = distanceSquared( self.origin, target.origin );
		if ( d2 < 50 * 50 || d2 > 185 * 185 )
			continue;

		next_breath = getTime() + 5500;
		mouth = self.origin + anglesToForward( self.angles ) * 28 + ( 0, 0, 26 );
		if ( isDefined( level.col_fx_dog_mouth ) && level.col_fx_dog_mouth > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_dog_mouth, mouth, self.angles, 1.0 );
		if ( isDefined( level.col_fx_dog_flame ) && level.col_fx_dog_flame > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_dog_flame, mouth, self.angles, 1.2 );
		if ( distanceSquared( self.origin, target.origin ) <= 170 * 170 &&
		     !maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( target ) )
			target doDamage( 14, mouth, self, self, 0, "MOD_GRENADE_SPLASH", 0, "none" );
	}
}

dog_death_explosion_watch( ai )
{
	level endon( "zarena_end_game" );
	ai waittill( "death" );
	if ( level.gameEnded || !isDefined( ai ) )
		return;
	if ( isDefined( ai.zarena_culled ) && ai.zarena_culled )
		return;
	pos = ai.origin;
	if ( !isDefined( pos ) )
		pos = ai.col_last_origin;
	if ( !isDefined( pos ) )
		return;

	if ( isDefined( level.col_fx_dog_exp ) && level.col_fx_dog_exp > 0 )
		playFx( level.col_fx_dog_exp, pos + ( 0, 0, 20 ) );
	if ( soundExists( "zmb_dog_explosion" ) )
		playSoundAtPosition( "zmb_dog_explosion", pos );

	foreach ( player in getPlayers() )
	{
		if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
			continue;
		if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
			continue;
		if ( distanceSquared( player.origin, pos ) <= 105 * 105 )
			player doDamage( 16, pos + ( 0, 0, 20 ), ai, ai, 0, "MOD_GRENADE_SPLASH", 0, "none" );
	}
}

// ---------------------------------------------------------------------------
// Humanoid Species (Grunts, Heavy/Goliath, Sprinter, Nova, Crawler)
// ---------------------------------------------------------------------------
spawn_humanoid_species( species, origin, base_health, base_speed, lane, transformed )
{
	if ( !isDefined( level.zarena_spawner ) )
		return undefined;
	ai = level.zarena_spawner spawnActor();
	if ( !isDefined( ai ) )
		return undefined;

	hp = base_health;
	speed = base_speed;
	model = undefined;
	is_elite = transformed;
	spawn_pos = origin;
	wall_drop = false;

	if ( species == "heavy" )
	{
		hp = int( base_health * 3.0 );
		speed = "walk";
		is_elite = true;
		if ( model_verified_humanoid( "c_zom_goliath_melee" ) )
			model = "c_zom_goliath_melee";
	}
	else if ( species == "sprinter" )
	{
		hp = int( base_health * 0.85 );
		speed = "sprint";
		if ( model_verified_humanoid( "c_zom_sprinter_body" ) )
			model = "c_zom_sprinter_body";
	}
	else if ( species == "nova" )
	{
		hp = int( base_health * 1.15 );
		speed = base_speed;
		if ( model_verified_humanoid( "zombie_smoke_hazmat_fullbody" ) )
			model = "zombie_smoke_hazmat_fullbody";
	}
	else if ( species == "crawler" )
	{
		hp = int( base_health * 0.78 );
		speed = "sprint";
		if ( model_verified_humanoid( "c_zom_quad_body" ) )
			model = "c_zom_quad_body";
		wall_pt = maps\mp\gametypes\_zarena_coliseum_arena::pick_crawler_wall_origin( lane );
		if ( isDefined( wall_pt ) )
		{
			spawn_pos = wall_pt;
			wall_drop = true;
		}
	}
	else
	{
		species = "grunt";
		model = pick_grunt_model();
	}

	if ( hp < 80 )
		hp = 80;

	ai hide();
	ai forceTeleport( spawn_pos, ( 0, randomInt( 360 ), 0 ) );
	ai.col_last_origin = spawn_pos;
	if ( isDefined( model ) )
		apply_species_appearance( ai, species, model );

	if ( is_elite || species != "grunt" )
		ai.targetname = "zarena_skill_special";
	else
		ai.targetname = "zarena_enemy";
	ai.is_zombie = true;
	ai.zarena_species = species;
	ai.zarena_is_elite = is_elite;
	ai.col_transformed = transformed;
	ai.zarena_spawn_wave = level.zarena_current_wave;
	ai.zarena_death_counted = false;
	ai.maxhealth = hp;
	ai.health = hp;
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
	if ( species == "heavy" )
		ai.meleeAttackDist = 76;
	if ( isDefined( level.zarena_melee_weapon ) )
		ai.aiweapon = level.zarena_melee_weapon;
	if ( !isDefined( ai.animname ) )
		ai.animname = "zombie";
	if ( species == "crawler" )
	{
		ai.has_legs = false;
		c_idx = randomInt( 6 ) + 1;
		if ( isDefined( level.scr_anim ) && isDefined( level.scr_anim[ "zombie" ] ) &&
		     isDefined( level.scr_anim[ "zombie" ][ "crawl" + c_idx ] ) )
			ai.crawl_anim = level.scr_anim[ "zombie" ][ "crawl" + c_idx ];
	}
	else if ( !isDefined( ai.has_legs ) )
	{
		ai.has_legs = true;
	}
	ai thread maps\mp\gametypes\_zarena_anims::set_zombie_run_cycle( speed );
	ai show();

	maps\mp\gametypes\_zarena_coliseum::coliseum_register_enemy( ai, lane );

	if ( species == "heavy" )
		ai thread heavy_think();
	else if ( species == "sprinter" )
		ai thread sprinter_think();
	else if ( species == "nova" )
		level thread nova_death_watch( ai );
	else if ( species == "crawler" )
	{
		if ( wall_drop )
			ai thread crawler_wall_drop_fx();
		level thread crawler_death_pop_watch( ai );
	}

	return ai;
}

crawler_wall_drop_fx()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	if ( isDefined( level.col_fx_quad_trail ) && level.col_fx_quad_trail > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_quad_trail, self.origin + ( 0, 0, 24 ), self.angles, 1.8 );
	if ( soundExists( "zmb_zombie_nt_vocals_crawl" ) )
		self playSound( "zmb_zombie_nt_vocals_crawl" );
}

crawler_death_pop_watch( ai )
{
	level endon( "zarena_end_game" );
	ai waittill( "death" );
	if ( level.gameEnded || !isDefined( ai ) )
		return;
	if ( isDefined( ai.zarena_culled ) && ai.zarena_culled )
		return;
	pos = ai.origin;
	if ( !isDefined( pos ) )
		pos = ai.col_last_origin;
	if ( isDefined( pos ) && isDefined( level.col_fx_nova_gas ) && level.col_fx_nova_gas > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_nova_gas, pos + ( 0, 0, 18 ), ( 0, 0, 0 ), 3.5 );
}

// ---------------------------------------------------------------------------
// Heavy (Coliseum Goliath): hammer prop + telegraphed AoE stomp.
// ---------------------------------------------------------------------------
heavy_think()
{
	self endon( "death" );
	self endon( "col_cleanup_props" );
	level endon( "zarena_end_game" );

	wait( 0.05 );
	if ( !isAlive( self ) )
		return;
	if ( isDefined( level.col_goliath_hammer_model ) )
	{
		if ( model_has_wep_tag( "c_zom_goliath_melee" ) )
		{
			self attach( level.col_goliath_hammer_model, "tag_weapon_right" );
		}
		else
		{
			hammer = spawn( "script_model", self.origin + ( 0, 0, 34 ) );
			if ( isDefined( hammer ) )
			{
				hammer setModel( level.col_goliath_hammer_model );
				hammer notSolid();
				self.col_weapon_prop = hammer;
				level thread sync_follower_prop( self, hammer, 34, true );
				level thread visual_prop_guard( self );
			}
		}
	}
	if ( soundExists( "goliath_incoming" ) )
		self playSound( "goliath_incoming" );

	next_stomp = getTime() + 5000;
	for ( ;; )
	{
		wait( 0.3 );
		if ( !isAlive( self ) || level.gameEnded )
			return;
		if ( getTime() < next_stomp )
			continue;
		target = maps\mp\gametypes\_zarena_coliseum::coliseum_closest_player( self.origin );
		if ( !isDefined( target ) )
			continue;
		if ( distanceSquared( self.origin, target.origin ) > 150 * 150 )
			continue;

		next_stomp = getTime() + 6500;
		if ( soundExists( "goliath_incoming" ) )
			self playSound( "goliath_incoming" );
		wait( 0.7 );
		if ( !isAlive( self ) || level.gameEnded )
			return;
		if ( soundExists( "goliath_land" ) )
			self playSound( "goliath_land" );
		if ( isDefined( level.col_fx_goliath_stomp ) && level.col_fx_goliath_stomp > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_goliath_stomp, self.origin + ( 0, 0, 8 ), ( 0, 0, 0 ), 2.0 );
		foreach ( player in getPlayers() )
		{
			if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
				continue;
			if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
				continue;
			if ( distanceSquared( player.origin, self.origin ) <= 175 * 175 )
				player doDamage( 34, self.origin + ( 0, 0, 24 ), self, self, 0, "MOD_CRUSH", 0, "none" );
		}
	}
}

// ---------------------------------------------------------------------------
// Hero W7 / Unlimited W8 MiniBoss: Armored Coliseum Champion
// Features 3448/3449 Boss bar, 50% HP shield phase + escort summons + slam.
// ---------------------------------------------------------------------------
spawn_miniboss( mode_key, wave )
{
	if ( !isDefined( level.zarena_spawner ) )
		return undefined;
	mb = level.zarena_spawner spawnActor();
	if ( !isDefined( mb ) )
		return undefined;

	players = getPlayers();
	pcount = 1;
	if ( isDefined( players ) && players.size > 1 )
		pcount = players.size;

	hp = 2600 + ( pcount - 1 ) * 1100 + wave * 120;
	if ( mode_key == "hero" || mode_key == "unlimited" )
		hp = int( hp * 1.15 );

	spawn_pt = ( 0, -680, 220 );
	mb hide();
	mb forceTeleport( spawn_pt, ( 0, 90, 0 ) );
	mb.col_last_origin = spawn_pt;
	if ( model_verified_humanoid( "c_zom_goliath_melee" ) )
		apply_species_appearance( mb, "miniboss", "c_zom_goliath_melee" );

	mb.targetname = "zarena_skill_special";
	mb.is_zombie = true;
	mb.zarena_species = "miniboss";
	mb.zarena_is_elite = true;
	mb.zarena_is_miniboss = true;
	mb.col_miniboss_shielded = false;
	mb.col_transformed = true;
	mb.zarena_spawn_wave = wave;
	mb.zarena_death_counted = false;
	mb.maxhealth = hp;
	mb.health = hp;
	mb.ignoreSuppression = true;
	mb.suppressionThreshold = 1;
	mb.noDodgeMove = true;
	mb.disableArrivals = true;
	mb.disableExits = true;
	mb.grenadeawareness = 0;
	mb.badplaceawareness = 0;
	mb.dropweapon = false;
	mb.allowdeath = true;
	mb.ignoreall = false;
	mb.ignoreme = false;
	mb.meleeAttackDist = 80;
	mb.pathEnemyFightDist = 80;
	if ( isDefined( level.zarena_melee_weapon ) )
		mb.aiweapon = level.zarena_melee_weapon;
	if ( !isDefined( mb.animname ) )
		mb.animname = "zombie";
	if ( !isDefined( mb.has_legs ) )
		mb.has_legs = true;
	mb thread maps\mp\gametypes\_zarena_anims::set_zombie_run_cycle( "run" );
	mb show();

	maps\mp\gametypes\_zarena_coliseum::coliseum_register_enemy( mb, undefined );

	foreach ( p in getPlayers() )
	{
		if ( isDefined( p ) )
		{
			p iPrintLnBold( "精英首领降临：角斗场巨锤审判者！" );
			if ( soundExists( "title_slam" ) )
				p playLocalSound( "title_slam" );
		}
	}
	codolprintln( "CoDOL zarena coliseum miniboss: spawned hp=" + hp + " wave=" + wave );

	level thread miniboss_hud_update( mb );
	mb thread miniboss_think( mode_key, wave );
	return mb;
}

miniboss_hud_update( mb )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );
	last_pct = -1;
	while ( !level.gameEnded && isDefined( mb ) && isAlive( mb ) )
	{
		pct = 0;
		if ( isDefined( mb.maxhealth ) && mb.maxhealth > 0 && isDefined( mb.health ) && mb.health > 0 )
			pct = int( mb.health * 100 / mb.maxhealth );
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
		wait( 0.1 );
	}
	maps\mp\gametypes\_zarena_coliseum::coliseum_set_dvar( "3448", 0 );
	maps\mp\gametypes\_zarena_coliseum::coliseum_set_dvar( "3449", 0 );
}

miniboss_think( mode_key, wave )
{
	self endon( "death" );
	self endon( "col_cleanup_props" );
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	wait( 0.05 );
	if ( !isAlive( self ) )
		return;

	if ( isDefined( level.col_goliath_hammer_model ) )
	{
		if ( model_has_wep_tag( "c_zom_goliath_melee" ) )
		{
			self attach( level.col_goliath_hammer_model, "tag_weapon_right" );
		}
		else
		{
			hammer = spawn( "script_model", self.origin + ( 0, 0, 34 ) );
			if ( isDefined( hammer ) )
			{
				hammer setModel( level.col_goliath_hammer_model );
				hammer notSolid();
				self.col_weapon_prop = hammer;
				level thread sync_follower_prop( self, hammer, 34, true );
				level thread visual_prop_guard( self );
			}
		}
	}

	carrier = spawn( "script_model", self.origin + ( 0, 0, 62 ) );
	if ( isDefined( carrier ) )
	{
		carrier setModel( "tag_origin" );
		carrier notSolid();
		self.col_fx_carrier = carrier;
		level thread sync_follower_prop( self, carrier, 62, false );
		wait( 0.05 );
		if ( isAlive( self ) && isDefined( self.col_fx_carrier ) &&
		     isDefined( level.col_fx_jugg_glow ) && level.col_fx_jugg_glow > 0 )
		{
			playFxOnTag( level.col_fx_jugg_glow, self.col_fx_carrier, "tag_origin" );
			self.col_fx_handle = level.col_fx_jugg_glow;
		}
	}

	shield_triggered = false;
	next_slam = getTime() + 4500;

	for ( ;; )
	{
		wait( 0.35 );
		if ( !isAlive( self ) || level.gameEnded )
			return;

		// At 50% HP, activate temporary armor shield & summon 3 fiery escorts.
		if ( !shield_triggered && self.health <= int( self.maxhealth * 0.5 ) )
		{
			shield_triggered = true;
			self.col_miniboss_shielded = true;
			foreach ( p in getPlayers() )
			{
				if ( isDefined( p ) )
					p iPrintLnBold( "巨锤审判者开启能量护盾并召唤护卫！优先清理护卫！" );
			}
			if ( isDefined( level.col_fx_fire_shroom ) && level.col_fx_fire_shroom > 0 )
				playFx( level.col_fx_fire_shroom, self.origin + ( 0, 0, 24 ) );
			if ( soundExists( "absorb_start" ) )
				self playSound( "absorb_start" );
			level thread miniboss_shield_window( self, mode_key, wave );
		}

		if ( getTime() < next_slam )
			continue;
		target = maps\mp\gametypes\_zarena_coliseum::coliseum_closest_player( self.origin );
		if ( !isDefined( target ) )
			continue;
		if ( distanceSquared( self.origin, target.origin ) > 200 * 200 )
			continue;

		next_slam = getTime() + 5500;
		if ( soundExists( "goliath_incoming" ) )
			self playSound( "goliath_incoming" );
		wait( 0.75 );
		if ( !isAlive( self ) || level.gameEnded )
			return;
		if ( soundExists( "goliath_land" ) )
			self playSound( "goliath_land" );
		if ( isDefined( level.col_fx_goliath_stomp ) && level.col_fx_goliath_stomp > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_goliath_stomp, self.origin + ( 0, 0, 8 ), ( 0, 0, 0 ), 2.0 );
		if ( isDefined( level.col_fx_fire_shroom ) && level.col_fx_fire_shroom > 0 )
			playFx( level.col_fx_fire_shroom, self.origin + ( 0, 0, 16 ) );
		foreach ( player in getPlayers() )
		{
			if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
				continue;
			if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
				continue;
			if ( distanceSquared( player.origin, self.origin ) <= 210 * 210 )
				player doDamage( 38, self.origin + ( 0, 0, 24 ), self, self, 0, "MOD_CRUSH", 0, "none" );
		}
	}
}

miniboss_shield_window( mb, mode_key, wave )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );

	escorts = [];
	hp = maps\mp\gametypes\_zarena_coliseum_waves::wave_health( wave, mode_key );
	pts = maps\mp\gametypes\_zarena_coliseum::coliseum_zombie_spawns();
	for ( k = 0; k < 3; k++ )
	{
		if ( !isDefined( mb ) || !isAlive( mb ) || level.zarena_alive >= 18 )
			break;
		pt = pts[ ( k * 4 ) % pts.size ];
		sp_name = "sprinter";
		if ( k == 1 )
			sp_name = "dog";
		e = spawn_species( sp_name, pt, hp, "sprint", undefined );
		if ( isDefined( e ) )
		{
			// Expand wave target total atomically so remaining counter stays exact.
			level.zarena_target_total = level.zarena_target_total + 1;
			maps\mp\gametypes\_zarena_coliseum::coliseum_update_remaining();
			escorts[ escorts.size ] = e;
		}
	}

	deadline = getTime() + 12000;
	while ( isDefined( mb ) && isAlive( mb ) && !level.gameEnded && getTime() < deadline )
	{
		alive_escorts = 0;
		for ( i = 0; i < escorts.size; i++ )
		{
			if ( isDefined( escorts[ i ] ) && isAlive( escorts[ i ] ) )
				alive_escorts++;
		}
		if ( escorts.size > 0 && alive_escorts == 0 )
			break;
		wait( 0.4 );
	}

	if ( isDefined( mb ) && isAlive( mb ) )
	{
		mb.col_miniboss_shielded = false;
		if ( soundExists( "absorb_end" ) )
			mb playSound( "absorb_end" );
		foreach ( p in getPlayers() )
		{
			if ( isDefined( p ) )
				p iPrintLnBold( "巨锤审判者护盾已解除！全力集火！" );
		}
	}
}

// ---------------------------------------------------------------------------
// Flaming Sprinter: flame FX carrier + napalm footprints + single-claim blast.
// ---------------------------------------------------------------------------
sprinter_think()
{
	self endon( "col_cleanup_props" );
	level endon( "zarena_end_game" );

	self.col_detonated = false;
	level thread sprinter_death_detonate( self );

	carrier = spawn( "script_model", self.origin + ( 0, 0, 42 ) );
	if ( isDefined( carrier ) )
	{
		carrier setModel( "tag_origin" );
		carrier notSolid();
		self.col_fx_carrier = carrier;
		level thread sync_follower_prop( self, carrier, 42, false );
		level thread visual_prop_guard( self );
		wait( 0.05 );
		if ( isAlive( self ) && isDefined( self.col_fx_carrier ) &&
		     isDefined( level.col_fx_napalm_torso ) && level.col_fx_napalm_torso > 0 )
		{
			playFxOnTag( level.col_fx_napalm_torso, self.col_fx_carrier, "tag_origin" );
			self.col_fx_handle = level.col_fx_napalm_torso;
		}
	}

	step_tick = 0;
	while ( isDefined( self ) && isAlive( self ) && !level.gameEnded )
	{
		self.col_last_origin = self.origin;
		if ( step_tick % 4 == 0 && isDefined( level.col_fx_napalm_step ) && level.col_fx_napalm_step > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_napalm_step, self.origin + ( 0, 0, 4 ), ( 0, 0, 0 ), 2.0 );
		step_tick++;

		target = maps\mp\gametypes\_zarena_coliseum::coliseum_closest_player( self.origin );
		if ( isDefined( target ) && distanceSquared( self.origin, target.origin ) <= 72 * 72 )
		{
			sprinter_execute_blast( self, self.origin );
			if ( isAlive( self ) )
				self doDamage( self.health + 200, self.origin );
			return;
		}
		wait( 0.15 );
	}
}

sprinter_death_detonate( ai )
{
	ai waittill( "death" );
	if ( !isDefined( ai ) || level.gameEnded )
		return;
	if ( isDefined( ai.zarena_culled ) && ai.zarena_culled )
		return;
	pos = undefined;
	if ( isDefined( ai.origin ) )
		pos = ai.origin;
	else if ( isDefined( ai.col_last_origin ) )
		pos = ai.col_last_origin;
	if ( isDefined( pos ) )
		sprinter_execute_blast( ai, pos );
}

sprinter_execute_blast( ai, origin )
{
	if ( !isDefined( ai ) )
		return;
	if ( isDefined( ai.col_detonated ) && ai.col_detonated )
		return;
	ai.col_detonated = true;

	if ( isDefined( level.col_fx_napalm_impact ) && level.col_fx_napalm_impact > 0 )
		playFx( level.col_fx_napalm_impact, origin + ( 0, 0, 24 ) );
	else if ( isDefined( level.col_fx_fire_shroom ) && level.col_fx_fire_shroom > 0 )
		playFx( level.col_fx_fire_shroom, origin + ( 0, 0, 24 ) );
	if ( soundExists( "shroom_fire" ) )
		playSoundAtPosition( "shroom_fire", origin );

	foreach ( player in getPlayers() )
	{
		if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
			continue;
		if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
			continue;
		d2 = distanceSquared( player.origin, origin );
		if ( d2 <= 135 * 135 )
			player doDamage( 28, origin + ( 0, 0, 24 ), ai, ai, 0, "MOD_GRENADE_SPLASH", 0, "none" );
	}
}

// ---------------------------------------------------------------------------
// Nova (Hazmat Smoke): timed 6s Nova6 toxic gas cloud + radiation shellshock.
// ---------------------------------------------------------------------------
nova_death_watch( ai )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );
	wave = level.zarena_current_wave;

	ai waittill( "death" );
	if ( level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave )
		return;
	if ( isDefined( ai ) && isDefined( ai.zarena_culled ) && ai.zarena_culled )
		return;

	pos = undefined;
	if ( isDefined( ai ) && isDefined( ai.origin ) )
		pos = ai.origin;
	else if ( isDefined( ai ) && isDefined( ai.col_last_origin ) )
		pos = ai.col_last_origin;
	if ( !isDefined( pos ) )
		return;
	origin = pos + ( 0, 0, 24 );
	if ( isDefined( level.col_fx_toxic_death ) && level.col_fx_toxic_death > 0 )
		playFx( level.col_fx_toxic_death, origin );
	if ( isDefined( level.col_fx_nova_spew ) && level.col_fx_nova_spew > 0 )
		playFx( level.col_fx_nova_spew, origin );

	carrier = spawn( "script_model", origin );
	if ( isDefined( carrier ) )
	{
		carrier setModel( "tag_origin" );
		carrier notSolid();
		maps\mp\gametypes\_zarena_coliseum::coliseum_register_fx_carrier( carrier, 0, wave );
		wait( 0.05 );
		if ( isDefined( carrier ) && !level.gameEnded && level.zarena_wave_active &&
		     level.zarena_current_wave == wave &&
		     isDefined( level.col_fx_nova_gas ) && level.col_fx_nova_gas > 0 )
		{
			playFxOnTag( level.col_fx_nova_gas, carrier, "tag_origin" );
			if ( isDefined( carrier.col_fx_rec ) )
				carrier.col_fx_rec.fx = level.col_fx_nova_gas;
		}
	}

	end_time = getTime() + 6000;
	while ( !level.gameEnded && level.zarena_wave_active && level.zarena_current_wave == wave && getTime() < end_time )
	{
		foreach ( player in getPlayers() )
		{
			if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
				continue;
			if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
				continue;
			if ( distanceSquared( player.origin, origin ) <= 130 * 130 )
			{
				player doDamage( 8, origin );
				if ( !isDefined( player.col_nova_shock_until ) || getTime() >= player.col_nova_shock_until )
				{
					player.col_nova_shock_until = getTime() + 4500;
					player shellShock( "radiation_low", 1.2 );
				}
			}
		}
		wait( 0.6 );
	}

	maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( carrier );
}

// ---------------------------------------------------------------------------
// Aerial Flier (Chomper): true 3D aerial flight using battle-tested nophysics
// + teleport() pattern (matching zarena_bugger.gsc). Flies between retail
// elevated ring perches (Z=420..430) and launches difficulty-scaled fireballs.
// ---------------------------------------------------------------------------
spawn_flier( fallback_origin, base_health, transformed )
{
	if ( !isDefined( level.zarena_spawner ) )
		return undefined;
	ai = level.zarena_spawner spawnActor();
	if ( !isDefined( ai ) )
		return undefined;

	goal_idx = randomInt( level.col_flier_goals.size );
	start_pt = level.col_flier_goals[ goal_idx ];
	if ( isDefined( transformed ) && transformed && isDefined( fallback_origin ) )
		start_pt = ( fallback_origin[ 0 ], fallback_origin[ 1 ], fallback_origin[ 2 ] + 80 );
	else if ( isDefined( level.col_flier_spawns ) && level.col_flier_spawns.size > 0 )
	{
		// Start just inside the arena upper rim so players can immediately track it.
		raw = level.col_flier_spawns[ randomInt( level.col_flier_spawns.size ) ];
		start_pt = ( raw[ 0 ] * 0.48, raw[ 1 ] * 0.48, 420 );
	}

	hp = int( base_health * 1.15 );
	if ( hp < 120 )
		hp = 120;

	ai hide();
	ai detachAll();
	ai forceTeleport( start_pt, ( 0, randomInt( 360 ), 0 ) );
	ai.col_last_origin = start_pt;
	ai.targetname = "zarena_skill_special";
	ai.is_zombie = true;
	ai.zarena_species = "flier";
	ai.zarena_is_elite = true;
	ai.col_is_aerial = true;
	ai.col_transformed = transformed;
	ai.zarena_spawn_wave = level.zarena_current_wave;
	ai.zarena_death_counted = false;
	ai.maxhealth = hp;
	ai.health = hp;
	ai.ignoreSuppression = true;
	ai.suppressionThreshold = 1;
	ai.noDodgeMove = true;
	ai.disableArrivals = true;
	ai.disableExits = true;
	ai.grenadeawareness = 0;
	ai.badplaceawareness = 0;
	ai.dropweapon = false;
	ai.allowdeath = true;
	// Disable native ground-goal AI so scripted 3D flight owns actor position.
	ai.ignoreall = true;
	ai.ignoreme = false;
	ai.meleeAttackDist = 0;
	ai.pathEnemyFightDist = 0;
	ai.stopAnimDistSq = 0;
	if ( !isDefined( ai.animname ) )
		ai.animname = "zombie";
	if ( !isDefined( ai.has_legs ) )
		ai.has_legs = true;
	ai animmode( "nophysics" );

	if ( isDefined( level.col_flier_model ) )
	{
		prop = spawn( "script_model", ai.origin + ( 0, 0, 20 ) );
		if ( isDefined( prop ) )
		{
			prop setModel( level.col_flier_model );
			prop notSolid();
			prop.angles = ai.angles;
			ai.col_visual_prop = prop;
			play_prop_anim( ai, "zom_chomper_idle" );
			level thread sync_follower_prop( ai, prop, 20, false );
			level thread visual_prop_guard( ai );
		}
		else
		{
			ai show();
		}
	}
	else
	{
		ai show();
	}

	// Register without ground chase/tunnel watchdog (aerial flight owns motion).
	maps\mp\gametypes\_zarena_coliseum::coliseum_register_aerial_enemy( ai );
	ai thread keep_scripted_flight_mode();
	ai thread flier_aerial_think( goal_idx );
	return ai;
}

aerial_glide_to( dest, speed )
{
	self endon( "death" );
	self endon( "col_cleanup_props" );
	level endon( "zarena_end_game" );

	last = getTime();
	guard = 0;
	while ( isAlive( self ) && !level.gameEnded && guard < 240 )
	{
		from = self.origin;
		delta = dest - from;
		dist = length( delta );
		if ( dist <= 18 )
			return true;

		now = getTime();
		elapsed_ms = now - last;
		last = now;
		if ( elapsed_ms <= 0 )
			dt = 0.05;
		else
			dt = elapsed_ms / 1000.0;
		if ( dt < 0.016 )
			dt = 0.016;
		if ( dt > 0.2 )
			dt = 0.2;

		step = speed * dt;
		if ( step > dist )
			step = dist;
		next = from + vectorNormalize( delta ) * step;
		face = vectorToAngles( delta );
		self teleport( next, ( 0, face[ 1 ], 0 ) );
		self.col_last_origin = next;
		guard++;
		wait( 0.05 );
	}
	return false;
}

flier_aerial_think( start_goal_idx )
{
	self endon( "death" );
	self endon( "col_cleanup_props" );
	level endon( "zarena_end_game" );

	goal_idx = start_goal_idx;
	dir_step = 1;
	if ( randomInt( 2 ) == 0 )
		dir_step = -1;

	for ( ;; )
	{
		if ( !isAlive( self ) || level.gameEnded )
			return;
		perch = level.col_flier_goals[ goal_idx ];
		if ( dir_step > 0 )
			play_prop_anim( self, "zom_chomper_fly_r" );
		else
			play_prop_anim( self, "zom_chomper_fly_l" );
		self aerial_glide_to( perch, 260 );
		if ( !isAlive( self ) || level.gameEnded )
			return;

		// Hover at perch, face closest player, and fire 1 or 2 difficulty-scaled fireballs.
		target = maps\mp\gametypes\_zarena_coliseum::coliseum_closest_player( self.origin );
		if ( isDefined( target ) && isAlive( self ) && self.health > 0 )
		{
			ang = vectorToAngles( target.origin - self.origin );
			self teleport( self.origin, ( 0, ang[ 1 ], 0 ) );
			start = self.origin + ( 0, 0, 12 );
			end = target.origin + ( 0, 0, 32 );
			dmg = maps\mp\gametypes\_zarena_coliseum_waves::flier_fireball_damage( level.col_mode_key );
			shots = 1;
			if ( isDefined( level.col_mode_key ) && ( level.col_mode_key == "hero" || level.col_mode_key == "unlimited" ) )
				shots = 2;

			if ( shots > 1 )
				play_prop_anim( self, "zom_chomper_fire_multi" );
			else
				play_prop_anim( self, "zom_chomper_fire" );

			if ( isDefined( level.col_fx_flier_mouth_lg ) && level.col_fx_flier_mouth_lg > 0 )
				level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_flier_mouth_lg, start, self.angles, 1.0 );
			else if ( isDefined( level.col_fx_flier_mouth ) && level.col_fx_flier_mouth > 0 )
				level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_flier_mouth, start, self.angles, 1.0 );

			for ( s = 0; s < shots; s++ )
			{
				if ( !isAlive( self ) || self.health <= 0 || level.gameEnded )
					return;
				spread = ( 0, 0, 0 );
				if ( s > 0 )
					spread = ( randomIntRange( -60, 61 ), randomIntRange( -60, 61 ), 0 );
				level thread launch_fx_fireball( self, start, end + spread, dmg, 105, false );
				if ( s + 1 < shots )
					wait( 0.35 );
			}
		}

		play_prop_anim( self, "zom_chomper_idle" );
		wait( 1.8 );
		goal_idx = ( goal_idx + dir_step + level.col_flier_goals.size ) % level.col_flier_goals.size;
	}
}

// Reusable telegraphed fireball projectile (used by Aerial Flier & EXO Boss).
launch_fx_fireball( attacker, start, target_pos, dmg, splash_radius, is_large )
{
	level endon( "zarena_end_game" );
	level endon( "coliseum_wave_ended" );
	wave = level.zarena_current_wave;

	orb = spawn( "script_model", start );
	if ( !isDefined( orb ) )
		return;
	orb setModel( "tag_origin" );
	orb notSolid();
	maps\mp\gametypes\_zarena_coliseum::coliseum_register_fx_carrier( orb, 0, wave );
	wait( 0.05 );
	if ( !isDefined( orb ) || level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave )
	{
		maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( orb );
		return;
	}

	fx_use = level.col_fx_fireball_proj;
	if ( isDefined( is_large ) && is_large && isDefined( level.col_fx_fireball_proj_lg ) && level.col_fx_fireball_proj_lg > 0 )
		fx_use = level.col_fx_fireball_proj_lg;
	if ( isDefined( fx_use ) && fx_use > 0 )
	{
		playFxOnTag( fx_use, orb, "tag_origin" );
		if ( isDefined( orb.col_fx_rec ) )
			orb.col_fx_rec.fx = fx_use;
	}

	dist = distance( start, target_pos );
	flight_time = dist / 500.0;
	if ( flight_time < 0.25 )
		flight_time = 0.25;
	if ( flight_time > 2.2 )
		flight_time = 2.2;

	orb moveTo( target_pos, flight_time );
	wait( flight_time );

	maps\mp\gametypes\_zarena_coliseum::coliseum_release_fx_carrier( orb );

	if ( level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave )
		return;

	if ( isDefined( level.col_fx_fireball_exp ) && level.col_fx_fireball_exp > 0 )
		playFx( level.col_fx_fireball_exp, target_pos );

	r2 = splash_radius * splash_radius;
	inner_r2 = ( splash_radius * 0.5 ) * ( splash_radius * 0.5 );
	foreach ( player in getPlayers() )
	{
		if ( !isDefined( player ) || !isAlive( player ) || player.sessionstate != "playing" )
			continue;
		if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
			continue;
		d2 = distanceSquared( player.origin, target_pos );
		if ( d2 <= r2 )
		{
			applied = dmg;
			if ( d2 > inner_r2 )
				applied = int( dmg * 0.55 );
			if ( applied < 5 )
				applied = 5;
			if ( isDefined( attacker ) )
				player doDamage( applied, target_pos, attacker, attacker, 0, "MOD_PROJECTILE_SPLASH", 0, "none" );
			else
				player doDamage( applied, target_pos );
		}
	}
}
