// Clean-room ZM world interactions: doors, debris, power, perks, Pack-a-Punch,
// mystery box, wall buys, ammo boxes, traps, factory pads, intel, and powerups.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;
#include maps\mp\gametypes\_zm_weapons;
#include maps\mp\gametypes\_zm_barricades;

precache_world_shaders()
{
	precacheShader( "damage_feedback" );
	precacheShader( "kill_feedback" );
	precacheShader( "damage_feedback_headshot" );
	precacheShader( "kill_feedback_headshot" );
	precacheShader( "zombie_powerswitch_icon" );
	precacheShader( "zombie_claw1" );
	precacheShader( "zombie_claw2" );
	precacheShader( "zombie_claw3" );
	precacheShader( "zombie_claw4" );
	precacheShader( "zombie_behind" );
	precacheShader( "overlay_frozen" );
	precacheShader( "specialty_instakill_zombies" );
	precacheShader( "specialty_doublepoints_zombies" );
	precacheShader( "specialty_firesale_zombies" );
	precacheShader( "magicbox_icon" );
	precacheShader( "packapunch_icon" );
	precacheShader( "zombie_portal_icon" );
	precacheShader( "zombie_portal_icon_flash" );
	precacheShader( "hud_fofbox_hostile_boss" );
	precacheShellShock( "pain_zm" );
	precacheShellShock( "electrocution" );
	precacheShellShock( "sonic" );
}

precache_world_assets()
{
	precache_world_shaders();
	precacheString( &"MP_PLUS" );
	precacheString( &"ZOMBIE_RANDOM_WEAPON_950" );
	precacheString( &"ZOMBIE_BOX_SHORT" );
	precacheString( &"ZOMBIE_CHEST_MAXAMMO" );
	precacheString( &"ZOMBIE_TRADE_WEAPON" );
	precacheString( &"ZOMBIE_ELECTRIC_SWITCH" );
	precacheString( &"ZOMBIE_NEED_POWER" );
	precacheString( &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_1000" );
	precacheString( &"ZOMBIE_DOOR_SHORT" );
	precacheString( &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_1000" );
	precacheString( &"ZOMBIE_DEBRIS_SHORT" );
	precacheString( &"ZOMBIE_PERK_JUGGERNAUT" );
	precacheString( &"ZOMBIE_PERK_JUGGERNAUT_EXP" );
	precacheString( &"ZOMBIE_PERK_FASTRELOAD" );
	precacheString( &"ZOMBIE_PERK_FASTRELOAD_EXP" );
	precacheString( &"ZOMBIE_PERK_DOUBLETAP" );
	precacheString( &"ZOMBIE_PERK_DOUBLETAP_EXP" );
	precacheString( &"ZOMBIE_PERK_QUICKREVIVE" );
	precacheString( &"ZOMBIE_PERK_QUICKREVIVE_EXP" );
	precacheString( &"ZOMBIE_PERK_PACKAPUNCH" );
	precacheString( &"ZOMBIE_PERK_PACKAPUNCH_EXP" );
	precacheString( &"ZOMBIE_UPGRADE_MAX" );
	precacheString( &"ZOMBIE_CANT_UPGRADE_WEAPON" );
	precacheString( &"ZOMBIE_CRATE_AMMO_REFILL" );
	precacheString( &"ZOMBIE_CRATE_AMMO_FULL" );
	precacheString( &"ZOMBIE_CRATE_AMMO_SHORT" );
	precacheString( &"ZOMBIE_BUTTON_BUY_TRAP" );
	precacheString( &"ZOMBIE_TRAP_ACTIVE" );
	precacheString( &"ZOMBIE_TRAP_COOLDOWN" );
	precacheString( &"ZOMBIE_TRAP_SHORT" );
	precacheString( &"ZOMBIE_POWER_UP_TPAD" );
	precacheString( &"ZOMBIE_TELEPORT_TO_CORE" );
	precacheString( &"ZOMBIE_TELEPORT_COOLDOWN" );
	precacheString( &"ZOMBIE_POWERUP_MAX_AMMO" );
	precacheString( &"ZOMBIE_GAME_OVER" );
	precacheString( &"ZOMBIE_WARNING_DOG_ARRIVED" );
	precacheString( &"ZOMBIE_WARNING_JUGGERNAUT_ARRIVED" );
	precacheString( &"ZOMBIE_BLACK_HOLE_BOMB" );
	precacheString( &"ZOMBIE_PLACEABLE_TRAP_FIRE" );
	precacheString( &"ZOMBIE_PLACEABLE_TRAP_FREEZE" );
	precacheString( &"ZOMBIE_PLACEABLE_TRAP_SHOCK" );
	precacheString( &"ZOMBIE_PLACEABLE_TRAP_SHRINK" );
	precache_powerup_and_perk_assets();
	precache_power_on_models();
	level.zm_hitmarker_shader = "damage_feedback";
	level.zm_killmarker_shader = "kill_feedback";
}

precache_power_on_models()
{
	models = [];
	models[ 0 ] = "zombie_vending_jugg_on";
	models[ 1 ] = "zombie_vending_revive_on";
	models[ 2 ] = "zombie_vending_speedcola_on";
	models[ 3 ] = "zombie_vending_doubletap_on";
	models[ 4 ] = "zombie_vending_packapunch_on";
	models[ 5 ] = "codo_asylum_electric_switch";
	models[ 6 ] = "zombie_power_lever_handle_arm03";
	models[ 7 ] = "codo_displayer";
	models[ 8 ] = "codo_light";
	models[ 9 ] = "codo_zombie_light_on";
	models[ 10 ] = "zombie_zapper_cagelight_green";
	models[ 11 ] = "zombie_zapper_cagelight_red";
	models[ 12 ] = "lights_indlight_on";
	for ( i = 0; i < models.size; i++ )
	{
		if ( codol_isModelMounted( models[ i ] ) )
		{
			precacheModel( models[ i ] );
		}
	}
}

precache_powerup_and_perk_assets()
{
	models = [];
	models[ 0 ] = "zombie_ammocan";
	models[ 1 ] = "zombie_skull";
	models[ 2 ] = "zombie_bomb";
	models[ 3 ] = "zombie_x2_icon";
	models[ 4 ] = "zombie_carpenter";
	models[ 5 ] = "zombie_teddybear";
	models[ 6 ] = "zombie_pickup_perk_bottle";
	models[ 7 ] = "zombie_charge";
	for ( i = 0; i < models.size; i++ )
	{
		if ( codol_isModelMounted( models[ i ] ) )
		{
			precacheModel( models[ i ] );
		}
	}
	drinks = [];
	drinks[ 0 ] = "zombie_perk_bottle_jugg";
	drinks[ 1 ] = "zombie_perk_bottle_sleight";
	drinks[ 2 ] = "zombie_perk_bottle_doubletap";
	drinks[ 3 ] = "zombie_perk_bottle_revive";
	drinks[ 4 ] = "zombie_knuckle_crack";
	for ( i = 0; i < drinks.size; i++ )
	{
		if ( codol_isWeaponMounted( drinks[ i ] ) )
		{
			precacheItem( drinks[ i ] );
		}
	}
}

init_world()
{
	init_flags();
	level.zm_score_since_drop = 0;
	level.zm_drop_increment = 2000;
	level.zm_next_drop_threshold = level.zm_drop_increment;
	level.zm_double_points_active = false;
	level.zm_insta_kill_active = false;
	level.zm_factory_all_linked = false;
	level.zm_intel_collected = 0;

	init_power();
	init_doors();
	init_debris();
	init_flag_blockers();
	init_perks();
	init_upgrade();
	init_chests();
	init_wallbuys();
	init_ammo_boxes();
	init_traps();
	init_factory_teleporter();
	init_intel();
}

player_activated_trigger( player )
{
	if ( !isDefined( player ) || !isPlayer( player ) )
	{
		return false;
	}
	if ( isDefined( self.classname ) && self.classname == "trigger_use_touch" )
	{
		return true;
	}
	return player useButtonPressed();
}

// ------------------------------------------------------------------ POWER

init_power()
{
	zm_flag_init( "power_on" );
	level thread power_switch_think();
	level thread power_on_apply();
}

power_switch_think()
{
	trigs = getEntArray( "use_elec_switch", "targetname" );
	if ( trigs.size < 1 )
	{
		zm_flag_set( "power_on" );
		return;
	}
	for ( i = 0; i < trigs.size; i++ )
	{
		trigs[ i ] setCursorHint( "HINT_NOICON" );
		trigs[ i ] setHintString( &"ZOMBIE_ELECTRIC_SWITCH", "[{+activate}]" );
	}
	trig = trigs[ 0 ];
	for ( ;; )
	{
		trig waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !player useButtonPressed() )
		{
			continue;
		}
		break;
	}
	for ( i = 0; i < trigs.size; i++ )
	{
		trigs[ i ] setHintString( "" );
		trigs[ i ] delete();
	}
	if ( isDefined( trig.script_flag ) )
	{
		tokens = strTok( trig.script_flag, "," );
		for ( i = 0; i < tokens.size; i++ )
		{
			zm_flag_init( tokens[ i ] );
			zm_flag_set( tokens[ i ] );
		}
	}
	zm_flag_set( "power_on" );
}

power_on_apply()
{
	zm_flag_wait( "power_on" );
	names = [];
	names[ 0 ] = "specialty_quickrevive_power_on";
	names[ 1 ] = "specialty_armorvest_power_on";
	names[ 2 ] = "specialty_fastreload_power_on";
	names[ 3 ] = "specialty_rof_power_on";
	names[ 4 ] = "specialty_longersprint_power_on";
	names[ 5 ] = "specialty_deadshot_power_on";
	names[ 6 ] = "Pack_A_Punch_on";
	for ( i = 0; i < names.size; i++ )
	{
		level notify( names[ i ] );
	}
	maps\mp\gametypes\_zm_audio::play_voice_all( "crtx_reaction_power_on" );
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] iprintlnbold( "Power Restored!" );
	}
	level thread power_on_visuals();
	zm_log( "power on" );
}

