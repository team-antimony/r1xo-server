// Clean-room ZM world interactions: doors, debris, power, perks, Pack-a-Punch,
// mystery box, wall buys, ammo boxes, traps, factory pads, intel, and powerups.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;
#include maps\mp\gametypes\_zm_weapons;
#include maps\mp\gametypes\_zm_barricades;

precache_world_assets()
{
	precacheShader( "damage_feedback" );
	precacheShader( "kill_feedback" );
	precacheShader( "damage_feedback_headshot" );
	precacheShader( "kill_feedback_headshot" );
	precacheShader( "zombie_powerswitch_icon" );
	precacheString( &"MP_PLUS" );
	precacheString( &"ZOMBIE_RANDOM_WEAPON_950" );
	level.zm_hitmarker_shader = "damage_feedback";
	level.zm_killmarker_shader = "kill_feedback";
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
		trigs[ i ] setHintString( "Turn on Power" );
		trigs[ i ] useTriggerRequireLookAt();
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
	zm_log( "power on" );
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
		d setHintString( "Open Door (Cost: 1 battery)" );
		d thread door_think();
	}
}

door_think()
{
	electric = isDefined( self.script_noteworthy ) && ( self.script_noteworthy == "electric_door" || self.script_noteworthy == "electric_buyable_door" );
	if ( electric )
	{
		self setHintString( "Requires Power" );
		zm_flag_wait( "power_on" );
	}
	if ( isDefined( self.script_noteworthy ) && self.script_noteworthy == "electric_door" )
	{
		door_activate();
		return;
	}
	self setHintString( "Open Door (Cost: 1 battery)" );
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
			player iprintlnbold( "Not enough battery energy" );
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
		d setHintString( "Clear Debris (Cost: 1 battery)" );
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
			player iprintlnbold( "Not enough battery energy" );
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
		player iprintlnbold( "Debris cleared" );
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
			all[ i ] delete();
		}
	}
	targets = getEntArray( targetName, "targetname" );
	for ( i = 0; i < targets.size; i++ )
	{
		debris_clear_one( targets[ i ] );
	}
}

debris_clear_one( t )
{
	if ( t.classname == "script_brushmodel" )
	{
		t connectpaths();
	}
	if ( isDefined( t.script_noteworthy ) && t.script_noteworthy == "clip" )
	{
		t delete();
		return;
	}
	if ( isDefined( t.script_linkTo ) && t.script_linkTo != "" )
	{
		ends = getEntArray( t.script_linkTo, "targetname" );
		if ( ends.size > 0 )
		{
			t moveTo( ends[ 0 ].origin, 1.0, 0.25, 0.25 );
			wait( 1.1 );
		}
	}
	t delete();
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

vending_think()
{
	perk = self.script_noteworthy;
	if ( !isDefined( perk ) || perk == "" )
	{
		return;
	}
	self setCursorHint( "HINT_NOICON" );
	self setHintString( "Requires Power" );
	self useTriggerRequireLookAt();
	level waittill( perk + "_power_on" );
	label = perk_label( perk );
	self setHintString( "Buy " + label + " (Cost: 2+ batteries)" );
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
		cost = perk_cost_batteries( player );
		energy = cost * zm_battery_unit();
		if ( !player maps\mp\gametypes\_zm_score::spend_energy( energy ) )
		{
			player iprintlnbold( "Not enough battery energy (" + cost + " batteries)" );
			wait( 0.4 );
			continue;
		}
		give_perk_to_player( player, perk );
		player iprintlnbold( label + " acquired" );
		wait( 0.5 );
	}
}

// ------------------------------------------------------------------ PACK-A-PUNCH

init_upgrade()
{
	upgraders = getEntArray( "zombie_vending_upgrade", "targetname" );
	for ( i = 0; i < upgraders.size; i++ )
	{
		upgraders[ i ] setCursorHint( "HINT_NOICON" );
		upgraders[ i ] setHintString( "Requires Power" );
		upgraders[ i ] useTriggerRequireLookAt();
		upgraders[ i ] thread upgrade_think();
	}
	zm_log( upgraders.size + " pack-a-punch" );
}

