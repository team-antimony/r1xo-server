// Island wave events use collision queries and existing map entities.
init()
{
	level.zarena_event = undefined;
	level.zarena_quicksand_zones = getEntArray( "quicksand", "targetname" );
	level.zarena_water_zones = getEntArray( "water_trigger", "targetname" );
	if ( getDvar( "mapname" ) == "za_island" )
	{
		level.zarena_quicksand_fx = loadFX( "zombie/island/fx_zi_beach_quicksand" );
		level.zarena_falling_rocks_fx = loadFX( "zombie/island/fx_zi_cave_cavein_rocks_a" );
		level.zarena_rock_impact_fx = loadFX( "zombie/island/fx_zi_cave_cavein_impact_dirt" );
		level.zarena_electric_water_fx = loadFX( "zombie/island/fx_zi_cave_electric_river_sparks" );
		/* THE CANNON'S OWN EFFECTS. The island ships a muzzle flash and a ball
		 * burst; without them a captured gun's shot was invisible. */
		level.zarena_cannon_flash_fx = loadFX( "zombie/island/fx_zi_cannon_flash" );
		/* The ball's landing: `explosion` is the full burst where a cannonball goes
		 * off. */
		level.zarena_cannon_impact_fx = loadFX( "zombie/island/fx_zi_cannonball_explosion" );
	}
	/* THE BALL ITSELF. A shot that only plays effects at both ends reads as the
	 * gun exploding in place; the island's own cannonball model gives it a body
	 * to fly. Mounted in the zone, so gate on the model table and fall back to
	 * effects-only when it is absent. */
	level.zarena_cannonball_model = 0;
	if ( codol_isModelMounted( "za_island_goliath_cannonball_projectile" ) )
	{
		precacheModel( "za_island_goliath_cannonball_projectile" );
		level.zarena_cannonball_model = 1;
	}
	precacheString( &"ZARENA_RANDOM_EVENT_QUICKSAND" );
	precacheString( &"ZARENA_RANDOM_EVENT_QUICKSAND_DESC" );
	precacheString( &"ZARENA_RANDOM_EVENT_FOG" );
	precacheString( &"ZARENA_RANDOM_EVENT_FOG_DESC" );
	precacheString( &"ZARENA_RANDOM_EVENT_ECLIPSE" );
	precacheString( &"ZARENA_RANDOM_EVENT_ECLIPSE_DESC" );
	precacheString( &"ZARENA_RANDOM_EVENT_RAINSTORM" );
	precacheString( &"ZARENA_RANDOM_EVENT_RAINSTORM_DESC" );
	precacheString( &"ZARENA_RANDOM_EVENT_ELEC_RIVER" );
	precacheString( &"ZARENA_RANDOM_EVENT_ELEC_RIVER_DESC" );
	precacheString( &"ZARENA_RANDOM_EVENT_CAVEIN" );
	precacheString( &"ZARENA_RANDOM_EVENT_CAVEIN_DESC" );
	precacheString( &"ZARENA_PWUP_NOTIFY" );
	precacheString( &"ZARENA_PWUP_NOTIFY_DESC" );
	/* The capture meter's shaders and the ring flag model. These MUST be
	 * precached here, in init(), not from find_cannons: the engine requires all
	 * precache calls before the first wait statement, and find_cannons runs
	 * inside the wave loop (after waits). The old placement threw
	 * "precacheShader must be called before any wait statements" and
	 * "model 'prop_flag_neutral' not precached" every match. */
	precacheShader( "progress_bar_bg" );
	precacheShader( "progress_bar_fill" );
	level.zarena_flag_model = "";
	if ( codol_isModelMounted( "prop_flag_neutral" ) )
	{
		precacheModel( "prop_flag_neutral" );
		level.zarena_flag_model = "prop_flag_neutral";
	}
	else if ( codol_isModelMounted( "prop_flag_white" ) )
	{
		precacheModel( "prop_flag_white" );
		level.zarena_flag_model = "prop_flag_white";
	}
	/* The fortress objective lines (waves 13-15). */
	precacheString( &"ZARENA_CONQ_DESC" );
	precacheString( &"ZARENA_SIEGE_DESC" );
	precacheString( &"ZARENA_DEFEND_DESC" );
	level.zarena_gift_wave = 2 + randomInt( 15 );
	level.zarena_gift_fallback = level.zarena_gift_wave + 1;
	level.zarena_event_fire = undefined;
	level.zarena_event_frag = equipment( "frag_grenade_mp", "frag_grenade" );
	level.zarena_event_flash = equipment( "flash_grenade_mp", "flash_grenade" );
	level.zarena_event_fire = equipment( "molotov_mp", "incendiary_grenade_mp" );
	codolprintln( "Zarena events equipment: " + level.zarena_event_frag + "/" + level.zarena_event_flash + "/" + level.zarena_event_fire );
	level thread finish_watch();
}

equipment( primary, fallback )
{
	candidates = [];
	candidates[ 0 ] = primary;
	candidates[ 1 ] = fallback;
	foreach ( weapon in candidates )
	{
		if ( codol_isWeaponMounted( weapon ) )
		{
			precacheItem( weapon );
			if ( getWeaponIndexFromName( weapon ) > 0 && weaponType( weapon ) == "grenade" )
				return weapon;
		}
	}
	return "none";
}

/* THE OFFHAND SLOTS ARE THE PLAYER'S OWN. This used to top an empty lethal and
 * tactical with a frag and a flash, which is the "背包没带手雷却有手雷，还有
 * 闪光 8 号位" report. Only publish the slots the loadout actually carries; an
 * empty slot stays empty. */