power_on_visuals()
{
	lever = getEnt( "elec_switch", "targetname" );
	if ( isDefined( lever ) )
	{
		lever rotateRoll( -90, 0.3, 0.05, 0.05 );
	}
	level.zm_power_fx_ents = [];
	level thread power_cleanup_fx_on_end();
	power_on_swap_models();
	fxStructs = [];
	fxStructs[ 0 ] = "elec_switch_fx";
	fxStructs[ 1 ] = "switch_fx";
	fxStructs[ 2 ] = "electrical_surge";
	fxStructs[ 3 ] = "electrical_circuit";
	fxStructs[ 4 ] = "electric_middle_door";
	fxStructs[ 5 ] = "revive_electric_wire";
	fxStructs[ 6 ] = "electric_fast_reload";
	fxStructs[ 7 ] = "electric_double_tap";
	for ( i = 0; i < fxStructs.size; i++ )
	{
		st = common_scripts\utility::getstruct( fxStructs[ i ], "targetname" );
		if ( isDefined( st ) )
		{
			maps\mp\gametypes\_zm_audio::zm_play_fx( "elec_bolt", st.origin );
			maps\mp\gametypes\_zm_audio::zm_play_fx( "elec_shock", st.origin );
		}
	}
	level thread power_trap_lights_loop();
}

power_cleanup_fx_on_end()
{
	level waittill( "game_ended" );
	if ( isDefined( level.zm_power_fx_ents ) )
	{
		for ( i = 0; i < level.zm_power_fx_ents.size; i++ )
		{
			if ( isDefined( level.zm_power_fx_ents[ i ] ) )
			{
				level.zm_power_fx_ents[ i ] delete();
			}
		}
		level.zm_power_fx_ents = [];
	}
}

power_spawn_ambient_fx( fxKey, origin )
{
	if ( !isDefined( level.zm_fx ) || !isDefined( level.zm_fx[ fxKey ] ) )
	{
		return;
	}
	ent = spawnFx( level.zm_fx[ fxKey ], origin );
	if ( isDefined( ent ) )
	{
		triggerFx( ent );
		level.zm_power_fx_ents[ level.zm_power_fx_ents.size ] = ent;
	}
}

power_on_swap_one_model( ent, mdl )
{
	if ( mdl == "zombie_vending_jugg" && codol_isModelMounted( "zombie_vending_jugg_on" ) )
	{
		ent setModel( "zombie_vending_jugg_on" );
		power_spawn_ambient_fx( "cola_jugg", ent.origin + ( 0, 0, 48 ) );
		return true;
	}
	if ( mdl == "zombie_vending_revive" && codol_isModelMounted( "zombie_vending_revive_on" ) )
	{
		ent setModel( "zombie_vending_revive_on" );
		power_spawn_ambient_fx( "cola_revive", ent.origin + ( 0, 0, 48 ) );
		return true;
	}
	if ( mdl == "zombie_vending_speedcola" && codol_isModelMounted( "zombie_vending_speedcola_on" ) )
	{
		ent setModel( "zombie_vending_speedcola_on" );
		power_spawn_ambient_fx( "cola_speed", ent.origin + ( 0, 0, 48 ) );
		return true;
	}
	if ( mdl == "zombie_vending_doubletap" && codol_isModelMounted( "zombie_vending_doubletap_on" ) )
	{
		ent setModel( "zombie_vending_doubletap_on" );
		power_spawn_ambient_fx( "cola_doubletap", ent.origin + ( 0, 0, 48 ) );
		return true;
	}
	if ( mdl == "zombie_vending_packapunch" && codol_isModelMounted( "zombie_vending_packapunch_on" ) )
	{
		ent setModel( "zombie_vending_packapunch_on" );
		power_spawn_ambient_fx( "pap_fx", ent.origin + ( 0, 0, 48 ) );
		power_spawn_ambient_fx( "pap_elec", ent.origin + ( 0, 0, 56 ) );
		return true;
	}
	return power_on_swap_fixture_model( ent, mdl );
}

power_on_swap_fixture_model( ent, mdl )
{
	if ( mdl == "codo_asylum_electric_switch_off" && codol_isModelMounted( "codo_asylum_electric_switch" ) )
	{
		ent setModel( "codo_asylum_electric_switch" );
		power_spawn_ambient_fx( "powerbox_on", ent.origin );
		return true;
	}
	if ( mdl == "zombie_power_lever_handle_arm03_off" && codol_isModelMounted( "zombie_power_lever_handle_arm03" ) )
	{
		ent setModel( "zombie_power_lever_handle_arm03" );
		return true;
	}
	if ( mdl == "codo_displayer_off" && codol_isModelMounted( "codo_displayer" ) )
	{
		ent setModel( "codo_displayer" );
		return true;
	}
	if ( mdl == "codo_light_off" && codol_isModelMounted( "codo_light" ) )
	{
		ent setModel( "codo_light" );
		return true;
	}
	if ( mdl == "codo_zombie_light_off" && codol_isModelMounted( "codo_zombie_light_on" ) )
	{
		ent setModel( "codo_zombie_light_on" );
		return true;
	}
	if ( mdl == "zombie_zapper_cagelight" && codol_isModelMounted( "zombie_zapper_cagelight_green" ) )
	{
		ent setModel( "zombie_zapper_cagelight_green" );
		return true;
	}
	if ( mdl == "lights_cagelight_red_off" && codol_isModelMounted( "lights_indlight_on" ) )
	{
		ent setModel( "lights_indlight_on" );
		return true;
	}
	return false;
}

power_on_swap_models()
{
	models = getEntArray( "script_model", "classname" );
	swapped = 0;
	for ( i = 0; i < models.size; i++ )
	{
		ent = models[ i ];
		if ( !isDefined( ent ) || !isDefined( ent.model ) )
		{
			continue;
		}
		if ( power_on_swap_one_model( ent, ent.model ) )
		{
			swapped = swapped + 1;
		}
	}
	zm_log( "power_on swapped " + swapped + " world models" );
}

power_trap_lights_loop()
{
	level endon( "game_ended" );
	lNames = [];
	lNames[ 0 ] = "zapper_fx_north";
	lNames[ 1 ] = "zapper_fx_south";
	lNames[ 2 ] = "zapper_light_fx";
	lNames[ 3 ] = "elec_switch_fx";
	for ( ;; )
	{
		for ( i = 0; i < lNames.size; i++ )
		{
			st = common_scripts\utility::getstruct( lNames[ i ], "targetname" );
			if ( isDefined( st ) )
			{
				maps\mp\gametypes\_zm_audio::zm_play_fx( "elec_spark", st.origin );
			}
		}
		wait( 1.5 );
	}
}

// ------------------------------------------------------------------ DOORS / DEBRIS

init_doors()
{
	doors = getEntArray( "zombie_door", "targetname" );
	for ( i = 0; i < doors.size; i++ )
	{
		d = doors[ i ];
		if ( !isDefined( d.target ) )
		{
			continue;
		}
		if ( isDefined( d.script_flag ) )
		{
			tokens = strTok( d.script_flag, "," );
			for ( j = 0; j < tokens.size; j++ )
			{
				zm_flag_init( tokens[ j ] );
			}
		}
		d setCursorHint( "HINT_NOICON" );
		d setHintString( &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_1000", "[{+activate}]" );
		if ( isDefined( d.classname ) && d.classname == "trigger_use" )
		{
			d useTriggerRequireLookAt();
		}
		d thread door_think();
	}
}

door_think()
{
	electric = isDefined( self.script_noteworthy ) && ( self.script_noteworthy == "electric_door" || self.script_noteworthy == "electric_buyable_door" );
	if ( electric )
	{
		self setHintString( &"ZOMBIE_NEED_POWER" );
		zm_flag_wait( "power_on" );
	}
	if ( isDefined( self.script_noteworthy ) && self.script_noteworthy == "electric_door" )
	{
		door_activate();
		return;
	}
	self setHintString( &"ZOMBIE_BUTTON_BUY_OPEN_DOOR_1000", "[{+activate}]" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !player useButtonPressed() )
		{
			continue;
		}
		cost = zm_battery_unit();
		if ( !player maps\mp\gametypes\_zm_score::spend_energy( cost ) )
		{
			player iprintlnbold( &"ZOMBIE_DOOR_SHORT" );
			wait( 0.4 );
			continue;
		}
		door_activate();
		return;
	}
}

delete_door_triggers( targetName )
{
	all = getEntArray( "zombie_door", "targetname" );
	for ( i = 0; i < all.size; i++ )
	{
		if ( isDefined( all[ i ].target ) && all[ i ].target == targetName )
		{
			all[ i ] setHintString( "" );
			all[ i ] delete();
		}
	}
}