upgrade_think()
{
	self waittill( "Pack_A_Punch_on" );
	machine = "Pack-a-Punch";
	self setHintString( "Pack-a-Punch: Upgrade held weapon (Cost: 2 batteries)" );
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
			player iprintlnbold( "Link all three teleporter pads first" );
			wait( 0.4 );
			continue;
		}
		current = player getCurrentWeapon();
		if ( !isDefined( current ) || maps\mp\gametypes\_zm_weapons::is_upgraded_weapon( current ) )
		{
			player iprintlnbold( "This weapon cannot be upgraded" );
			wait( 0.4 );
			continue;
		}
		upgrade = maps\mp\gametypes\_zm_weapons::get_upgrade_name( current );
		if ( !isDefined( upgrade ) )
		{
			player iprintlnbold( "This weapon cannot be upgraded" );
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
		player switchToWeapon( upgrade );
		player iprintlnbold( "Upgraded to " + upgrade );
		wait( 0.5 );
	}
}

// ------------------------------------------------------------------ MYSTERY BOX

init_chests()
{
	level.zm_chests = [];
	chests = getEntArray( "treasure_chest_use", "targetname" );
	if ( chests.size < 1 )
	{
		zm_log( "no mystery box triggers" );
		return;
	}
	active = undefined;
	for ( i = 0; i < chests.size; i++ )
	{
		if ( isDefined( chests[ i ].script_noteworthy ) && chests[ i ].script_noteworthy == "start_chest" )
		{
			active = chests[ i ];
			break;
		}
	}
	if ( !isDefined( active ) )
	{
		active = chests[ 0 ];
	}
	level.zm_active_chest = active;
	for ( i = 0; i < chests.size; i++ )
	{
		chests[ i ] setCursorHint( "HINT_NOICON" );
		if ( chests[ i ] == active )
		{
			chests[ i ] setHintString( &"ZOMBIE_RANDOM_WEAPON_950" );
		}
		else
		{
			chests[ i ] setHintString( "" );
		}
		chests[ i ] thread chest_think();
	}
	activeName = "unknown";
	if ( isDefined( active.script_noteworthy ) )
	{
		activeName = active.script_noteworthy;
	}
	zm_log( "mystery boxes: " + chests.size + " (active " + activeName + ")" );
}

chest_think()
{
	if ( self != level.zm_active_chest )
	{
		return;
	}
	for ( ;; )
	{
		self waittill( "trigger", player );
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
			player iprintlnbold( "Not enough battery energy (need 1 battery)" );
			wait( 0.4 );
			continue;
		}
		reward = maps\mp\gametypes\_zm_weapons::box_random_reward();
		maps\mp\gametypes\_zm_weapons::give_box_reward( player, reward );
		wait( 0.5 );
	}
}

// ------------------------------------------------------------------ WALL BUYS

init_wallbuys()
{
	wall = getEntArray( "weapon_upgrade", "targetname" );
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
				player iprintlnbold( "Not enough points" );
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
			player iprintlnbold( "Ammo full" );
			wait( 0.4 );
			continue;
		}
		if ( !player maps\mp\gametypes\_zm_score::spend_points( ammoCost ) )
		{
			player iprintlnbold( "Not enough points" );
			wait( 0.4 );
			continue;
		}
		player giveMaxAmmo( name );
		player iprintlnbold( "Ammo refilled" );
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
		box setHintString( "Hold Use to refill ammo (Cost: 1 battery)" );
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
			player iprintlnbold( "Ammo full" );
			wait( 0.4 );
			continue;
		}
		if ( !player maps\mp\gametypes\_zm_score::spend_energy( zm_battery_unit() ) )
		{
			player iprintlnbold( "Not enough battery energy (need 1 battery)" );
			wait( 0.4 );
			continue;
		}
		maps\mp\gametypes\_zm_weapons::refill_player_ammo( player );
		player iprintlnbold( "Ammo refilled" );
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
				switches[ j ] setHintString( "Activate Trap (Cost: 1 battery)" );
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
			player iprintlnbold( "Trap cooling down" );
			wait( 0.4 );
			continue;
		}
		if ( !player maps\mp\gametypes\_zm_score::spend_energy( zm_battery_unit() ) )
		{
			player iprintlnbold( "Not enough battery energy (need 1 battery)" );
			wait( 0.4 );
			continue;
		}
		player iprintlnbold( "Trap activated!" );
		map_trap_run_cycle( trap );
		cooldown = getTime() + 30000;
	}
}