precache_equipment( index )
{
	items = self maps\mp\gametypes\_class::codol_readEquipment( index );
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

give_equipment()
{
	if ( !isDefined( level.zarena_event_frag ) )
		return;
	lethal = self getOffhandEquipment( 0 );
	tactical = self getOffhandEquipment( 1 );
	special = self getOffhandEquipment( 2 );
	if ( lethal != "none" || tactical != "none" || special != "none" )
		self setOffhandEquipment( lethal, tactical, special );
}

finish_watch()
{
	level waittill( "zarena_end_game" );
	end_wave();
}

kind_for_wave( wave, roll )
{
	if ( wave <= 4 )
	{
		if ( roll ) return "fog";
		return "sand";
	}
	if ( wave <= 8 )
	{
		if ( roll ) return "rain";
		return "eclipse";
	}
	if ( wave <= 12 )
	{
		if ( roll ) return "fall";
		return "electric";
	}
	if ( wave <= 16 ) return "siege";
	return "";
}

start_wave( wave )
{
	end_wave();
	state = spawnStruct();
	state.wave = wave;
	state.kind = kind_for_wave( wave, randomInt( 2 ) );
	state.started_at = getTime() + 3000;
	state.next_cycle_at = state.started_at;
	state.fog = false;
	state.power = false;
	state.gift = wave == level.zarena_gift_wave || ( !isDefined( level.zarena_gift_sent ) && wave == level.zarena_gift_fallback );
	level.zarena_event = state;
	level thread run( state );

	/* The fortress objectives read in order: wave 13 takes the cannons, wave 14
	 * clears the beach artillery, wave 15 holds the bunker (the user). Each
	 * waits a few seconds so it does not cut the wave-start line. */
	if ( state.kind == "siege" )
	{
		if ( wave == 13 )
		{
			maps\mp\gametypes\_zarena_present::objective_line( &"ZARENA_CONQ_DESC", 10 );
			level thread maps\mp\gametypes\_zarena_announcer::fort_capture();
		}
		else if ( wave == 14 )
		{
			maps\mp\gametypes\_zarena_present::objective_line( &"ZARENA_SIEGE_DESC", 10 );
			level thread maps\mp\gametypes\_zarena_announcer::fort_siege();
		}
		else if ( wave == 15 )
		{
			maps\mp\gametypes\_zarena_present::objective_line( &"ZARENA_DEFEND_DESC", 10 );
			level thread maps\mp\gametypes\_zarena_announcer::fort_defend();
		}
	}
}

end_wave()
{
	if ( !isDefined( level.zarena_event ) )
		return;
	state = level.zarena_event;
	level.zarena_event = undefined;
	if ( state.fog )
		// 7-arg base form (start, halfway, r, g, b, opacity, seconds); the
		// sun-fog fields of the old 10-arg call are not part of this contract.
		setExpFog( 128, 2200, 0.48, 0.52, 0.60, 0.35, 1 );
	/* THE GUNS STAY THROUGH 14-16. Hiding the unclaimed pieces at the end of
	 * wave 13 made every cannon vanish for the rest of the siege ("14波炮直接
	 * 没了") -- the capture stays open across the whole fortress stage, so the
	 * guns remain standing (and capturable) until the match ends. */
	foreach ( player in getPlayers() )
	{
		player clear_sand();
		player.zarena_event_use = undefined;
		player.zarena_event_hit_at = undefined;
		player clear_fire_reward();
	}
}

current( state )
{
	return isDefined( level.zarena_event ) && level.zarena_event == state && level.zarena_wave_active && !level.gameEnded &&
	       !( isDefined( level.zarena_transitioning ) && level.zarena_transitioning );
}

warning( state )
{
	if ( !current( state ) )
		return;

	kind = state.kind;
	switch ( kind )
	{
	case "sand":
		title = &"ZARENA_RANDOM_EVENT_QUICKSAND";
		description = &"ZARENA_RANDOM_EVENT_QUICKSAND_DESC";
		kind = "quicksand";
		break;
	case "fog":
		title = &"ZARENA_RANDOM_EVENT_FOG";
		description = &"ZARENA_RANDOM_EVENT_FOG_DESC";
		break;
		case "eclipse":
			title = &"ZARENA_RANDOM_EVENT_ECLIPSE";
			description = &"ZARENA_RANDOM_EVENT_ECLIPSE_DESC";
			kind = "eclipse";
			break;
	case "rain":
		title = &"ZARENA_RANDOM_EVENT_RAINSTORM";
		description = &"ZARENA_RANDOM_EVENT_RAINSTORM_DESC";
		break;
	case "electric":
		title = &"ZARENA_RANDOM_EVENT_ELEC_RIVER";
		description = &"ZARENA_RANDOM_EVENT_ELEC_RIVER_DESC";
		kind = "elecriver";
		break;
	case "fall":
		title = &"ZARENA_RANDOM_EVENT_CAVEIN";
		description = &"ZARENA_RANDOM_EVENT_CAVEIN_DESC";
		kind = "cavein";
		break;
	default:
		return;
	}
	maps\mp\gametypes\_zarena_present::event_banner( title, description, undefined );
	level thread event_voice( state, kind, state.started_at );
}

// The warning and its effect keep their original timing. Queued voice yields
// to an opening/boss line and is dropped when the warning is no longer useful.
event_voice( state, kind, deadline )
{
	level endon( "zarena_end_game" );
	while ( current( state ) && getTime() < deadline )
	{
		if ( !maps\mp\gametypes\_zarena_announcer::voice_busy() )
		{
			maps\mp\gametypes\_zarena_announcer::random_event( kind );
			return;
		}
		wait( 0.05 );
	}
}

run( state )
{
	warning( state );
	if ( state.kind == "siege" && state.wave == 13 )
	{
		find_cannons();
	}
	wait( 3 );
	if ( !current( state ) ) return;
	if ( state.kind == "fog" || state.kind == "eclipse" || state.kind == "rain" )
	{
		state.fog = true;
		if ( state.kind == "fog" ) setExpFog( 48, 260, 0.56, 0.62, 0.67, 0.98, 1 );
		else if ( state.kind == "eclipse" ) setExpFog( 24, 210, 0.06, 0.07, 0.10, 0.98, 1 );
		else setExpFog( 96, 540, 0.25, 0.30, 0.37, 0.75, 1 );
	}
	if ( state.kind == "electric" ) state.power = true;
	while ( current( state ) )
	{
		if ( state.gift && !isDefined( level.zarena_gift_sent ) && getTime() >= state.started_at + 3000 )
		{
			state.gift = false;
			if ( maps\mp\gametypes\_zarena_cutlass::start_random_event( state.wave ) )
			{
				level.zarena_gift_sent = true;
				maps\mp\gametypes\_zarena_present::event_banner( &"ZARENA_PWUP_NOTIFY", &"ZARENA_PWUP_NOTIFY_DESC", "splash_zarena_monkey" );
				/* The monkey's own chatter, then one of its two drop lines and
				 * the crowd (see _zarena_announcer::monkey_event). */
				level thread maps\mp\gametypes\_zarena_announcer::monkey_event();
			}
		}
		if ( state.kind == "fall" ) cave_in( state );
		foreach ( player in getPlayers() )
		{
			if ( maps\mp\gametypes\_zarena_team_skills::usable( player ) )
				player tick( state );
			else
				player clear_sand();
		}
		wait( 0.05 );
	}
}

touching_event_zone( zones )
{
	/* getEntArray returns undefined for a map that authors none of these volumes; a
	 * foreach over undefined throws every tick. */
	if ( !isDefined( zones ) )
		return false;
	foreach ( zone in zones )
		if ( isDefined( zone ) && self isTouching( zone ) )
			return true;
	return false;
}

wet_ground()
{
	if ( !self isOnGround() ) return false;
	material = codol_groundMaterial( self.origin );
	if ( isSubStr( material, "wood" ) || isSubStr( material, "plank" ) ||
	     isSubStr( material, "brick" ) || isSubStr( material, "rock" ) || isSubStr( material, "stone" ) )
		return false;
	return codol_isPointInWater( self.origin + ( 0, 0, 2 ) ) ||
	       ( self touching_event_zone( level.zarena_water_zones ) && isSubStr( material, "water" ) );
}

/* Unit downhill direction of the surface underfoot, from its own normal.
 * A flat surface has no flow, so it reports zero and the stream only slows
 * the player there instead of shoving them in an invented direction. */
stream_flow()
{
	surface = bulletTrace( self.origin + ( 0, 0, 12 ), self.origin - ( 0, 0, 24 ), false, self );
	if ( surface[ "fraction" ] >= 1 || !isDefined( surface[ "normal" ] ) )
		return ( 0, 0, 0 );
	normal = surface[ "normal" ];
	flat = sqrt( normal[ 0 ] * normal[ 0 ] + normal[ 1 ] * normal[ 1 ] );
	if ( flat < 0.05 )
		return ( 0, 0, 0 );
	return ( normal[ 0 ] / flat, normal[ 1 ] / flat, 0 );
}

/* THE BEACH SAFE ZONE IS THE STONE. Retail only spares hard ground: every sand
 * surface on the island can open under the player, and the stone platforms
 * (the insertion pods included) are what stays safe. The old 800-unit bubble
 * around the pod markers made most of the shore immune ("流沙只有在部分地方
 * 有效果了"), so the exemption is gone and sand_ground's material test owns
 * the rule. */
sand_safe_zone()
{
	return false;
}

sand_ground()
{
	if ( !self isOnGround() ) return false;
	if ( self sand_safe_zone() ) return false;
	material = codol_groundMaterial( self.origin );
	if ( isSubStr( material, "wood" ) || isSubStr( material, "plank" ) ||
	     isSubStr( material, "brick" ) || isSubStr( material, "stone" ) ||
	     isSubStr( material, "rock" ) || isSubStr( material, "concrete" ) || isSubStr( material, "metal" ) )
		return false;
	trace = bulletTrace( self.origin + ( 0, 0, 12 ), self.origin - ( 0, 0, 24 ), false, self );
	return trace[ "fraction" ] < 1 && isDefined( trace[ "surfacetype" ] ) &&
	       ( trace[ "surfacetype" ] == "sand" || isSubStr( material, "sand" ) ||
	         ( self touching_event_zone( level.zarena_quicksand_zones ) &&
	           ( trace[ "surfacetype" ] == "mud" || trace[ "surfacetype" ] == "dirt" ) ) );
}

clear_sand()
{
	/* The descent used to linkTo a script_origin anchor. A linked PLAYER is
	 * rejected by the client's snapshot capture ("captured player links
	 * rejected"), which throws the whole frame away: the match stutters and
	 * the victim's own damage feedback never arrives, so the sand chewed
	 * through health invisibly. The sink is now a plain origin pull on the
	 * player, so nothing is linked and every frame stays capturable. */
	if ( isDefined( self.zarena_sand_started ) )
	{
		if ( isDefined( self.zarena_sand_surface ) )
			self setOrigin( self.zarena_sand_surface );
		sand_release_fx( self );
		self.zarena_sand_started = undefined;
		self.zarena_sand_surface = undefined;
	}
	self.zarena_event_sand_at = undefined;
}

/* The quicksand swirl used to be a bare playFX(fx, origin): a fire-and-forget
 * effect with no owner, so nothing could ever stop it and every second the
 * player stayed in the sand dropped another copy on the same spot. The sand
 * stayed full of stacked swirls for the rest of the match.
 *
 * A tag_origin carrier gives the effect an owner that can be torn down. This is
 * the same carrier pattern zarena_bugger.gsc already uses for its glow
 * (spawn script_model, playFxOnTag, stopFxOnTag, carrier delete); stopFxOnTag
 * alone is not enough, the carrier itself has to go or it leaks. */
sand_attach_fx( origin )
{
	self endon( "disconnect" );

	if ( !isDefined( level.zarena_quicksand_fx ) || level.zarena_quicksand_fx <= 0 )
		return;

	carrier = spawn( "script_model", origin );
	if ( !isDefined( carrier ) )
		return;
	carrier setModel( "tag_origin" );
	carrier notSolid();
	/* tag_origin reports the entity's own angles, so a freshly spawned carrier
	 * at (0,0,0) stood the swirl upright on its edge. The retired bare playFX
	 * never set angles either; it fell back to Scr_SetFxAngles' default 270
	 * pitch, which is what laid the effect flat on the sand. Restore that. */
	carrier.angles = ( 270, 0, 0 );
	/* Register the carrier BEFORE the wait. clear_sand() can run inside the same
	 * frame as the descent (a jump press, a wave end, a death); the old order
	 * only published the carrier after the wait, so that clear found nothing to
	 * stop and the swirl stayed on the sand for the rest of the match -- the
	 * "流沙残留不消失" report. */
	self.zarena_sand_fx_carrier = carrier;
	/* Give the carrier a frame to reach the client before its tagged event, the
	 * same reason the dog's glow waits. */
	wait 0.05;
	if ( !isDefined( self.zarena_sand_started ) )
	{
		sand_release_fx( self );
		return;
	}
	playFxOnTag( level.zarena_quicksand_fx, carrier, "tag_origin" );
}

sand_release_fx( ent )
{
	if ( !isDefined( ent.zarena_sand_fx_carrier ) )
		return;
	if ( isDefined( level.zarena_quicksand_fx ) && level.zarena_quicksand_fx > 0 )
		stopFxOnTag( level.zarena_quicksand_fx, ent.zarena_sand_fx_carrier, "tag_origin" );
	ent.zarena_sand_fx_carrier delete();
	ent.zarena_sand_fx_carrier = undefined;
}

/* Disconnect teardown: the swirl carrier outlives the player otherwise. The
 * old anchor argument is gone with the linkTo. */
sand_cleanup()
{
	self waittill( "disconnect" );
	sand_release_fx( self );
	self.zarena_sand_watch = undefined;
}

sand_tick( now )
{
	/* A dead player never resumes the descent: clear the pull and the swirl so a
	 * corpse does not leave a standing hole behind. */
	if ( !isAlive( self ) )
	{
		self clear_sand();
		return;
	}
	if ( isDefined( self.zarena_sand_started ) && isDefined( self.zarena_sand_surface ) )
	{
		if ( self jumpButtonPressed() || self forwardButtonPressed() || self backButtonPressed() ||
		     self moveLeftButtonPressed() || self moveRightButtonPressed() )
		{
			self clear_sand();
			self.zarena_sand_escape_until = now + 1000;
			return;
		}
		depth = min( 24, ( now - self.zarena_sand_started ) / 1000.0 * 4 );
		self setOrigin( self.zarena_sand_surface - ( 0, 0, depth ) );
		if ( now >= self.zarena_event_sand_at )
		{
			self.zarena_event_sand_at = now + 1000;
			self hazard_damage( 8, self.zarena_sand_surface );
		}
		return;
	}
	if ( !self sand_ground() )
	{
		self.zarena_event_sand_at = undefined;
		return;
	}
	if ( isDefined( self.zarena_sand_escape_until ) && now < self.zarena_sand_escape_until ) return;
	if ( !isDefined( self.zarena_event_sand_at ) )
		self.zarena_event_sand_at = now + 2500;
	else if ( now >= self.zarena_event_sand_at )
	{
		self.zarena_sand_surface = self.origin;
		self.zarena_sand_started = now;
		/* One swirl per descent, on a carrier that clear_sand/sand_cleanup can
		 * tear down. Threaded because spawning the carrier waits a frame for the
		 * client to receive it before the tagged event. */
		if ( !isDefined( self.zarena_sand_fx_carrier ) )
			self thread sand_attach_fx( self.origin );
		/* One teardown watcher per descent; it exits on disconnect or when the
		 * descent ends and re-arms on the next one. */
		if ( !isDefined( self.zarena_sand_watch ) )
		{
			self.zarena_sand_watch = true;
			self thread sand_cleanup();
		}
		self.zarena_event_sand_at = now + 1000;
	}
}

tick( state )
{
	now = getTime();
	if ( state.kind == "sand" )
		self sand_tick( now );
	else if ( state.kind == "rain" )
	{
		v = self getVelocity();
		if ( self wet_ground() )
		{
			// The water runs DOWNHILL along the surface underfoot. The old body
			// pushed +Y on every wet surface regardless of which bank the
			// stream ran on.
			flow = self stream_flow();
			self setVelocity( ( v[ 0 ] + flow[ 0 ] * 65, v[ 1 ] + flow[ 1 ] * 65, v[ 2 ] ) );
		}
		else if ( self sand_ground() && v[ 0 ] * v[ 0 ] + v[ 1 ] * v[ 1 ] > 10000 )
			self setVelocity( ( v[ 0 ] * 1.07, v[ 1 ] * 1.07, v[ 2 ] ) );
	}
	else if ( state.kind == "electric" )
	{
		// state.power is set for the whole event in run(); the retired
		// generator gate was never driven, so it can never turn this on.
		if ( state.power && self wet_ground() && ( !isDefined( self.zarena_event_hit_at ) || now >= self.zarena_event_hit_at ) )
		{
			self.zarena_event_hit_at = now + 1000;
			if ( level.zarena_electric_water_fx > 0 ) playFX( level.zarena_electric_water_fx, self.origin );
			self hazard_damage( 12, self.origin );
		}
	}
	else if ( state.kind == "siege" ) self use_cannon( state );

	if ( isDefined( self.zarena_event_fire_until ) )
	{
		if ( now >= self.zarena_event_fire_until || !self hasWeapon( self.zarena_event_fire_weapon ) )
			self clear_fire_reward();
		else if ( self getWeaponAmmoClip( self.zarena_event_fire_weapon ) < 1 )
			self setWeaponAmmoClip( self.zarena_event_fire_weapon, 1 );
	}
}

hazard_damage( damage, origin )
{
	self doDamage( damage, origin );
}

cave_in( state )
{
	if ( getTime() < state.next_cycle_at ) return;
	state.next_cycle_at = getTime() + 5500;
	players = [];
	foreach ( player in getPlayers() )
	{
		if ( maps\mp\gametypes\_zarena_team_skills::usable( player ) ) players[ players.size ] = player;
	}
	if ( !players.size ) return;
	player = players[ randomInt( players.size ) ];
	point = player.origin;
	ceiling = bulletTrace( point + ( 0, 0, 44 ), point + ( 0, 0, 540 ), false, player );
	if ( ceiling[ "fraction" ] >= 1 || ceiling[ "normal" ][ 2 ] > -0.35 ) return;
	// The rocks leave the ceiling, not the floor: play the fall at the ceiling
	// hit and let the impact follow at the same point the damage lands on.
	fall_origin = point + ( 0, 0, 44 ) + ( ceiling[ "position" ] - ( point + ( 0, 0, 44 ) ) ) * 0.9;
	if ( level.zarena_falling_rocks_fx > 0 ) playFX( level.zarena_falling_rocks_fx, fall_origin );
	level thread debris_strike( state, point );
}

debris_strike( state, point )
{
	wait( 1.35 );
	if ( !current( state ) ) return;
	if ( level.zarena_rock_impact_fx > 0 ) playFX( level.zarena_rock_impact_fx, point );
	foreach ( player in getPlayers() )
	{
		if ( maps\mp\gametypes\_zarena_team_skills::usable( player ) && distanceSquared( player.origin, point ) <= 96 * 96 )
			player hazard_damage( 28, point + ( 0, 0, 80 ) );
	}
}

/* THE FORTRESS GUNS, ON THE ZONE'S OWN MARKERS.
 *
 * The addon zone authors three capture rings (trigger_radius, model
 * prop_flag_neutral, targetname cannon_flag):
 *   left   (-864,   64, 646)   -> cannons_left
 *   center (-354, -832, 686)   -> cannons_center_1/2/3
 *   right  (-880,-1676, 646)   -> cannons_right
 * The ring radius is 192. Those origins are the capture points; the pieces
 * themselves are the fallback pirateship models (spawn_island_cannons), whose
 * stands sit next to the rings. Capturing a ring arms every gun in its group.
 *
 * THE FLAG IS THE ZONE'S OWN MODEL (prop_flag_neutral), spawned as a plain
 * script_model because the addon's entities do not reach the server's level
 * load. A second fallback model name is probed before giving up: the meter and
 * the HUD run regardless of whether either model is mounted. */
find_cannons()
{
	if ( isDefined( level.zarena_capture_ready ) && level.zarena_capture_ready ) return;
	level.zarena_capture_ready = true;

	/* THE CAPTURE RINGS ARE THE ZONE'S OWN MARKERS.
	 *
	 * The addon zone authors three capture volumes (trigger_radius, model
	 * prop_flag_neutral, targetname cannon_flag), one per gun group:
	 *   1  left   (-864,   64, 646)  -> cannons_left
	 *   2  center (-354, -832, 686)  -> cannons_center_1/2/3
	 *   3  right  (-880,-1676, 646)  -> cannons_right
	 * The ring radius is 192.
	 *
	 * ALL STATE LIVES IN LEVEL PARALLEL ARRAYS, NOT IN STRUCTS. GSC passes
	 * arrays by value: the first build iterated a struct array with foreach
	 * and every ring.capture write landed on the iteration copy, so the meter
	 * never moved and nothing ever claimed (the "进度条不动/不能占领" report).
	 * Indexed writes through level.* are the working form. */
	level.zarena_ring_origin = [];
	level.zarena_ring_radius = [];
	level.zarena_ring_number = [];
	level.zarena_ring_group = [];
	level.zarena_ring_capture = [];
	level.zarena_ring_claimed = [];
	level.zarena_ring_next_fire = [];
	level.zarena_ring_flag = [];

	origins = [];
	origins[ 0 ] = ( -864, 64, 646 );
	origins[ 1 ] = ( -354, -832, 686 );
	origins[ 2 ] = ( -880, -1676, 646 );
	/* The zone's own gun-group names, in the same order as the rings. */
	groups = [];
	groups[ 0 ] = "left";
	groups[ 1 ] = "center";
	groups[ 2 ] = "right";

	flag_model = level.zarena_flag_model;
	codolprintln( "CoDOL zarena: capture flag model " + flag_model );
	/* The capture meter's shaders and the flag model are precached in init():
	 * precache calls are only legal before the first wait, and this function
	 * runs from the wave loop. */

	for ( k = 0; k < 3; k++ )
	{
		level.zarena_ring_origin[ k ] = origins[ k ];
		level.zarena_ring_radius[ k ] = 192;
		level.zarena_ring_number[ k ] = k + 1;
		level.zarena_ring_group[ k ] = groups[ k ];
		level.zarena_ring_capture[ k ] = 0;
		level.zarena_ring_claimed[ k ] = false;
		level.zarena_ring_next_fire[ k ] = 0;
		flag = undefined;
		if ( flag_model != "" )
		{
			flag = spawn( "script_model", origins[ k ] );
			if ( isDefined( flag ) )
			{
				flag setModel( flag_model );
				flag notSolid();
			}
		}
		level.zarena_ring_flag[ k ] = flag;
	}

	/* THE GUNS. The fallback pirateship pieces (spawn_island_cannons) are the
	 * barrels; each is owned by the ring whose flag stands next to it, and the
	 * group match is the zone's own naming (cannons_left / cannons_center_N /
	 * cannons_right). */
	level.zarena_site_origin = [];
	level.zarena_site_group = [];
	level.zarena_site_facing = [];
	level.zarena_site_claimed = [];
	level.zarena_site_autofire = [];
	level.zarena_site_next_fire = [];
	level.zarena_site_count = 0;
	names = [];
	names[ 0 ] = "cannons_left";
	names[ 1 ] = "cannons_right";
	names[ 2 ] = "cannons_center_1";
	names[ 3 ] = "cannons_center_2";
	names[ 4 ] = "cannons_center_3";
	foreach ( name in names )
	{
		pieces = getEntArray( name, "targetname" );
		if ( !pieces.size ) continue;
		i = level.zarena_site_count;
		/* THE MUZZLE PIECE, NOT pieces[0]. Each group is three entities
		 * (collision brush, stand, cannon); pieces[0] can be the brush or the
		 * stand, so the ball used to be born inside the carriage. The zone marks
		 * the actual cannon model script_noteworthy=cannon. */
		/* GSC compares types, not values: `undefined == "cannon"` throws
		 * "unmatching types" and aborts find_cannons, which is exactly why the
		 * guns stopped dealing damage. Guard the field before comparing. */
		barrel = pieces[ 0 ];
		for ( j = 0; j < pieces.size; j++ )
		{
			if ( !isDefined( pieces[ j ].script_noteworthy ) )
				continue;
			if ( pieces[ j ].script_noteworthy == "cannon" )
			{
				barrel = pieces[ j ];
				break;
			}
		}
		level.zarena_site_origin[ i ] = barrel.origin + ( 0, 0, 12 );
		/* THE GUN ONLY FIRES AHEAD.
		 *
		 * The barrels ship an authored yaw of 90 / 148 / 90 / 24 / 90, and three
		 * of five of those face INBOARD: measured against the zone's pathnodes,
		 * `cannons_left` at yaw 90 has 21 sand nodes in front and 120 behind. The
		 * guns used to swing a full 360 degrees instead, so a captured emplacement
		 * shelled the courtyard behind it.
		 *
		 * Each gun now keeps the bearing of the sand it covers (centroid of the
		 * pathnodes within reach, measured off the same zone), and a target in the
		 * back half is never picked. */
		level.zarena_site_facing[ i ] = site_facing( name );
		codolprintln( "CoDOL zarena: gun " + name + " faces " + level.zarena_site_facing[ i ] );
		if ( isSubStr( name, "center" ) )
			level.zarena_site_group[ i ] = "center";
		else if ( isSubStr( name, "left" ) )
			level.zarena_site_group[ i ] = "left";
		else
			level.zarena_site_group[ i ] = "right";
		level.zarena_site_claimed[ i ] = false;
		level.zarena_site_autofire[ i ] = false;
		level.zarena_site_next_fire[ i ] = 0;
		level.zarena_site_count = i + 1;
	}
	codolprintln( "CoDOL zarena: capture rings 3, guns " + level.zarena_site_count );
	level thread capture_tick();
}

/* THE CAPTURE IS A HOLD, NOT A KEY (the user, after the retail reference:
 * "站在范围就可以占领，不需要按键，和据点模式一样"). Standing in a ring
 * fills it over five seconds; leaving drains it twice as fast.
 *
 * ONE PASS PER RING, ON THE LEVEL. The meter used to be advanced from every
 * player's own tick against the same shared counter, so a squad of two filled
 * a ring twice as fast and a teammate standing outside drained the ring a
 * teammate was inside at double rate. The accumulation now happens once per
 * ring in capture_tick; this per-player function keeps only the shot a claimed
 * ring fires while someone stands at it.
 *
 * ALL RING STATE IS LEVEL PARALLEL ARRAYS touched by index -- the foreach
 * struct-copy trap is documented at find_cannons. */
use_cannon( state )
{
	if ( !isDefined( level.zarena_capture_ready ) || !level.zarena_capture_ready ) return;
	now = getTime();
	for ( k = 0; k < 3; k++ )
	{
		if ( !level.zarena_ring_claimed[ k ] ) continue;
		origin = level.zarena_ring_origin[ k ];
		if ( distanceSquared( self.origin, origin ) > level.zarena_ring_radius[ k ] * level.zarena_ring_radius[ k ] ) continue;
		/* A claimed ring adds one aimed shot on the old cadence while the
		 * player stands in it; the autofire thread keeps the cadence. */
		if ( now < level.zarena_ring_next_fire[ k ] ) continue;
		level.zarena_ring_next_fire[ k ] = now + 6500;
		best = undefined;
		/* THE RING SITS ON THE WALL, THE HORDE ON THE SAND BELOW IT. The reach
		 * used to be 800, but the rings are on the parapet (y 64 / -832 / -1676)
		 * while the horde walks the sand 1200-1800 units away, so a player
		 * standing in a captured ring never had a target in range and the gun
		 * read as "captured but unusable". Match the autofire thread's reach. */
		best_dist = getDvarInt( "zarena_cannon_player_range", 2600 );
		best_dist = best_dist * best_dist;
		if ( !isDefined( level.zarena_enemies ) ) continue;
		/* The ring fires through the piece it owns, so the arc test uses that
		 * piece: the first gun whose group matches this ring. center guns all
		 * share the same group, and their facings are within 30 degrees of each
		 * other, so one representative is enough. */
		gun = ring_gun( k );
		foreach ( enemy in level.zarena_enemies )
		{
			if ( !maps\mp\gametypes\_zarena_gambler::live_enemy( enemy ) ) continue;
			if ( !in_cannon_arc( gun, enemy.origin ) ) continue;
			d = distanceSquared( origin, enemy.origin );
			if ( d >= best_dist ) continue;
			best_dist = d;
			best = enemy;
		}
		if ( isDefined( best ) )
		{
			/* THE SAME GUN AS THE AUTOFIRE. This path dealt damage through the
			 * area-skill pulse only, so a player firing from a ring saw an
			 * invisible blast: no ball, no flash, no report. Run the real shot
			 * from the ring's own piece, then keep the pulse for the wider
			 * splash the ring is authored with. */
			/* NO DAMAGE FROM cannon_shot HERE. The pulse below is this ring's
			 * authored damage; passing the enemy would apply both and double it. */
			level thread cannon_shot( origin, best.origin, undefined );
			self maps\mp\gametypes\_zarena_area_skills::pulse( best.origin, undefined, 180, 200, 5, state.wave, self.zarena_team_assist_life );
		}
	}
}

/* Capture eligibility without the team-skill chain: the meter must fill for
 * anyone standing in the ring, whether or not their perks are live. */
capture_eligible( player )
{
	return isDefined( player ) && player.sessionteam == "allies" && player.sessionstate == "playing" &&
	       ( !isDefined( player.zarena_spawn_in_progress ) || !player.zarena_spawn_in_progress );
}

/* THE METER ADVANCES HERE, ONCE PER RING. 0.05 s matches the event tick that
 * used to drive it, so the five second hold stays five seconds. */
capture_tick()
{
	level endon( "zarena_end_game" );
	last_at = getTime();
	while ( isDefined( level.zarena_capture_ready ) && level.zarena_capture_ready && !level.gameEnded )
	{
		wait( 0.05 );
		now = getTime();
		delta = now - last_at;
		last_at = now;

		players = getPlayers();
		/* Between waves the meter freezes instead of draining: the fortress
		 * capture stays open from wave 13 through the siege, and the event
		 * state is cleared for a beat between each wave. */
		active_wave = delta > 0 && isDefined( level.zarena_wave_active ) && level.zarena_wave_active;
		if ( active_wave )
		{
			for ( k = 0; k < 3; k++ )
			{
				if ( level.zarena_ring_claimed[ k ] ) continue;
				inside = false;
				origin = level.zarena_ring_origin[ k ];
				radius_sq = level.zarena_ring_radius[ k ] * level.zarena_ring_radius[ k ];
				for ( i = 0; i < players.size; i++ )
				{
					if ( !capture_eligible( players[ i ] ) ) continue;
					if ( distanceSquared( players[ i ].origin, origin ) <= radius_sq )
					{
						inside = true;
						break;
					}
				}
				if ( inside )
					level.zarena_ring_capture[ k ] = min( 5000, level.zarena_ring_capture[ k ] + delta );
				else if ( level.zarena_ring_capture[ k ] > 0 )
					level.zarena_ring_capture[ k ] = max( 0, level.zarena_ring_capture[ k ] - 2 * delta );
				if ( level.zarena_ring_capture[ k ] >= 5000 )
					capture_claim( k );
			}
		}
		/* Each player sees only the ring they are standing in. Outside a live
		 * wave the meter is hidden rather than left frozen on screen. */
		for ( i = 0; i < players.size; i++ )
		{
			if ( !isDefined( players[ i ] ) ) continue;
			if ( active_wave ) players[ i ] capture_hud_update();
			else players[ i ] hide_capture_hud();
		}
	}
}

/* A CAPPED RING ARMS ITS GROUP'S GUNS AND ANNOUNCES ITSELF. The number appears
 * here and only here, in the subtitle. */
capture_claim( k )
{
	if ( level.zarena_ring_claimed[ k ] ) return;
	level.zarena_ring_claimed[ k ] = true;
	level.zarena_ring_capture[ k ] = 5000;
	for ( s = 0; s < level.zarena_site_count; s++ )
	{
		if ( level.zarena_site_group[ s ] == level.zarena_ring_group[ k ] &&
		     !level.zarena_site_autofire[ s ] )
		{
			level.zarena_site_autofire[ s ] = true;
			/* THE AUTOFIRE THREAD LOOPS ON THIS FLAG. Claiming only the ring
			 * left the loop's condition false on entry, so a captured gun
			 * never fired a round. */
			level.zarena_site_claimed[ s ] = true;
			level thread cannon_autofire( s );
			codolprintln( "CoDOL zarena: armed gun " + s + " group " + level.zarena_site_group[ s ] +
				" at " + level.zarena_site_origin[ s ] );
		}
	}
	foreach ( player in getPlayers() )
		player hide_capture_hud();
	level thread capture_success_text( level.zarena_ring_number[ k ] );
	maps\mp\gametypes\_zarena_announcer::cannon_claimed();
	codolprintln( "CoDOL zarena: cannon ring " + k + " claimed (hold-capture)" );
}

/* self = the player. Show the meter for the unclaimed ring this player stands
 * in, hide it everywhere else. The rings only exist in the fortress stage, so
 * a player who walks off with the region change keeps no stale meter. */
capture_hud_update()
{
	if ( level.gameEnded || !isDefined( level.zarena_region ) || level.zarena_region != "fortress" )
	{
		self hide_capture_hud();
		return;
	}
	for ( k = 0; k < 3; k++ )
	{
		if ( level.zarena_ring_claimed[ k ] ) continue;
		origin = level.zarena_ring_origin[ k ];
		if ( distanceSquared( self.origin, origin ) <= level.zarena_ring_radius[ k ] * level.zarena_ring_radius[ k ] )
		{
			self show_capture_hud( level.zarena_ring_capture[ k ] / 5000.0 );
			return;
		}
	}
	self hide_capture_hud();
}

/* THE CAPTURE METER: "占领中" over a blue bar that grows with the hold. NO
 * NUMBER HERE -- the ring's number belongs to the success subtitle only.
 *
 * THE FILL IS LEFT-ANCHORED AT THE BAR'S LEFT EDGE and widened as the hold
 * advances. It used to be centre-anchored with x = -width/2, which drew a
 * short strip in the middle of the frame and grew in both directions; that is
 * why the meter read as "not moving" on the first live shot. */
show_capture_hud( ratio )
{
	if ( !isDefined( self.zarena_capture_hud ) )
	{
		state = spawnStruct();
		state.label = newClientHudElem( self );
		state.label.alignX = "center";
		state.label.alignY = "middle";
		state.label.horzAlign = "center_adjustable";
		state.label.vertAlign = "middle";
		state.label.x = 0;
		state.label.y = 60;
		state.label.font = "hudbig";
		state.label.fontScale = 0.8;
		state.label.color = ( 1, 1, 1 );
		state.label.alpha = 0;
		state.label.sort = 10;
		state.label.foreground = true;
		state.label.archived = true;
		state.label.hidewheninmenu = true;
		state.back = newClientHudElem( self );
		state.back.alignX = "center";
		state.back.alignY = "middle";
		state.back.horzAlign = "center_adjustable";
		state.back.vertAlign = "middle";
		state.back.x = 0;
		state.back.y = 92;
		state.back.sort = 8;
		state.back.archived = true;
		state.back.foreground = true;
		state.back.color = ( 0.05, 0.05, 0.05 );
		state.back.alpha = 0;
		state.back setShader( "progress_bar_bg", 160, 9 );
		state.fill = newClientHudElem( self );
		/* The fill's LEFT edge sits on the bar's left edge (-80 of a 160 wide
		 * bar centred on x = 0); widening it then advances to the right. */
		state.fill.alignX = "left";
		state.fill.alignY = "middle";
		state.fill.horzAlign = "center_adjustable";
		state.fill.vertAlign = "middle";
		state.fill.x = -80;
		state.fill.y = 92;
		state.fill.sort = 9;
		state.fill.archived = true;
		state.fill.foreground = true;
		state.fill.color = ( 0.2, 0.75, 1 );
		state.fill.alpha = 0;
		state.fill setShader( "progress_bar_fill", 1, 6 );
		state.label setText( codol_gbkText( 2 ) );
		self.zarena_capture_hud = state;
	}
	state = self.zarena_capture_hud;
	state.label.alpha = 1;
	state.back.alpha = 0.8;
	state.fill.alpha = 1;
	width = int( min( 160, max( 1, 160 * ratio ) ) + 0.5 );
	state.fill setShader( "progress_bar_fill", width, 6 );
}

hide_capture_hud()
{
	if ( !isDefined( self.zarena_capture_hud ) )
		return;
	state = self.zarena_capture_hud;
	state.label.alpha = 0;
	state.back.alpha = 0;
	state.fill.alpha = 0;
}

/* THE SUCCESS SUBTITLE. The retail beat is a separate line with the ring's
 * number ("二号炮台占领成功！") under the crosshair -- not the meter, which
 * has already been hidden by capture_claim. One element per player, built
 * once, retired by the thread. */
capture_success_text( number )
{
	level endon( "zarena_end_game" );
	text = codol_gbkText( 4 + number );
	players = getPlayers();
	elems = [];
	for ( i = 0; i < players.size; i++ )
	{
		e = newClientHudElem( players[ i ] );
		e.alignX = "center";
		e.alignY = "middle";
		e.horzAlign = "center_adjustable";
		e.vertAlign = "middle";
		e.x = 0;
		e.y = 170;
		e.font = "hudbig";
		e.fontScale = 0.9;
		e.color = ( 1, 1, 1 );
		e.alpha = 1;
		e.sort = 41;
		e.foreground = true;
		e.archived = true;
		e.hidewheninmenu = true;
		e setText( text );
		elems[ elems.size ] = e;
	}
	wait 3;
	for ( i = 0; i < elems.size; i++ )
	{
		elems[ i ] fadeOverTime( 1 );
		elems[ i ].alpha = 0;
	}
	wait 1.2;
	for ( i = 0; i < elems.size; i++ )
		elems[ i ] destroy();
}

/* THE BEARING EACH GUN COVERS.
 *
 * Measured off the zone's own pathnode field, not the authored barrel angles
 * (three of five point inboard). Each value is the centroid bearing of the
 * sand nodes this gun can reach, and it is the direction the gun is allowed to
 * shoot: a target in the back half is never fired at. */
site_facing( name )
{
	if ( isSubStr( name, "left" ) )       return ( 0.816, -0.578, 0 );
	if ( isSubStr( name, "right" ) )      return ( 0.81,  0.59, 0 );
	if ( isSubStr( name, "center_1" ) )   return ( 0.96, -0.29, 0 );
	if ( isSubStr( name, "center_2" ) )   return ( 1.00,  0.10, 0 );
	if ( isSubStr( name, "center_3" ) )   return ( 0.93,  0.38, 0 );
	return ( 0.96, -0.29, 0 );
}

/* The gun a capture ring fires through: the first site in that ring's group.
 * Rings are indexed left/center/right, and the guns carry the same group name. */
ring_gun( ring_index )
{
	if ( !isDefined( level.zarena_site_group ) )
		return 0;
	group = level.zarena_ring_group[ ring_index ];
	for ( i = 0; i < level.zarena_site_group.size; i++ )
	{
		if ( level.zarena_site_group[ i ] == group )
			return i;
	}
	return 0;
}

/* Is the target in front of the gun? A gun with no recorded facing answers yes,
 * so a missing entry degrades to the old behaviour instead of silencing it. */
in_cannon_arc( index, point )
{
	if ( !isDefined( level.zarena_site_facing ) || !isDefined( level.zarena_site_facing[ index ] ) )
		return true;
	from = level.zarena_site_origin[ index ];
	facing = level.zarena_site_facing[ index ];
	to_target = ( point[ 0 ] - from[ 0 ], point[ 1 ] - from[ 1 ], 0 );
	/* vectorLength does not exist in this engine's script table; the squared
	 * length from the dot product is the portable test. */
	if ( vectorDot( to_target, to_target ) < 1 )
		return true;
	return vectorDot( vectorNormalize( to_target ), vectorNormalize( facing ) ) >= 0;
}

/* A captured emplacement bombards the lanes by itself. Runs on the level, not
 * on a player: the old shot needed someone standing at the cannon with +use,
 * so a claimed emplacement fell silent the moment the squad moved on.
 *
 * THE FIRING POINT IS THE PIECE. Each gun keeps its own cannons fallback piece
 * (spawn_island_cannons), so the shot lands from the barrel and not from the
 * capture ring on the wall above it. Index-driven like every other ring state. */
cannon_autofire( site_index )
{
	level endon( "zarena_end_game" );
	firing_point = level.zarena_site_origin[ site_index ];
	while ( level.zarena_site_claimed[ site_index ] )
	{
		wait 1;
		if ( level.gameEnded || level.zarena_region != "fortress" ||
		     ( !isDefined( level.zarena_wave_active ) || !level.zarena_wave_active ) ||
		     getTime() < level.zarena_site_next_fire[ site_index ] || !isDefined( level.zarena_enemies ) )
			continue;
		best = undefined;
		best_dist = 2600 * 2600;
		foreach ( enemy in level.zarena_enemies )
		{
			if ( !maps\mp\gametypes\_zarena_gambler::live_enemy( enemy ) )
				continue;
			/* NO SHOT AT THE GUN'S BACK. */
			if ( !in_cannon_arc( site_index, enemy.origin ) )
				continue;
			d = distanceSquared( firing_point, enemy.origin );
			if ( d >= best_dist )
				continue;
			best_dist = d;
			best = enemy;
		}
		if ( !isDefined( best ) )
			continue;
		level.zarena_site_next_fire[ site_index ] = getTime() + 6000;
		/* THE SHOT MUST FLY. The previous version played the flash, played the
		 * impact FX at the mark and dealt the damage in the same frame, which is
		 * exactly the user's "直接爆炸的 没有射出去": there was no projectile, so
		 * the impact read as the gun exploding in place.
		 *
		 * The map ships za_island_goliath_cannonball_projectile, so the ball is a
		 * real script_model that travels from the barrel to the mark, and the
		 * damage is dealt only when it lands. */
		level thread cannon_shot( firing_point, best.origin, best );
		codolprintln( "CoDOL zarena: cannon autofire site " + site_index + " firing at ent " + best getEntityNumber() );
	}
}

/* ONE CANNON REPORT: the ball leaves the barrel, arcs to the mark, and only then
 * explodes.
 *
 * BOTH SOUNDS ARE PLAYED AT POSITIONS. `from playSound( ... )` was called with a
 * coordinate vector, not an entity, so nothing ever reached the client -- the
 * user's "炮没有声音". playSoundAtPosition is the builtin the rest of the engine
 * uses for a sound with no owning entity. */
cannon_shot( from, to, target )
{
	level endon( "zarena_end_game" );

	start = from + ( 0, 0, 40 );
	mark = to + ( 0, 0, 24 );

	playSoundAtPosition( "cannon_fire", start );
	if ( isDefined( level.zarena_cannon_flash_fx ) && level.zarena_cannon_flash_fx > 0 )
		playFX( level.zarena_cannon_flash_fx, start );

	ball = undefined;
	if ( isDefined( level.zarena_cannonball_model ) && level.zarena_cannonball_model > 0 )
	{
		ball = spawn( "script_model", start );
		ball setModel( "za_island_goliath_cannonball_projectile" );
	}

	/* Flight time follows the range: a 300 unit shot snaps, a 2400 unit one arcs
	 * for most of a second. */
	flight = distance( start, mark );
	steps = int( flight / 110 ) + 8;
	if ( steps > 28 )
		steps = 28;
	for ( k = 1; k <= steps; k++ )
	{
		if ( level.gameEnded )
			break;
		t = k / steps;
		point = ( start[ 0 ] + ( mark[ 0 ] - start[ 0 ] ) * t,
			start[ 1 ] + ( mark[ 1 ] - start[ 1 ] ) * t,
			start[ 2 ] + ( mark[ 2 ] - start[ 2 ] ) * t + 90 * sin( 3.14159 * t ) );
		if ( isDefined( ball ) )
			ball.origin = point;
		wait( 0.025 );
	}
	if ( isDefined( ball ) )
		ball delete();

	if ( isDefined( level.zarena_cannon_impact_fx ) && level.zarena_cannon_impact_fx > 0 )
		playFX( level.zarena_cannon_impact_fx, mark );
	playSoundAtPosition( "cannonball_impact", mark );
	/* THE SHOT MUST ACTUALLY LAND DAMAGE, AND `undefined` IS NOT ALLOWED HERE.
	 *
	 * Logged verbatim, on every shot:
	 *   script runtime error: type undefined is not an entity:
	 *   target doDamage( 200, mark, undefined, undefined, ... )
	 * The native reads parameters 3 and 4 with Scr_GetEntity
	 * (codol_script_combat_builtins.c:147), and a supplied undefined is a type
	 * error there -- so the statement threw and the gun fired, flashed and
	 * exploded without ever dealing a point.
	 *
	 * The two-argument form is the one every other call in this module uses
	 * (`self doDamage( damage, origin )`), so it needs no attacker at all.
	 * 250 leaves a wave-14 grunt (350 hp) at 29%; dvar-tunable. */
	if ( isDefined( target ) && isDefined( target.health ) && target.health > 0 )
	{
		dmg = getDvarInt( "zarena_cannon_damage", 250 );
		target doDamage( dmg, mark );
		codolprintln( "CoDOL zarena: cannon hit ent " + target getEntityNumber() + " for " + dmg );
	}
}

give_fire_reward()
{
	if ( isDefined( self.zarena_event_fire_until ) ) return false;
	weapon = level.zarena_event_fire;
	if ( weapon == "none" ) weapon = level.zarena_event_frag;
	if ( weapon == "none" || !codol_isWeaponPublished( weapon ) ) return false;
	before = self getOffhandEquipment( 0 );
	owned = self hasWeapon( weapon );
	if ( !owned ) self giveWeapon( weapon );
	if ( !self hasWeapon( weapon ) ) return false;
	self.zarena_event_fire_weapon = weapon;
	self.zarena_event_fire_owned = owned;
	self.zarena_event_fire_clip = self getWeaponAmmoClip( weapon );
	self.zarena_event_fire_before = before;
	self.zarena_event_fire_until = getTime() + 30000;
	self setOffhandEquipment( weapon, self getOffhandEquipment( 1 ), self getOffhandEquipment( 2 ) );
	self setWeaponAmmoClip( weapon, 1 );
	maps\mp\gametypes\_zarena_announcer::pickup_line( "fire" );
	return true;
}

fire_hit( enemy, weapon, means )
{
	if ( means != "MOD_GRENADE_SPLASH" || !isDefined( self.zarena_event_fire_until ) ||
	     getTime() >= self.zarena_event_fire_until || weapon != self.zarena_event_fire_weapon ||
	     isDefined( enemy.zarena_event_burning ) || !isDefined( self.zarena_team_assist_life ) )
		return;
	enemy.zarena_event_burning = true;
	enemy thread burn( self, level.zarena_current_wave, self.zarena_team_assist_life );
}

burn( attacker, wave, life )
{
	self endon( "death" );
	for ( tick = 0; tick < 3; tick++ )
	{
		wait( 0.5 );
		if ( !maps\mp\gametypes\_zarena_gambler::live_enemy( self ) || !level.zarena_wave_active ||
		     level.zarena_current_wave != wave || !maps\mp\gametypes\_zarena_team_skills::usable( attacker ) ||
		     attacker.zarena_team_assist_life != life )
			break;
		self doDamage( 10, self.origin, attacker, attacker, 0, "MOD_UNKNOWN" );
	}
	self.zarena_event_burning = undefined;
}

clear_fire_reward()
{
	if ( !isDefined( self.zarena_event_fire_until ) ) return;
	self.zarena_event_fire_until = undefined;
	weapon = self.zarena_event_fire_weapon;
	restore = self getOffhandEquipment( 0 ) == weapon;
	if ( self hasWeapon( weapon ) )
	{
		if ( self.zarena_event_fire_owned )
			self setWeaponAmmoClip( weapon, self.zarena_event_fire_clip );
		else
			self takeWeapon( weapon );
	}
	self.zarena_event_fire_weapon = undefined;
	self.zarena_event_fire_owned = undefined;
	self.zarena_event_fire_clip = undefined;
	if ( restore )
	{
		before = self.zarena_event_fire_before;
		if ( before != "none" && !self hasWeapon( before ) ) before = "none";
		self setOffhandEquipment( before, self getOffhandEquipment( 1 ), self getOffhandEquipment( 2 ) );
	}
	self.zarena_event_fire_before = undefined;
}