door_activate()
{
	targetName = self.target;
	if ( isDefined( self.script_flag ) )
	{
		tokens = strTok( self.script_flag, "," );
		for ( i = 0; i < tokens.size; i++ )
		{
			zm_flag_init( tokens[ i ] );
			zm_flag_set( tokens[ i ] );
		}
	}
	time = 1.0;
	if ( isDefined( self.script_transition_time ) )
	{
		time = self.script_transition_time;
	}
	targets = getEntArray( targetName, "targetname" );
	for ( i = 0; i < targets.size; i++ )
	{
		t = targets[ i ];
		if ( t.classname == "script_brushmodel" )
		{
			t connectpaths();
		}
		if ( isDefined( t.script_noteworthy ) && t.script_noteworthy == "clip" )
		{
			t delete();
			continue;
		}
		if ( isDefined( t.script_angles ) )
		{
			t rotateTo( t.script_angles, time, 0.2, 0.2 );
			t notSolid();
			continue;
		}
		if ( isDefined( t.script_vector ) )
		{
			t moveTo( t.origin + t.script_vector, time, time * 0.25, time * 0.25 );
			t notSolid();
			continue;
		}
		if ( isDefined( t.script_string ) && t.script_string == "anim" )
		{
			t delete();
			continue;
		}
		t notSolid();
		t delete();
	}
	delete_door_triggers( targetName );
}

init_debris()
{
	debris = getEntArray( "zombie_debris", "targetname" );
	for ( i = 0; i < debris.size; i++ )
	{
		d = debris[ i ];
		if ( isDefined( d.script_flag ) )
		{
			zm_flag_init( d.script_flag );
		}
		d setCursorHint( "HINT_NOICON" );
		d setHintString( &"ZOMBIE_BUTTON_BUY_CLEAR_DEBRIS_1000", "[{+activate}]" );
		if ( isDefined( d.classname ) && d.classname == "trigger_use" )
		{
			d useTriggerRequireLookAt();
		}
		d thread debris_think();
	}
}

debris_think()
{
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !player useButtonPressed() )
		{
			continue;
		}
		if ( !player maps\mp\gametypes\_zm_score::spend_energy( zm_battery_unit() ) )
		{
			player iprintlnbold( &"ZOMBIE_DEBRIS_SHORT" );
			wait( 0.4 );
			continue;
		}
		if ( isDefined( self.script_flag ) )
		{
			tokens = strTok( self.script_flag, "," );
			for ( i = 0; i < tokens.size; i++ )
			{
				zm_flag_init( tokens[ i ] );
				zm_flag_set( tokens[ i ] );
			}
		}
		debris_clear_targets( self.target );
		return;
	}
}

debris_clear_targets( targetName )
{
	all = getEntArray( "zombie_debris", "targetname" );
	for ( i = 0; i < all.size; i++ )
	{
		if ( isDefined( all[ i ].target ) && all[ i ].target == targetName )
		{
			all[ i ] setHintString( "" );
			all[ i ] delete();
		}
	}
	targets = getEntArray( targetName, "targetname" );
	for ( i = 0; i < targets.size; i++ )
	{
		level thread debris_clear_one( targets[ i ] );
	}
}

debris_clear_one( t )
{
	if ( !isDefined( t ) )
	{
		return;
	}
	if ( t.classname == "script_brushmodel" )
	{
		t connectpaths();
	}
	if ( isDefined( t.script_noteworthy ) && t.script_noteworthy == "clip" )
	{
		t notSolid();
		t delete();
		return;
	}
	t notSolid();
	maps\mp\gametypes\_zm_audio::zm_play_fx( "debris_dust", t.origin );
	maps\mp\gametypes\_zm_audio::zm_play_fx( "debris_brown", t.origin );
	if ( isDefined( t.script_linkTo ) && t.script_linkTo != "" )
	{
		ends = getEntArray( t.script_linkTo, "targetname" );
		if ( ends.size > 0 )
		{
			t moveTo( ends[ 0 ].origin, 0.9, 0.15, 0.15 );
			t rotateTo( t.angles + ( 20 + randomInt( 40 ), randomInt( 90 ), 25 + randomInt( 45 ) ), 0.9 );
			wait( 0.95 );
			if ( isDefined( t ) )
			{
				t delete();
			}
			return;
		}
	}
	// Retail jiggle debris props have no script_linkTo: launch, tumble, and drop clear.
	lift = ( randomInt( 120 ) - 60, randomInt( 120 ) - 60, 72 + randomInt( 48 ) );
	t moveTo( t.origin + lift, 0.45, 0.05, 0.15 );
	t rotateTo( t.angles + ( 45 + randomInt( 70 ), 90 + randomInt( 120 ), 35 + randomInt( 60 ) ), 0.95 );
	wait( 0.45 );
	if ( isDefined( t ) )
	{
		t moveTo( t.origin - ( 0, 0, 140 ), 0.5, 0.1, 0.05 );
		wait( 0.55 );
	}
	if ( isDefined( t ) )
	{
		t delete();
	}
}

init_flag_blockers()
{
	blockers = getEntArray( "flag_blocker", "targetname" );
	for ( i = 0; i < blockers.size; i++ )
	{
		if ( isDefined( blockers[ i ].script_flag ) )
		{
			zm_flag_init( blockers[ i ].script_flag );
			blockers[ i ] thread flag_blocker_think();
		}
	}
}

flag_blocker_think()
{
	zm_flag_wait( self.script_flag );
	self delete();
}

// ------------------------------------------------------------------ PERKS

perk_label( perk )
{
	if ( perk == "specialty_quickrevive" )
	{
		return "Quick Revive";
	}
	if ( perk == "specialty_armorvest" )
	{
		return "Juggernog";
	}
	if ( perk == "specialty_fastreload" )
	{
		return "Speed Cola";
	}
	if ( perk == "specialty_rof" )
	{
		return "Double Tap";
	}
	if ( perk == "specialty_longersprint" )
	{
		return "Stamin-Up";
	}
	if ( perk == "specialty_deadshot" )
	{
		return "Deadshot Daiquiri";
	}
	return perk;
}

player_has_perk( player, perk )
{
	if ( !isDefined( player ) || !isDefined( player.zm_perks ) )
	{
		return false;
	}
	return isDefined( player.zm_perks[ perk ] ) && player.zm_perks[ perk ];
}

perk_cost_batteries( player )
{
	count = 0;
	if ( isDefined( player.num_perks ) )
	{
		count = player.num_perks;
	}
	if ( count < 0 )
	{
		count = 0;
	}
	if ( count > 3 )
	{
		count = 3;
	}
	return 2 + count;
}

give_perk_to_player( player, perk )
{
	if ( !isDefined( player ) || !isPlayer( player ) || !isDefined( perk ) || perk == "" )
	{
		return;
	}
	if ( !isDefined( player.zm_perks ) )
	{
		player.zm_perks = [];
	}
	if ( player_has_perk( player, perk ) )
	{
		return;
	}
	if ( perk == "specialty_fastreload" )
	{
		player setAbilityModifier( "modReloadSpeedScale" );
		player setAbilityModifierValue( "modReloadSpeedScale", 2 );
	}
	else if ( perk == "specialty_rof" )
	{
		player setAbilityModifier( "modRateOfFire" );
		player setAbilityModifierValue( "modRateOfFire", 1.33 );
	}
	else if ( perk != "specialty_armorvest" && perk != "specialty_quickrevive" )
	{
		player setPerk( perk );
	}
	player.zm_perks[ perk ] = true;
	if ( !isDefined( player.num_perks ) )
	{
		player.num_perks = 0;
	}
	player.num_perks = player.num_perks + 1;
	if ( perk == "specialty_armorvest" )
	{
		player.premaxhealth = player.maxhealth;
		player.maxhealth = int( zm_get_var( "zombie_perk_juggernaut_health", 160 ) );
		player.health = player.maxhealth;
	}
	player notify( "perk_bought", perk );
}

init_perks()
{
	level.zombie_perk_machines = [];
	vending = getEntArray( "zombie_vending", "targetname" );
	for ( i = 0; i < vending.size; i++ )
	{
		if ( isDefined( vending[ i ].script_noteworthy ) )
		{
			level.zombie_perk_machines[ level.zombie_perk_machines.size ] = vending[ i ].script_noteworthy;
		}
		vending[ i ] thread vending_think();
	}
	zm_log( vending.size + " perk machines" );
}

set_perk_hint( perk, player )
{
	cost = 2;
	if ( isDefined( player ) )
	{
		cost = perk_cost_batteries( player );
	}
	if ( perk == "specialty_armorvest" )
	{
		self setHintString( &"ZOMBIE_PERK_JUGGERNAUT", cost, &"ZOMBIE_PERK_JUGGERNAUT_EXP" );
	}
	else if ( perk == "specialty_fastreload" )
	{
		self setHintString( &"ZOMBIE_PERK_FASTRELOAD", cost, &"ZOMBIE_PERK_FASTRELOAD_EXP" );
	}
	else if ( perk == "specialty_rof" )
	{
		self setHintString( &"ZOMBIE_PERK_DOUBLETAP", cost, &"ZOMBIE_PERK_DOUBLETAP_EXP" );
	}
	else if ( perk == "specialty_quickrevive" )
	{
		self setHintString( &"ZOMBIE_PERK_QUICKREVIVE", cost, &"ZOMBIE_PERK_QUICKREVIVE_EXP" );
	}
	else
	{
		self setHintString( &"ZOMBIE_PERK_JUGGERNAUT", cost, &"ZOMBIE_PERK_JUGGERNAUT_EXP" );
	}
}

vending_think()
{
	perk = self.script_noteworthy;
	if ( !isDefined( perk ) || perk == "" )
	{
		return;
	}
	self setCursorHint( "HINT_NOICON" );
	self setHintString( &"ZOMBIE_NEED_POWER" );
	self useTriggerRequireLookAt();
	level waittill( perk + "_power_on" );
	label = perk_label( perk );
	self set_perk_hint( perk, undefined );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !player useButtonPressed() )
		{
			continue;
		}
		if ( player_has_perk( player, perk ) )
		{
			continue;
		}
		if ( isDefined( player.is_drinking ) && player.is_drinking )
		{
			wait( 0.2 );
			continue;
		}
		cost = perk_cost_batteries( player );
		energy = cost * zm_battery_unit();
		if ( !player maps\mp\gametypes\_zm_score::spend_energy( energy ) )
		{
			player iprintlnbold( "Not enough battery energy (" + cost + " batteries)" );
			wait( 0.4 );
			continue;
		}
		player thread drink_and_give_perk( perk );
		wait( 0.5 );
	}
}