map_trap_run_cycle( trap )
{
	cycleEnd = getTime() + 20000;
	while ( getTime() < cycleEnd )
	{
		map_trap_damage_zombies( trap );
		wait( 0.25 );
	}
}

map_trap_damage_zombies( trap )
{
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
			z.zm_trap_kill = true;
			z doDamage( 4000, z.origin );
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
			pad setHintString( "Link Teleporter Pad" );
			pad useTriggerRequireLookAt();
			pad thread factory_pad_think( i );
			level.zm_factory_pads[ level.zm_factory_pads.size ] = pad;
		}
	}
	core = getEnt( "trigger_teleport_core", "targetname" );
	if ( isDefined( core ) )
	{
		core setCursorHint( "HINT_NOICON" );
		core setHintString( "Teleporter requires all pads linked" );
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
		self setHintString( "Pad linked" );
		player iprintlnbold( "Teleporter pad " + ( index + 1 ) + " linked" );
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
			players = zm_get_players();
			for ( i = 0; i < players.size; i++ )
			{
				players[ i ] iprintlnbold( "All teleporter pads linked - Pack-a-Punch unlocked!" );
			}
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
			player iprintlnbold( "Link all three pads first" );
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
		player iprintlnbold( "Teleported!" );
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
		if ( isDefined( player ) && isPlayer( player ) && !player.isbot )
		{
			player intel_init_player();
		}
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
			if ( member.isbot )
			{
				continue;
			}
			member setPlayerData( "collectibles", self.zm_intel_row, 1 );
			if ( isDefined( member.zm_intel_count ) )
			{
				member.zm_intel_count = member.zm_intel_count + 1;
			}
			member notify( "zm_intel_found", self.zm_intel_row );
		}
		level.zm_intel_collected = level.zm_intel_collected + 1;
		player maps\mp\gametypes\_zm_score::add_points( 100 );
		player maps\mp\gametypes\_zm_score::add_energy( 250 );
		player iprintlnbold( "Intel collected (" + level.zm_intel_collected + ")" );
		return;
	}
}

// ------------------------------------------------------------------ POWERUPS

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
	model = "com_plasticcase_ammorefill_open";
	if ( !codol_isModelMounted( model ) )
	{
		model = "zombie_ammocan";
	}
	if ( codol_isModelMounted( model ) )
	{
		powerup setModel( model );
	}
	powerup.angles = ( 0, randomInt( 360 ), 0 );
	powerup.zm_powerup_kind = kind;
	powerup.zm_powerup_expire = getTime() + 25000;
	powerup thread powerup_think();
}

powerup_think()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		if ( getTime() > self.zm_powerup_expire )
		{
			self delete();
			return;
		}
		players = zm_get_valid_players();
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( distanceSquared( p.origin, self.origin ) < 6400 )
			{
				kind = self.zm_powerup_kind;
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
		players[ i ] iprintlnbold( "Max Ammo!" );
	}
}

powerup_insta_kill( players )
{
	level.zm_insta_kill_active = true;
	players[ 0 ] iprintlnbold( "Insta-Kill!" );
	wait( 30.0 );
	level.zm_insta_kill_active = false;
}

powerup_double_points( players )
{
	level.zm_double_points_active = true;
	players[ 0 ] iprintlnbold( "Double Points!" );
	wait( 30.0 );
	level.zm_double_points_active = false;
}

powerup_nuke( players )
{
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] maps\mp\gametypes\_zm_score::add_points( 400 );
		players[ i ] iprintlnbold( "Kaboom!" );
	}
	zombies = level.zm_zombies;
	if ( !isDefined( zombies ) )
	{
		return;
	}
	for ( i = 0; i < zombies.size; i++ )
	{
		z = zombies[ i ];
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
	}
}