perk_bottle_weapon( perk )
{
	if ( perk == "specialty_armorvest" )
	{
		return "zombie_perk_bottle_jugg";
	}
	if ( perk == "specialty_fastreload" )
	{
		return "zombie_perk_bottle_sleight";
	}
	if ( perk == "specialty_rof" )
	{
		return "zombie_perk_bottle_doubletap";
	}
	if ( perk == "specialty_quickrevive" )
	{
		return "zombie_perk_bottle_revive";
	}
	return undefined;
}

drink_and_give_perk( perk )
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	if ( isDefined( self.is_drinking ) && self.is_drinking )
	{
		return;
	}
	self.is_drinking = true;
	bottle = perk_bottle_weapon( perk );
	if ( isDefined( bottle ) && codol_isWeaponMounted( bottle ) )
	{
		prev = self getCurrentWeapon();
		self disableOffhandWeapons();
		self giveWeapon( bottle );
		self switchToWeapon( bottle );
		wait( 2.0 );
		if ( isDefined( self ) && isAlive( self ) )
		{
			self takeWeapon( bottle );
			if ( isDefined( prev ) && prev != "" && self hasWeapon( prev ) )
			{
				self switchToWeapon( prev );
			}
			self enableOffhandWeapons();
		}
	}
	self.is_drinking = false;
	if ( isDefined( self ) && isAlive( self ) && !( isDefined( self.laststand ) && self.laststand ) )
	{
		give_perk_to_player( self, perk );
	}
}

// ------------------------------------------------------------------ PACK-A-PUNCH

init_upgrade()
{
	upgraders = getEntArray( "zombie_vending_upgrade", "targetname" );
	for ( i = 0; i < upgraders.size; i++ )
	{
		upgraders[ i ] setCursorHint( "HINT_NOICON" );
		upgraders[ i ] setHintString( &"ZOMBIE_NEED_POWER" );
		upgraders[ i ] useTriggerRequireLookAt();
		upgraders[ i ] thread upgrade_think();
	}
	zm_log( upgraders.size + " pack-a-punch" );
}

upgrade_think()
{
	level waittill( "Pack_A_Punch_on" );
	machine = "Pack-a-Punch";
	self setHintString( &"ZOMBIE_PERK_PACKAPUNCH", 2, &"ZOMBIE_PERK_PACKAPUNCH_EXP" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !player useButtonPressed() )
		{
			continue;
		}
		if ( getDvar( "mapname" ) == "zm_factory_sh" && !level.zm_factory_all_linked )
		{
			player iprintlnbold( &"ZOMBIE_INACTIVE_TPAD" );
			wait( 0.4 );
			continue;
		}
		current = player getCurrentWeapon();
		if ( !isDefined( current ) || maps\mp\gametypes\_zm_weapons::is_upgraded_weapon( current ) )
		{
			player iprintlnbold( &"ZOMBIE_UPGRADE_MAX" );
			wait( 0.4 );
			continue;
		}
		upgrade = maps\mp\gametypes\_zm_weapons::get_upgrade_name( current );
		if ( !isDefined( upgrade ) )
		{
			player iprintlnbold( &"ZOMBIE_CANT_UPGRADE_WEAPON" );
			wait( 0.4 );
			continue;
		}
		cost = 2 * zm_battery_unit();
		if ( !player maps\mp\gametypes\_zm_score::spend_energy( cost ) )
		{
			player iprintlnbold( "Not enough battery energy (need 2 batteries)" );
			wait( 0.4 );
			continue;
		}
		player takeWeapon( current );
		player giveWeapon( upgrade );
		player giveMaxAmmo( upgrade );
		player thread pap_knuckle_crack_then_equip( upgrade );
		wait( 0.5 );
	}
}

pap_knuckle_crack_then_equip( upgrade )
{
	self endon( "disconnect" );
	self endon( "player_downed" );
	level endon( "game_ended" );
	if ( codol_isWeaponMounted( "zombie_knuckle_crack" ) )
	{
		self disableOffhandWeapons();
		self giveWeapon( "zombie_knuckle_crack" );
		self switchToWeapon( "zombie_knuckle_crack" );
		wait( 1.2 );
		if ( isDefined( self ) && isAlive( self ) )
		{
			self takeWeapon( "zombie_knuckle_crack" );
			self enableOffhandWeapons();
		}
	}
	if ( isDefined( self ) && isAlive( self ) && self hasWeapon( upgrade ) )
	{
		self switchToWeapon( upgrade );
	}
}

// ------------------------------------------------------------------ MYSTERY BOX

chest_find_clip( baseOrigin )
{
	if ( !isDefined( baseOrigin ) )
	{
		return undefined;
	}
	for ( i = 0; i < 8; i++ )
	{
		clip = getEnt( "magic_box_clip_" + i, "targetname" );
		if ( isDefined( clip ) && distanceSquared( clip.origin, baseOrigin ) < 4096 )
		{
			return clip;
		}
	}
	return undefined;
}

chest_link_parts( chest, trig )
{
	if ( !isDefined( trig.target ) || trig.target == "" )
	{
		return;
	}
	lid = getEnt( trig.target, "targetname" );
	if ( !isDefined( lid ) )
	{
		return;
	}
	chest.lid = lid;
	if ( isDefined( lid.angles ) )
	{
		chest.lid_closed_angles = lid.angles;
	}
	if ( !isDefined( lid.target ) || lid.target == "" )
	{
		return;
	}
	wspawn = getEnt( lid.target, "targetname" );
	if ( !isDefined( wspawn ) )
	{
		return;
	}
	chest.weapon_origin = wspawn.origin;
	if ( isDefined( wspawn.angles ) )
	{
		chest.weapon_angles = wspawn.angles;
	}
	if ( isDefined( wspawn.target ) && wspawn.target != "" )
	{
		chest.base = getEnt( wspawn.target, "targetname" );
	}
}

chest_build( trig )
{
	chest = spawnStruct();
	chest.trig = trig;
	chest.orig_origin = trig.origin;
	chest.name = "chest";
	if ( isDefined( trig.script_noteworthy ) && trig.script_noteworthy != "" )
	{
		chest.name = trig.script_noteworthy;
	}
	chest.lid = undefined;
	chest.lid_closed_angles = ( 0, 0, 0 );
	chest.weapon_origin = trig.origin;
	chest.weapon_angles = ( 0, 0, 0 );
	chest.base = undefined;
	chest.clip = undefined;
	chest.rubble = getEntArray( chest.name + "_rubble", "script_noteworthy" );
	chest.use_count = 0;

	chest_link_parts( chest, trig );
	if ( isDefined( chest.base ) )
	{
		chest.clip = chest_find_clip( chest.base.origin );
	}
	else if ( isDefined( chest.lid ) )
	{
		chest.clip = chest_find_clip( chest.lid.origin );
	}
	trig setCursorHint( "HINT_NOICON" );
	trig.zm_trigger_disabled = false;
	return chest;
}

chest_set_active( chest, active )
{
	if ( !isDefined( chest ) )
	{
		return;
	}
	if ( active )
	{
		if ( isDefined( chest.lid ) )
		{
			chest.lid.angles = chest.lid_closed_angles;
			chest.lid show();
		}
		if ( isDefined( chest.base ) )
		{
			chest.base show();
		}
		if ( isDefined( chest.clip ) )
		{
			chest.clip solid();
		}
		if ( isDefined( chest.rubble ) )
		{
			for ( r = 0; r < chest.rubble.size; r++ )
			{
				chest.rubble[ r ] hide();
			}
		}
		chest.trig.origin = chest.orig_origin;
		chest.trig.zm_trigger_disabled = false;
		chest.trig setHintString( &"ZOMBIE_RANDOM_WEAPON_950", "[{+activate}]" );
	}
	else
	{
		if ( isDefined( chest.lid ) )
		{
			chest.lid hide();
		}
		if ( isDefined( chest.base ) )
		{
			chest.base hide();
		}
		if ( isDefined( chest.clip ) )
		{
			chest.clip notSolid();
		}
		if ( isDefined( chest.rubble ) )
		{
			for ( r = 0; r < chest.rubble.size; r++ )
			{
				chest.rubble[ r ] show();
			}
		}
		chest.trig setHintString( "" );
		zm_disable_trigger( chest.trig );
	}
}

chest_shuffle( list )
{
	if ( !isDefined( list ) || list.size < 2 )
	{
		return list;
	}
	for ( i = list.size - 1; i > 0; i-- )
	{
		j = randomInt( i + 1 );
		tmp = list[ i ];
		list[ i ] = list[ j ];
		list[ j ] = tmp;
	}
	return list;
}

chest_pick_initial()
{
	if ( level.zm_chests.size < 1 )
	{
		return undefined;
	}
	level.zm_chest_index = 0;
	return level.zm_chests[ 0 ];
}

init_chests()
{
	level.zm_chests = [];
	level.zm_box_busy = false;
	level.zm_chest_moves = 0;
	level.zm_chest_index = 0;
	trigs = getEntArray( "treasure_chest_use", "targetname" );
	if ( trigs.size < 1 )
	{
		zm_log( "no mystery box triggers" );
		return;
	}
	for ( i = 0; i < trigs.size; i++ )
	{
		chest = chest_build( trigs[ i ] );
		level.zm_chests[ level.zm_chests.size ] = chest;
	}
	if ( level.zm_chests.size > 1 )
	{
		level.zm_chests = chest_shuffle( level.zm_chests );
	}
	active = chest_pick_initial();
	level.zm_active_chest = active;
	for ( i = 0; i < level.zm_chests.size; i++ )
	{
		chest = level.zm_chests[ i ];
		chest_set_active( chest, chest == active );
		chest.trig thread chest_think( chest );
	}
	activeName = "unknown";
	if ( isDefined( active ) && isDefined( active.name ) )
	{
		activeName = active.name;
	}
	zm_log( "mystery boxes: " + level.zm_chests.size + " (active " + activeName + ")" );
}

chest_should_move( chest )
{
	if ( level.zm_chests.size < 2 )
	{
		return false;
	}
	uses = chest.use_count;
	if ( uses < 4 )
	{
		return false;
	}
	if ( uses < 8 )
	{
		return randomInt( 100 ) < 15;
	}
	if ( !isDefined( level.zm_chest_moves ) || level.zm_chest_moves == 0 )
	{
		return true;
	}
	if ( uses < 13 )
	{
		return randomInt( 100 ) < 30;
	}
	return randomInt( 100 ) < 50;
}

chest_relocate( oldChest )
{
	if ( level.zm_chests.size < 2 )
	{
		return;
	}
	level.zm_chest_index = level.zm_chest_index + 1;
	if ( level.zm_chest_index >= level.zm_chests.size )
	{
		level.zm_chests = chest_shuffle( level.zm_chests );
		level.zm_chest_index = 0;
		if ( level.zm_chests[ 0 ] == oldChest )
		{
			level.zm_chest_index = 1;
		}
	}
	next = level.zm_chests[ level.zm_chest_index ];
	if ( next == oldChest )
	{
		return;
	}
	level.zm_chest_moves = level.zm_chest_moves + 1;
	oldChest.use_count = 0;
	maps\mp\gametypes\_zm_audio::zm_play_fx( "powerup_wave", oldChest.weapon_origin + ( 0, 0, 20 ) );
	chest_set_active( oldChest, false );
	level.zm_active_chest = next;
	chest_set_active( next, true );
	maps\mp\gametypes\_zm_audio::zm_play_fx( "powerup_wave", next.weapon_origin + ( 0, 0, 20 ) );
	zm_log( "mystery box moved to " + next.name + " (move " + level.zm_chest_moves + ")" );
}

chest_weapon_display_model( name )
{
	if ( !isDefined( name ) || name == "" || name == "full_ammo" )
	{
		return undefined;
	}
	mdl = getWeaponModel( name );
	if ( isDefined( mdl ) && mdl != "" && codol_isModelMounted( mdl ) )
	{
		return mdl;
	}
	return undefined;
}

chest_cycle_visual( chest, duration )
{
	modelEnt = spawn( "script_model", chest.weapon_origin + ( 0, 0, 14 ) );
	modelEnt.angles = chest.weapon_angles;
	modelEnt moveTo( chest.weapon_origin + ( 0, 0, 42 ), duration, 0.2, 0.5 );
	elapsed = 0.0;
	step = 0.1;
	while ( elapsed < duration )
	{
		cand = maps\mp\gametypes\_zm_weapons::box_random_reward();
		mdl = chest_weapon_display_model( cand );
		if ( isDefined( mdl ) )
		{
			modelEnt setModel( mdl );
		}
		wait( step );
		elapsed = elapsed + step;
		if ( elapsed > duration * 0.6 )
		{
			step = 0.25;
		}
		else if ( elapsed > duration * 0.35 )
		{
			step = 0.15;
		}
	}
	return modelEnt;
}

chest_wait_pickup( chest, owner, modelEnt, reward )
{
	if ( reward == "full_ammo" )
	{
		self setHintString( &"ZOMBIE_CHEST_MAXAMMO" );
	}
	else
	{
		label = reward;
		rec = maps\mp\gametypes\_zm_weapons::weapon_record( reward );
		if ( isDefined( rec ) && isDefined( rec.hint ) && rec.hint != "" )
		{
			label = rec.hint;
		}
		self setHintString( &"ZOMBIE_TRADE_WEAPON", label );
	}
	deadline = getTime() + 10000;
	lowered = false;
	while ( getTime() < deadline && isDefined( owner ) && isPlayer( owner ) && zm_player_valid( owner ) )
	{
		if ( !lowered && deadline - getTime() <= 3500 && isDefined( modelEnt ) )
		{
			lowered = true;
			modelEnt moveTo( chest.weapon_origin + ( 0, 0, 14 ), 3.5, 0.3, 0.3 );
		}
		if ( owner useButtonPressed() && distanceSquared( owner.origin, chest.orig_origin ) <= 7225 )
		{
			maps\mp\gametypes\_zm_weapons::give_box_reward( owner, reward );
			return;
		}
		wait( 0.05 );
	}
}

chest_close_lid( chest, modelEnt )
{
	if ( isDefined( modelEnt ) )
	{
		modelEnt delete();
	}
	if ( isDefined( chest.lid ) )
	{
		chest.lid rotateTo( chest.lid_closed_angles, 0.5, 0.1, 0.1 );
	}
	wait( 0.6 );
}

chest_run_roll( chest, player )
{
	level.zm_box_busy = true;
	chest.use_count = chest.use_count + 1;
	self setHintString( "" );
	if ( isDefined( chest.lid ) )
	{
		chest.lid rotateTo( chest.lid_closed_angles + ( 0, 0, -90 ), 0.65, 0.15, 0.15 );
	}
	maps\mp\gametypes\_zm_audio::zm_play_fx( "box_glow", chest.weapon_origin + ( 0, 0, 16 ) );
	modelEnt = chest_cycle_visual( chest, 3.0 );
	if ( chest_should_move( chest ) )
	{
		if ( isDefined( modelEnt ) && codol_isModelMounted( "zombie_teddybear" ) )
		{
			modelEnt setModel( "zombie_teddybear" );
		}
		player maps\mp\gametypes\_zm_score::add_energy( zm_battery_unit() );
		player iprintlnbold( "Mystery Box relocating..." );
		wait( 1.5 );
		chest_close_lid( chest, modelEnt );
		chest_relocate( chest );
		level.zm_box_busy = false;
		return;
	}
	reward = maps\mp\gametypes\_zm_weapons::box_random_reward();
	finalModel = chest_weapon_display_model( reward );
	if ( isDefined( finalModel ) && isDefined( modelEnt ) )
	{
		modelEnt setModel( finalModel );
	}
	wait( 0.25 );
	self chest_wait_pickup( chest, player, modelEnt, reward );
	self setHintString( "" );
	chest_close_lid( chest, modelEnt );
	if ( chest == level.zm_active_chest )
	{
		self setHintString( &"ZOMBIE_RANDOM_WEAPON_950", "[{+activate}]" );
	}
	level.zm_box_busy = false;
}

chest_think( chest )
{
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( chest != level.zm_active_chest || ( isDefined( level.zm_box_busy ) && level.zm_box_busy ) )
		{
			continue;
		}
		if ( !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !self player_activated_trigger( player ) )
		{
			continue;
		}
		if ( !player maps\mp\gametypes\_zm_score::spend_energy( zm_battery_unit() ) )
		{
			player iprintlnbold( &"ZOMBIE_BOX_SHORT" );
			wait( 0.4 );
			continue;
		}
		self chest_run_roll( chest, player );
	}
}

// ------------------------------------------------------------------ WALL BUYS

init_wallbuys()
{
	wall = getEntArray( "weapon_upgrade", "targetname" );
	if ( wall.size < 1 )
	{
		return;
	}
	count = 0;
	for ( i = 0; i < wall.size; i++ )
	{
		trig = wall[ i ];
		if ( !isDefined( trig.zombie_weapon_upgrade ) )
		{
			continue;
		}
		name = maps\mp\gametypes\_zm_weapons::zm319_weapon( trig.zombie_weapon_upgrade );
		if ( !maps\mp\gametypes\_zm_weapons::is_weapon_included( name ) )
		{
			zm_log( "wall buy names unknown weapon " + name );
			continue;
		}
		trig.zombie_weapon_upgrade = name;
		trig setCursorHint( "HINT_NOICON" );
		trig setHintString( maps\mp\gametypes\_zm_weapons::weapon_record( name ).hint + " - " + maps\mp\gametypes\_zm_weapons::get_weapon_cost( name ) );
		if ( isDefined( trig.classname ) && trig.classname == "trigger_use" )
		{
			trig useTriggerRequireLookAt();
		}
		trig thread wallbuy_think();
		count = count + 1;
	}
	zm_log( count + " wall buys" );
}

wallbuy_think()
{
	name = self.zombie_weapon_upgrade;
	cost = maps\mp\gametypes\_zm_weapons::get_weapon_cost( name );
	ammoCost = maps\mp\gametypes\_zm_weapons::get_ammo_cost( name );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !player useButtonPressed() )
		{
			continue;
		}
		if ( !player hasWeapon( name ) )
		{
			if ( !player maps\mp\gametypes\_zm_score::spend_points( cost ) )
			{
				player iprintlnbold( &"ZHUNT_PURCHASE_INSUFFICIENT" );
				wait( 0.4 );
				continue;
			}
			player giveWeapon( name );
			player giveMaxAmmo( name );
			player iprintlnbold( "Bought " + name );
			wait( 0.4 );
			continue;
		}
		// Refill ammo for an owned wall weapon.
		fraction = player getFractionMaxAmmo( name );
		if ( fraction >= 1.0 )
		{
			player iprintlnbold( &"ZOMBIE_CRATE_AMMO_FULL" );
			wait( 0.4 );
			continue;
		}
		if ( !player maps\mp\gametypes\_zm_score::spend_points( ammoCost ) )
		{
			player iprintlnbold( &"ZHUNT_PURCHASE_INSUFFICIENT" );
			wait( 0.4 );
			continue;
		}
		player giveMaxAmmo( name );
		player iprintlnbold( &"ZHUNT_AMMO_REFILL" );
		wait( 0.4 );
	}
}

// ------------------------------------------------------------------ AMMO BOXES

init_ammo_boxes()
{
	level.zm_ammo_boxes = [];
	trigs = getEntArray( "trigger_use", "classname" );
	for ( i = 0; i < trigs.size; i++ )
	{
		if ( isDefined( trigs[ i ].script_noteworthy ) && trigs[ i ].script_noteworthy == "ammobox_trigger" )
		{
			level.zm_ammo_boxes[ level.zm_ammo_boxes.size ] = trigs[ i ];
		}
	}
	for ( i = 0; i < level.zm_ammo_boxes.size; i++ )
	{
		box = level.zm_ammo_boxes[ i ];
		box setCursorHint( "HINT_NOICON" );
		box setHintString( &"ZOMBIE_CRATE_AMMO_REFILL", "[{+activate}]" );
		if ( isDefined( box.classname ) && box.classname == "trigger_use" )
		{
			box useTriggerRequireLookAt();
		}
		box thread ammo_box_think();
	}
	zm_log( "ammo boxes ready " + level.zm_ammo_boxes.size );
}

ammo_box_think()
{
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !player useButtonPressed() )
		{
			continue;
		}
		if ( !zm_player_needs_ammo( player ) )
		{
			player iprintlnbold( &"ZOMBIE_CRATE_AMMO_FULL" );
			wait( 0.4 );
			continue;
		}
		if ( !player maps\mp\gametypes\_zm_score::spend_energy( zm_battery_unit() ) )
		{
			player iprintlnbold( &"ZOMBIE_CRATE_AMMO_SHORT" );
			wait( 0.4 );
			continue;
		}
		maps\mp\gametypes\_zm_weapons::refill_player_ammo( player );
		wait( 0.5 );
	}
}

zm_player_needs_ammo( player )
{
	weapons = player getWeaponsListAll();
	if ( !isDefined( weapons ) )
	{
		return false;
	}
	for ( i = 0; i < weapons.size; i++ )
	{
		w = weapons[ i ];
		if ( isDefined( w ) && w != "none" && player getFractionMaxAmmo( w ) < 1.0 )
		{
			return true;
		}
	}
	return false;
}

// ------------------------------------------------------------------ MAP TRAPS

init_traps()
{
	traps = getEntArray( "zombie_trap", "targetname" );
	count = 0;
	for ( i = 0; i < traps.size; i++ )
	{
		trap = traps[ i ];
		if ( !isDefined( trap.script_noteworthy ) || trap.script_noteworthy != "electric" )
		{
			continue;
		}
		if ( !isDefined( trap.target ) || trap.target == "" )
		{
			continue;
		}
		switches = getEntArray( trap.target, "targetname" );
		for ( j = 0; j < switches.size; j++ )
		{
			if ( isDefined( switches[ j ].classname ) && switches[ j ].classname == "trigger_use" )
			{
				switches[ j ] setCursorHint( "HINT_NOICON" );
				switches[ j ] setHintString( &"ZOMBIE_BUTTON_BUY_TRAP" );
				switches[ j ] useTriggerRequireLookAt();
				switches[ j ] thread map_trap_think( trap );
				count = count + 1;
			}
		}
	}
	level.zm_traps = count;
	zm_log( count + " map traps" );
}

map_trap_think( trap )
{
	cooldown = 0;
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !player useButtonPressed() )
		{
			continue;
		}
		if ( cooldown > 0 && getTime() < cooldown )
		{
			player iprintlnbold( &"ZOMBIE_TRAP_COOLDOWN" );
			wait( 0.4 );
			continue;
		}
		if ( !player maps\mp\gametypes\_zm_score::spend_energy( zm_battery_unit() ) )
		{
			player iprintlnbold( &"ZOMBIE_TRAP_SHORT" );
			wait( 0.4 );
			continue;
		}
		player iprintlnbold( &"ZOMBIE_TRAP_ACTIVE" );
		map_trap_run_cycle( trap );
		cooldown = getTime() + 30000;
	}
}

map_trap_run_cycle( trap )
{
	fxPoints = map_trap_fx_points( trap );
	cycleEnd = getTime() + 20000;
	nextFx = 0;
	while ( getTime() < cycleEnd )
	{
		now = getTime();
		if ( now >= nextFx )
		{
			map_trap_emit_fx( fxPoints );
			nextFx = now + 450;
		}
		map_trap_damage_zombies( trap );
		wait( 0.2 );
	}
}

map_trap_fx_points( trap )
{
	pts = [];
	if ( isDefined( trap.script_string ) && trap.script_string != "" )
	{
		st = common_scripts\utility::getstruct( trap.script_string + "_trap_fx", "targetname" );
		if ( isDefined( st ) )
		{
			pts[ pts.size ] = st.origin;
		}
		if ( trap.script_string == "an" )
		{
			pts = map_trap_append_struct( pts, "trap_wire_sparks_north" );
			pts = map_trap_append_struct( pts, "zapper_fx_north" );
		}
		else if ( trap.script_string == "as" )
		{
			pts = map_trap_append_struct( pts, "trap_wire_sparks_south" );
			pts = map_trap_append_struct( pts, "zapper_fx_south" );
		}
	}
	if ( isDefined( trap.target ) && trap.target != "" )
	{
		ents = common_scripts\utility::getstructarray( trap.target, "targetname" );
		for ( i = 0; i < ents.size; i++ )
		{
			pts[ pts.size ] = ents[ i ].origin;
		}
	}
	if ( pts.size < 1 )
	{
		pts[ 0 ] = trap.origin;
	}
	return pts;
}

map_trap_append_struct( pts, name )
{
	st = common_scripts\utility::getstruct( name, "targetname" );
	if ( isDefined( st ) )
	{
		pts[ pts.size ] = st.origin;
	}
	return pts;
}

map_trap_emit_fx( pts )
{
	for ( i = 0; i < pts.size; i++ )
	{
		maps\mp\gametypes\_zm_audio::zm_play_fx( "elec_trap", pts[ i ] );
		maps\mp\gametypes\_zm_audio::zm_play_fx( "elec_spark", pts[ i ] + ( 0, 0, 24 ) );
		if ( i == 0 )
		{
			maps\mp\gametypes\_zm_audio::zm_play_fx( "elec_bolt", pts[ i ] );
		}
	}
}

map_trap_damage_zombies( trap )
{
	players = zm_get_valid_players();
	for ( p = 0; p < players.size; p++ )
	{
		if ( players[ p ] isTouching( trap ) )
		{
			players[ p ] shellShock( "electrocution", 0.5 );
		}
	}
	zombies = level.zm_zombies;
	if ( !isDefined( zombies ) )
	{
		return;
	}
	for ( i = 0; i < zombies.size; i++ )
	{
		z = zombies[ i ];
		if ( isDefined( z ) && isAlive( z ) && z isTouching( trap ) )
		{
			z.zm_death_kind = "tesla";
			maps\mp\gametypes\_zm_audio::zm_play_fx( "tesla_death", z.origin + ( 0, 0, 36 ) );
			z.zm_trap_kill = true;
			z doDamage( 4000, z.origin, undefined, undefined, 0, "MOD_UNKNOWN", 0, "trap_shock_zm" );
		}
	}
}

// ------------------------------------------------------------------ FACTORY PADS

init_factory_teleporter()
{
	if ( getDvar( "mapname" ) != "zm_factory_sh" )
	{
		return;
	}
	level.zm_factory_pads = [];
	for ( i = 0; i < 3; i++ )
	{
		pad = getEnt( "trigger_teleport_pad_" + i, "targetname" );
		if ( isDefined( pad ) )
		{
			pad.zm_linked = false;
			pad setCursorHint( "HINT_NOICON" );
			pad setHintString( &"ZOMBIE_POWER_UP_TPAD", "[{+activate}]" );
			pad useTriggerRequireLookAt();
			pad thread factory_pad_think( i );
			level.zm_factory_pads[ level.zm_factory_pads.size ] = pad;
		}
	}
	core = getEnt( "trigger_teleport_core", "targetname" );
	if ( isDefined( core ) )
	{
		core setCursorHint( "HINT_NOICON" );
		core setHintString( &"ZOMBIE_NEED_POWER" );
		core useTriggerRequireLookAt();
		core thread factory_core_think();
	}
}

factory_pad_think( index )
{
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !player useButtonPressed() )
		{
			continue;
		}
		if ( self.zm_linked )
		{
			continue;
		}
		self.zm_linked = true;
		self setHintString( &"ZOMBIE_TELEPORT_TO_CORE", 1 );
		linked = 0;
		for ( i = 0; i < level.zm_factory_pads.size; i++ )
		{
			if ( level.zm_factory_pads[ i ].zm_linked )
			{
				linked = linked + 1;
			}
		}
		if ( linked >= 3 )
		{
			level.zm_factory_all_linked = true;
			level notify( "factory_all_linked" );
			zm_log( "factory all linked" );
		}
	}
}

factory_core_think()
{
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !player useButtonPressed() )
		{
			continue;
		}
		if ( !level.zm_factory_all_linked )
		{
			player iprintlnbold( &"ZOMBIE_NEED_POWER" );
			wait( 0.4 );
			continue;
		}
		if ( !player maps\mp\gametypes\_zm_score::spend_energy( zm_battery_unit() ) )
		{
			player iprintlnbold( "Not enough battery energy (need 1 battery)" );
			wait( 0.4 );
			continue;
		}
		chosen = pick_factory_teleport_dest( player );
		if ( !isDefined( chosen ) )
		{
			player iprintlnbold( "No teleport destination available" );
			wait( 0.4 );
			continue;
		}
		dest = zm_safe_ground( chosen.origin + ( 0, 0, 24 ) );
		player forceTeleport( dest, ( 0, randomInt( 360 ), 0 ) );
		wait( 1.0 );
	}
}

pick_factory_teleport_dest( player )
{
	locs = common_scripts\utility::getstructarray( "teleport_location", "targetname" );
	if ( !isDefined( locs ) || locs.size < 1 )
	{
		return undefined;
	}
	for ( tries = 0; tries < 8; tries++ )
	{
		cand = locs[ randomInt( locs.size ) ];
		if ( isDefined( cand ) && distanceSquared( cand.origin, player.origin ) > 40000 )
		{
			return cand;
		}
	}
	return locs[ randomInt( locs.size ) ];
}

// ------------------------------------------------------------------ INTEL

zm_disable_trigger( ent )
{
	if ( !isDefined( ent ) )
	{
		return;
	}
	if ( isDefined( ent.zm_trigger_disabled ) && ent.zm_trigger_disabled )
	{
		return;
	}
	ent.zm_trigger_disabled = true;
	ent.origin = ent.origin - ( 0, 0, 10000 );
}

intel_prepare_item( item, difficulty )
{
	models = getEntArray( item.target, "targetname" );
	item.zm_intel_models = models;
	if ( isDefined( item.script_difficulty ) && item.script_difficulty != difficulty )
	{
		for ( j = 0; j < models.size; j++ )
		{
			models[ j ] hide();
		}
		zm_disable_trigger( item );
		return false;
	}
	item.zm_intel_row = int( item.script_index );
	item.zm_intel_collected = false;
	item.zm_intel_icon = tableLookupByRow( "mp/coCollectibles.csv", item.zm_intel_row, 2 );
	if ( isDefined( item.zm_intel_icon ) && item.zm_intel_icon != "" )
	{
		precacheShader( item.zm_intel_icon );
	}
	for ( j = 0; j < models.size; j++ )
	{
		models[ j ] show();
	}
	item setCursorHint( "HINT_NOICON" );
	item setHintString( &"SCRIPT_INTELLIGENCE_PICKUP" );
	item useTriggerRequireLookAt();
	return true;
}

intel_sort_items()
{
	for ( i = 0; i < level.zm_intel_items.size; i++ )
	{
		for ( j = i + 1; j < level.zm_intel_items.size; j++ )
		{
			if ( level.zm_intel_items[ j ].zm_intel_row < level.zm_intel_items[ i ].zm_intel_row )
			{
				swap = level.zm_intel_items[ i ];
				level.zm_intel_items[ i ] = level.zm_intel_items[ j ];
				level.zm_intel_items[ j ] = swap;
			}
		}
	}
}

intel_add_objectives()
{
	if ( level.zm_intel_items.size != 4 )
	{
		zm_log( "expected four authored intel entries, got " + level.zm_intel_items.size );
		return;
	}
	for ( i = 0; i < level.zm_intel_items.size; i++ )
	{
		item = level.zm_intel_items[ i ];
		item.zm_intel_slot = i;
		objective_add( i, "invisible", item.origin );
		if ( isDefined( item.zm_intel_icon ) && item.zm_intel_icon != "" )
		{
			objective_icon( i, item.zm_intel_icon );
		}
		codol_setObjectiveInfo( i, i + 1, item.zm_intel_row );
		item thread intel_think();
	}
}

init_intel()
{
	level.zm_intel_items = [];
	level.zm_intel_collected = 0;
	precacheString( &"SCRIPT_INTELLIGENCE_PICKUP" );
	list = getEntArray( "intel_collectible", "targetname" );
	difficulty = "easy";
	if ( level.zm_difficulty == 1 )
	{
		difficulty = "medium";
	}
	else if ( level.zm_difficulty >= 2 )
	{
		difficulty = "hard";
	}
	for ( i = 0; i < list.size; i++ )
	{
		if ( intel_prepare_item( list[ i ], difficulty ) )
		{
			level.zm_intel_items[ level.zm_intel_items.size ] = list[ i ];
		}
	}
	intel_sort_items();
	intel_add_objectives();
	level thread intel_connect_watch();
	zm_log( level.zm_intel_items.size + " intel items" );
}

intel_connect_watch()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		if ( isDefined( player ) && isPlayer( player ) && !( isDefined( player.isbot ) && player.isbot ) )
		{
			player intel_init_player();
			player thread intel_refresh_after_spawn();
		}
	}
}

intel_refresh_after_spawn()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	self waittill( "zm_spawned" );
	wait( 0.5 );
	self setClientDvar( "max_intel", 4 );
	if ( !isDefined( level.zm_intel_items ) || level.zm_intel_items.size != 4 )
	{
		return;
	}
	for ( i = 0; i < level.zm_intel_items.size; i++ )
	{
		item = level.zm_intel_items[ i ];
		codol_setObjectiveInfo( i, i + 1, item.zm_intel_row );
	}
}

intel_init_player()
{
	self setClientDvar( "max_intel", 4 );
	self.zm_intel_count = 0;
	for ( i = 0; i < level.zm_intel_items.size; i++ )
	{
		item = level.zm_intel_items[ i ];
		found = self getPlayerData( "collectibles", item.zm_intel_row );
		if ( isDefined( item.zm_intel_collected ) && item.zm_intel_collected && !found )
		{
			self setPlayerData( "collectibles", item.zm_intel_row, 1 );
			found = true;
		}
		if ( found )
		{
			self.zm_intel_count = self.zm_intel_count + 1;
			if ( isDefined( item.zm_intel_slot ) )
			{
				objective_state( item.zm_intel_slot, "active" );
			}
		}
	}
}

intel_think()
{
	self.zm_intel_collected = false;
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( self.zm_intel_collected || !isDefined( player ) || !isPlayer( player ) || !zm_player_valid( player ) )
		{
			continue;
		}
		if ( !player useButtonPressed() || ( isDefined( player.is_drinking ) && player.is_drinking ) )
		{
			continue;
		}
		if ( player getPlayerData( "collectibles", self.zm_intel_row ) )
		{
			continue;
		}
		self.zm_intel_collected = true;
		if ( isDefined( self.zm_intel_slot ) )
		{
			objective_state( self.zm_intel_slot, "active" );
		}
		self setHintString( "" );
		zm_disable_trigger( self );
		for ( j = 0; j < self.zm_intel_models.size; j++ )
		{
			self.zm_intel_models[ j ] hide();
		}
		players = zm_get_players();
		for ( i = 0; i < players.size; i++ )
		{
			member = players[ i ];
			if ( isDefined( member.isbot ) && member.isbot )
			{
				continue;
			}
			member setPlayerData( "collectibles", self.zm_intel_row, 1 );
			if ( isDefined( member.zm_intel_count ) )
			{
				member.zm_intel_count = member.zm_intel_count + 1;
			}
			member notify( "zm_intel_found", self.zm_intel_row );
			if ( isDefined( member.zm_intel_count ) && member.zm_intel_count >= 1 && member.zm_intel_count <= 4 )
			{
				member thread maps\mp\gametypes\_zm_audio::priority_voice( "fx_zm_gen_intel_0" + member.zm_intel_count );
			}
		}
		level.zm_intel_collected = level.zm_intel_collected + 1;
		player maps\mp\gametypes\_zm_score::add_points( 100 );
		player maps\mp\gametypes\_zm_score::add_energy( 250 );
		return;
	}
}

// ------------------------------------------------------------------ POWERUPS

zm_powerup_model( kind )
{
	if ( kind == "full_ammo" )
	{
		return "zombie_ammocan";
	}
	if ( kind == "insta_kill" )
	{
		return "zombie_skull";
	}
	if ( kind == "double_points" )
	{
		return "zombie_x2_icon";
	}
	if ( kind == "nuke" )
	{
		return "zombie_bomb";
	}
	if ( kind == "carpenter" )
	{
		return "zombie_carpenter";
	}
	if ( kind == "free_perk" || kind == "blue_battery" )
	{
		return "zombie_pickup_perk_bottle";
	}
	return "zombie_ammocan";
}

powerup_spin_bob( baseOrigin )
{
	self endon( "death" );
	level endon( "game_ended" );
	phase = 0;
	for ( ;; )
	{
		self rotateYaw( 180, 1.4 );
		z = sin( phase ) * 6;
		self moveTo( baseOrigin + ( 0, 0, z ), 0.7 );
		phase = ( phase + 90 ) % 360;
		wait( 0.7 );
	}
}

powerup_glow_loop( fxKey, interval )
{
	self endon( "death" );
	level endon( "game_ended" );
	for ( ;; )
	{
		maps\mp\gametypes\_zm_audio::zm_play_fx( fxKey, self.origin );
		wait( interval );
	}
}

drop_blue_battery( origin )
{
	if ( isDefined( level.game_ended ) && level.game_ended )
	{
		return;
	}
	org = zm_safe_ground( origin + ( 0, 0, 12 ) ) + ( 0, 0, 32 );
	ent = spawn( "script_model", org );
	if ( codol_isModelMounted( "zombie_charge" ) )
	{
		ent setModel( "zombie_charge" );
	}
	else if ( codol_isModelMounted( "zombie_pickup_perk_bottle" ) )
	{
		ent setModel( "zombie_pickup_perk_bottle" );
	}
	else if ( codol_isModelMounted( "tag_origin" ) )
	{
		ent setModel( "tag_origin" );
	}
	ent.angles = ( 0, randomInt( 360 ), 0 );
	ent.zm_powerup_expire = getTime() + 25000;
	ent thread powerup_spin_bob( org );
	if ( isDefined( level.zm_fx ) && isDefined( level.zm_fx[ "blue_glow" ] ) )
	{
		fxEnt = spawnFx( level.zm_fx[ "blue_glow" ], org );
		triggerFx( fxEnt );
		ent.zm_fx_ent = fxEnt;
	}
	ent thread blue_battery_think();
	level notify( "powerup_dropped", ent, "blue_battery" );
}

blue_battery_think()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		if ( getTime() > self.zm_powerup_expire )
		{
			self powerup_cleanup_fx();
			self delete();
			return;
		}
		players = zm_get_valid_players();
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( distanceSquared( p.origin, self.origin ) < 2500 )
			{
				p maps\mp\gametypes\_zm_score::add_energy( zm_battery_unit() );
				maps\mp\gametypes\_zm_audio::zm_play_fx( "powerup_solo_grab", self.origin );
				p iprintlnbold( "+1 Battery!" );
				level notify( "powerup_grabbed", "blue_battery", p );
				self powerup_cleanup_fx();
				self delete();
				return;
			}
		}
		wait( 0.15 );
	}
}

maybe_drop_powerup( origin )
{
	if ( isDefined( level.game_ended ) && level.game_ended )
	{
		return;
	}
	if ( !isDefined( level.zm_powerup_drops_round ) )
	{
		level.zm_powerup_drops_round = 0;
	}
	if ( level.zm_powerup_drops_round >= 2 && level.zm_score_since_drop < level.zm_next_drop_threshold )
	{
		return;
	}
	chance = randomInt( 100 );
	if ( chance >= 3 && level.zm_score_since_drop < level.zm_next_drop_threshold )
	{
		return;
	}
	if ( level.zm_score_since_drop >= level.zm_next_drop_threshold )
	{
		level.zm_score_since_drop = 0;
	}
	level.zm_powerup_drops_round = level.zm_powerup_drops_round + 1;

	kinds = [];
	kinds[ 0 ] = "full_ammo";
	kinds[ 1 ] = "insta_kill";
	kinds[ 2 ] = "double_points";
	kinds[ 3 ] = "nuke";
	kinds[ 4 ] = "carpenter";
	kind = kinds[ randomInt( kinds.size ) ];

	org = zm_safe_ground( origin + ( 0, 0, 12 ) ) + ( 0, 0, 32 );
	powerup = spawn( "script_model", org );
	model = zm_powerup_model( kind );
	if ( codol_isModelMounted( model ) )
	{
		powerup setModel( model );
	}
	powerup.angles = ( 0, randomInt( 360 ), 0 );
	powerup.zm_powerup_kind = kind;
	powerup.zm_powerup_expire = getTime() + 25000;
	powerup thread powerup_spin_bob( org );
	if ( isDefined( level.zm_fx ) && isDefined( level.zm_fx[ "powerup_on" ] ) )
	{
		fxEnt = spawnFx( level.zm_fx[ "powerup_on" ], org );
		triggerFx( fxEnt );
		powerup.zm_fx_ent = fxEnt;
	}
	powerup thread powerup_think();
	level notify( "powerup_dropped", powerup, kind );
}

powerup_cleanup_fx()
{
	if ( isDefined( self.zm_fx_ent ) )
	{
		self.zm_fx_ent delete();
		self.zm_fx_ent = undefined;
	}
}

powerup_think()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		if ( getTime() > self.zm_powerup_expire )
		{
			self powerup_cleanup_fx();
			self delete();
			return;
		}
		players = zm_get_valid_players();
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( distanceSquared( p.origin, self.origin ) < 2500 )
			{
				kind = self.zm_powerup_kind;
				maps\mp\gametypes\_zm_audio::zm_play_fx( "powerup_grab", self.origin );
				level notify( "powerup_grabbed", kind, p );
				self powerup_cleanup_fx();
				self delete();
				level thread maps\mp\gametypes\_zm_world::apply_powerup( p, kind );
				return;
			}
		}
		wait( 0.15 );
	}
}

apply_powerup( player, kind )
{
	if ( !isDefined( player ) || !isPlayer( player ) )
	{
		return;
	}
	players = zm_get_valid_players();
	if ( players.size < 1 )
	{
		return;
	}
	if ( kind == "full_ammo" )
	{
		powerup_full_ammo( players );
		return;
	}
	if ( kind == "insta_kill" )
	{
		powerup_insta_kill( players );
		return;
	}
	if ( kind == "double_points" )
	{
		powerup_double_points( players );
		return;
	}
	if ( kind == "nuke" )
	{
		powerup_nuke( players );
		return;
	}
	if ( kind == "carpenter" )
	{
		powerup_carpenter( players );
	}
}

powerup_full_ammo( players )
{
	for ( i = 0; i < players.size; i++ )
	{
		maps\mp\gametypes\_zm_weapons::refill_player_ammo( players[ i ] );
		players[ i ] iprintlnbold( &"ZOMBIE_POWERUP_MAX_AMMO" );
	}
}

powerup_show_timed_icon( slotKey, shader, xOffset, duration )
{
	level notify( "zm_pwup_icon_" + slotKey );
	level endon( "zm_pwup_icon_" + slotKey );
	level endon( "game_ended" );
	if ( !isDefined( level.zm_pwup_icons ) )
	{
		level.zm_pwup_icons = [];
	}
	if ( isDefined( level.zm_pwup_icons[ slotKey ] ) )
	{
		level.zm_pwup_icons[ slotKey ] destroy();
	}
	hud = newHudElem();
	hud.alignX = "center";
	hud.alignY = "bottom";
	hud.horzAlign = "center";
	hud.vertAlign = "bottom";
	hud.x = xOffset;
	hud.y = -44;
	hud.archived = true;
	hud.foreground = true;
	hud.hidewheninmenu = true;
	hud.alpha = 1;
	hud setShader( shader, 32, 32 );
	level.zm_pwup_icons[ slotKey ] = hud;
	wait( duration - 5.0 );
	for ( b = 0; b < 10 && isDefined( hud ); b++ )
	{
		hud.alpha = 0.25;
		wait( 0.25 );
		if ( isDefined( hud ) )
		{
			hud.alpha = 1;
		}
		wait( 0.25 );
	}
	if ( isDefined( hud ) )
	{
		hud destroy();
	}
	level.zm_pwup_icons[ slotKey ] = undefined;
}

powerup_insta_kill( players )
{
	level notify( "zm_insta_kill_refresh" );
	level endon( "zm_insta_kill_refresh" );
	level.zm_insta_kill_active = true;
	level thread powerup_show_timed_icon( "instakill", "specialty_instakill_zombies", -24, 30.0 );
	for ( i = 0; i < players.size; i++ )
	{
		maps\mp\gametypes\_zm_audio::zm_play_fx( "instakill", players[ i ].origin + ( 0, 0, 32 ) );
		players[ i ] iprintlnbold( "Insta-Kill!" );
	}
	wait( 30.0 );
	level.zm_insta_kill_active = false;
}

powerup_double_points( players )
{
	level notify( "zm_double_points_refresh" );
	level endon( "zm_double_points_refresh" );
	level.zm_double_points_active = true;
	level thread powerup_show_timed_icon( "doublepoints", "specialty_doublepoints_zombies", 24, 30.0 );
	for ( i = 0; i < players.size; i++ )
	{
		maps\mp\gametypes\_zm_audio::zm_play_fx( "double_points", players[ i ].origin + ( 0, 0, 32 ) );
		players[ i ] iprintlnbold( "Double Points!" );
	}
	wait( 30.0 );
	level.zm_double_points_active = false;
}

powerup_nuke( players )
{
	for ( i = 0; i < players.size; i++ )
	{
		maps\mp\gametypes\_zm_audio::zm_play_fx( "powerup_wave", players[ i ].origin + ( 0, 0, 32 ) );
		players[ i ] maps\mp\gametypes\_zm_score::add_points( 400 );
		players[ i ] iprintlnbold( "Kaboom!" );
	}
	zombies = level.zm_zombies;
	if ( !isDefined( zombies ) )
	{
		return;
	}
	snap = maps\mp\gametypes\_zm_equipment::zm_copy_array( zombies );
	for ( i = 0; i < snap.size; i++ )
	{
		z = snap[ i ];
		if ( isDefined( z ) && isAlive( z ) )
		{
			z.zm_bookkeeping_death = true;
			z doDamage( z.health + 1000, z.origin );
		}
	}
}

powerup_carpenter( players )
{
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] maps\mp\gametypes\_zm_score::add_points( 200 );
		players[ i ] iprintlnbold( "Carpenter!" );
	}
	barriers = level.zm_barriers;
	if ( !isDefined( barriers ) )
	{
		return;
	}
	for ( i = 0; i < barriers.size; i++ )
	{
		b = barriers[ i ];
		while ( b.intact < b.chunks.size )
		{
			idx = b.intact;
			chunk = b.chunks[ idx ];
			b.intact = idx + 1;
			chunk show();
			chunk solid();
			chunk.zm_destroyed = false;
		}
		if ( isDefined( b.clip ) )
		{
			b.clip disconnectpaths();
		}
		b.paths_open = false;
	}
}
