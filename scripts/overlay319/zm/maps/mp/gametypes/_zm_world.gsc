// Clean-room ZM world interactions (doors, debris, perks, PaP, box, ammo, power,
// traps, teleporters, intel, powerups) for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_world()
{
	level.zm_power_on = false;
	level.zm_powerup_drops_this_round = 0;
	level.zm_double_points_active = false;
	level.zm_insta_kill_active = false;
	level.zm_double_points_end = 0;
	level.zm_insta_kill_end = 0;
	level.zm_intel_found = 0;
	level.zm_active_chest = undefined;
	level.zm_tp_linked = [];
	level.zm_tp_linked[ 0 ] = false;
	level.zm_tp_linked[ 1 ] = false;
	level.zm_tp_linked[ 2 ] = false;

	init_doors( "zombie_door" );
	init_doors( "zombie_debris" );
	init_power_switches();
	init_perks();
	init_upgrade_station();
	init_magic_boxes();
	init_ammo_crates();
	init_traps();
	init_factory_teleporters();
	init_intel();
}

init_doors( targetname )
{
	trigs = getEntArray( targetname, "targetname" );
	for ( i = 0; i < trigs.size; i++ )
	{
		trig = trigs[ i ];
		cost = 1000;
		if ( isDefined( trig.zombie_cost ) )
		{
			parsed = int( trig.zombie_cost );
			if ( parsed > 0 )
			{
				cost = parsed;
			}
		}
		trig.zm_cost = cost;
		trig.zm_opened = false;
		trig.zm_is_electric = isDefined( trig.script_noteworthy ) && trig.script_noteworthy == "factory_electric_door";
		if ( trig.zm_is_electric )
		{
			zm_set_hint( trig, "Requires Power" );
		}
		else
		{
			zm_set_hint( trig, "Hold Use to open (Cost: " + cost + ")" );
		}
		trig thread door_think( targetname == "zombie_debris" );
	}
}

door_think( isDebris )
{
	level endon( "game_ended" );
	if ( self.zm_is_electric )
	{
		zm_flag_wait( "power_on" );
		zm_set_hint( self, "Hold Use to open (Cost: " + self.zm_cost + ")" );
	}

	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( self.zm_opened )
		{
			return;
		}
		if ( !isDefined( player ) || !isPlayer( player ) || ( isDefined( player.zm_downed ) && player.zm_downed ) )
		{
			continue;
		}
		if ( !player spend_points( self.zm_cost ) )
		{
			player iprintln( "Need " + self.zm_cost + " points." );
			wait 0.25;
			continue;
		}
		self.zm_opened = true;
		if ( isDefined( self.script_flag ) && self.script_flag != "" )
		{
			zm_flag_set( self.script_flag );
		}
		open_door_targets( self.target, isDebris );
		self delete();
		return;
	}
}

open_door_targets( targetName, isDebris )
{
	if ( !isDefined( targetName ) || targetName == "" )
	{
		return;
	}
	parts = getEntArray( targetName, "targetname" );
	for ( i = 0; i < parts.size; i++ )
	{
		part = parts[ i ];
		if ( !isDefined( part ) )
		{
			continue;
		}
		if ( part.classname == "script_brushmodel" || part.classname == "script_model" )
		{
			part connectPaths();
			if ( isDebris )
			{
				part moveZ( -128, 0.4 );
				part notSolid();
				part thread delete_after( 0.6 );
			}
			else
			{
				part moveZ( 112, 0.5 );
				part notSolid();
			}
		}
	}
}

init_power_switches()
{
	switches = getEntArray( "use_elec_switch", "targetname" );
	if ( switches.size == 0 )
	{
		// Maps without a power switch (e.g., zm_prototype_sh) start powered.
		level.zm_power_on = true;
		zm_flag_set( "power_on" );
		return;
	}
	for ( i = 0; i < switches.size; i++ )
	{
		switches[ i ] thread power_switch_think();
	}
}

power_switch_think()
{
	level endon( "game_ended" );
	zm_set_hint( self, "Hold Use to turn on Power" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( level.zm_power_on )
		{
			self delete();
			return;
		}
		level.zm_power_on = true;
		zm_flag_set( "power_on" );
		zm_log( "Power activated." );
		players = zm_get_players();
		for ( i = 0; i < players.size; i++ )
		{
			players[ i ] iprintlnbold( "POWER ONLINE" );
		}
		self delete();
		return;
	}
}

perk_cost( perkName )
{
	if ( perkName == "specialty_armorvest" ) return 2500;
	if ( perkName == "specialty_fastreload" ) return 3000;
	if ( perkName == "specialty_quickrevive" ) return 1500;
	if ( perkName == "specialty_rof" ) return 2000;
	return 2000;
}

perk_label( perkName )
{
	if ( perkName == "specialty_armorvest" ) return "Juggernog";
	if ( perkName == "specialty_fastreload" ) return "Speed Cola";
	if ( perkName == "specialty_quickrevive" ) return "Quick Revive";
	if ( perkName == "specialty_rof" ) return "Double Tap";
	return perkName;
}

init_perks()
{
	machines = getEntArray( "zombie_vending", "targetname" );
	for ( i = 0; i < machines.size; i++ )
	{
		m = machines[ i ];
		if ( !isDefined( m.script_noteworthy ) || m.script_noteworthy == "" )
		{
			continue;
		}
		m thread perk_machine_think( m.script_noteworthy );
	}
}

perk_machine_think( perkName )
{
	level endon( "game_ended" );
	cost = perk_cost( perkName );
	label = perk_label( perkName );
	zm_set_hint( self, "Requires Power" );
	if ( perkName != "specialty_quickrevive" )
	{
		zm_flag_wait( "power_on" );
	}
	zm_set_hint( self, "Hold Use for " + label + " (Cost: " + cost + ")" );

	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || ( isDefined( player.zm_downed ) && player.zm_downed ) )
		{
			continue;
		}
		if ( !isDefined( player.zm_perks ) )
		{
			player.zm_perks = [];
		}
		if ( isDefined( player.zm_perks[ perkName ] ) && player.zm_perks[ perkName ] )
		{
			player iprintln( "Already have " + label + "." );
			wait 0.25;
			continue;
		}
		if ( !player spend_points( cost ) )
		{
			player iprintln( "Need " + cost + " points for " + label + "." );
			wait 0.25;
			continue;
		}
		player.zm_perks[ perkName ] = true;
		player setPerk( perkName );
		if ( perkName == "specialty_armorvest" )
		{
			hp = int( zm_get_var( "zombie_perk_juggernaut_health", 250 ) );
			player.maxhealth = hp;
			player.health = hp;
		}
		player iprintlnbold( label + " acquired!" );
		wait 0.5;
	}
}

init_upgrade_station()
{
	stations = getEntArray( "zombie_vending_upgrade", "targetname" );
	for ( i = 0; i < stations.size; i++ )
	{
		stations[ i ] thread upgrade_station_think();
	}
}

upgrade_station_think()
{
	level endon( "game_ended" );
	cost = 5000;
	zm_set_hint( self, "Requires Power" );
	zm_flag_wait( "power_on" );
	zm_set_hint( self, "Hold Use to Upgrade Weapon (Cost: " + cost + ")" );

	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || ( isDefined( player.zm_downed ) && player.zm_downed ) )
		{
			continue;
		}
		cur = player getCurrentWeapon();
		if ( !isDefined( cur ) || cur == "" || cur == "none" )
		{
			continue;
		}
		wClass = codol_getWeaponClass( cur );
		upgraded = "";
		if ( isDefined( wClass ) && wClass != "" )
		{
			upgraded = tableLookup( "mp/zmweaponupgrade.csv", 0, wClass, 1 );
		}
		if ( !isDefined( upgraded ) || upgraded == "" || !zm_safe_weapon( upgraded ) )
		{
			player iprintln( "This weapon cannot be upgraded." );
			wait 0.25;
			continue;
		}
		if ( !player spend_points( cost ) )
		{
			player iprintln( "Need " + cost + " points to upgrade." );
			wait 0.25;
			continue;
		}
		player takeWeapon( cur );
		player giveWeapon( upgraded );
		player giveMaxAmmo( upgraded );
		player switchToWeapon( upgraded );
		player iprintlnbold( "Weapon upgraded!" );
		wait 0.5;
	}
}

init_magic_boxes()
{
	chests = getEntArray( "treasure_chest_use", "targetname" );
	if ( chests.size == 0 )
	{
		return;
	}
	level.zm_chests = chests;
	startIdx = 0;
	for ( i = 0; i < chests.size; i++ )
	{
		if ( isDefined( chests[ i ].script_noteworthy ) && chests[ i ].script_noteworthy == "start_chest" )
		{
			startIdx = i;
			break;
		}
	}
	level.zm_active_chest = chests[ startIdx ];
	for ( i = 0; i < chests.size; i++ )
	{
		chests[ i ] thread magic_box_think();
	}
}

magic_box_think()
{
	level endon( "game_ended" );
	cost = 950;
	if ( isDefined( self.zombie_cost ) && int( self.zombie_cost ) > 0 )
	{
		cost = int( self.zombie_cost );
	}
	zm_set_hint( self, "Hold Use for Random Weapon (Cost: " + cost + ")" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || ( isDefined( player.zm_downed ) && player.zm_downed ) )
		{
			continue;
		}
		if ( isDefined( level.zm_active_chest ) && self != level.zm_active_chest )
		{
			player iprintln( "Mystery Box is elsewhere." );
			wait 0.25;
			continue;
		}
		if ( !player spend_points( cost ) )
		{
			player iprintln( "Need " + cost + " points for Mystery Box." );
			wait 0.25;
			continue;
		}
		wep = pick_box_weapon();
		if ( zm_safe_weapon( wep ) )
		{
			player giveWeapon( wep );
			player giveMaxAmmo( wep );
			player switchToWeapon( wep );
			player iprintln( "Received " + wep );
		}
		wait 1.0;
	}
}

pick_box_weapon()
{
	pool = level.zm_box_weapons;
	if ( !isDefined( pool ) || pool.size == 0 )
	{
		return "m9_mp";
	}
	return pool[ randomInt( pool.size ) ];
}

init_ammo_crates()
{
	crates = getEntArray( "ammobox_trigger", "script_noteworthy" );
	for ( i = 0; i < crates.size; i++ )
	{
		crates[ i ] thread ammo_crate_think();
	}
}

ammo_crate_think()
{
	level endon( "game_ended" );
	cost = 250;
	zm_set_hint( self, "Hold Use to refill ammo (Cost: " + cost + ")" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || ( isDefined( player.zm_downed ) && player.zm_downed ) )
		{
			continue;
		}
		if ( !player spend_points( cost ) )
		{
			player iprintln( "Need " + cost + " points for ammo." );
			wait 0.25;
			continue;
		}
		weps = player getWeaponsListPrimaries();
		for ( i = 0; i < weps.size; i++ )
		{
			player giveMaxAmmo( weps[ i ] );
		}
		player iprintln( "Ammo refilled." );
		wait 0.4;
	}
}

init_traps()
{
	traps = getEntArray( "zombie_trap", "targetname" );
	for ( i = 0; i < traps.size; i++ )
	{
		traps[ i ] thread trap_think();
	}
}

trap_think()
{
	level endon( "game_ended" );
	cost = 1000;
	zm_set_hint( self, "Hold Use to activate trap (Cost: " + cost + ")" );
	active = false;
	for ( ;; )
	{
		wait 0.1;
		if ( !level.zm_power_on || active )
		{
			continue;
		}
		players = zm_get_alive_players();
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( p isTouching( self ) && p useButtonPressed() && p spend_points( cost ) )
			{
				active = true;
				p iprintlnbold( "Trap activated!" );
				self run_trap_cycle( 20.0 );
				active = false;
				break;
			}
		}
	}
}

run_trap_cycle( duration )
{
	endTime = getTime() + int( duration * 1000 );
	while ( getTime() < endTime )
	{
		for ( i = 0; i < level.zm_active_zombies.size; i++ )
		{
			z = level.zm_active_zombies[ i ];
			if ( isDefined( z ) && isAlive( z ) && z isTouching( self ) )
			{
				z doDamage( z.health + 100, z.origin, self, self, "MOD_EXPLOSIVE", "none" );
			}
		}
		wait 0.25;
	}
	wait 15.0; // cooldown
}

init_factory_teleporters()
{
	core = getEntArray( "trigger_teleport_core", "targetname" );
	if ( core.size == 0 )
	{
		return;
	}
	for ( pad = 0; pad < 3; pad++ )
	{
		pads = getEntArray( "trigger_teleport_pad_" + pad, "targetname" );
		for ( i = 0; i < pads.size; i++ )
		{
			pads[ i ] thread tp_pad_think( pad, core[ 0 ] );
		}
	}
}

tp_pad_think( padIdx, coreEnt )
{
	level endon( "game_ended" );
	zm_set_hint( self, "Hold Use to link Teleporter Pad " + ( padIdx + 1 ) );
	zm_flag_wait( "power_on" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) )
		{
			continue;
		}
		if ( !level.zm_tp_linked[ padIdx ] )
		{
			level.zm_tp_linked[ padIdx ] = true;
			player iprintlnbold( "Teleporter pad " + ( padIdx + 1 ) + " ready — link at mainframe." );
			zm_set_hint( self, "Hold Use to Teleport" );
		}
		else if ( isDefined( coreEnt ) )
		{
			player setOrigin( coreEnt.origin + ( 0, 0, 16 ) );
			player iprintln( "Teleported to mainframe." );
		}
		wait 1.5;
	}
}

init_intel()
{
	intels = getEntArray( "intel_collectible", "targetname" );
	for ( i = 0; i < intels.size; i++ )
	{
		intels[ i ] thread intel_think();
	}
}

intel_think()
{
	level endon( "game_ended" );
	zm_set_hint( self, "Hold Use to collect Intel" );
	self waittill( "trigger", player );
	level.zm_intel_found = level.zm_intel_found + 1;
	if ( isDefined( player ) && isPlayer( player ) )
	{
		player add_points( 250 );
		player iprintln( "Intel collected (" + level.zm_intel_found + ")" );
	}
	self delete();
}

maybe_drop_powerup( origin )
{
	maxPerRound = int( zm_get_var( "zombie_powerup_drop_max_per_round", 4 ) );
	if ( level.zm_powerup_drops_this_round >= maxPerRound )
	{
		return;
	}
	if ( randomInt( 100 ) >= 8 )
	{
		return;
	}
	level.zm_powerup_drops_this_round = level.zm_powerup_drops_this_round + 1;
	roll = randomInt( 4 );
	kind = "max_ammo";
	if ( roll == 1 ) kind = "insta_kill";
	else if ( roll == 2 ) kind = "double_points";
	else if ( roll == 3 ) kind = "nuke";

	dropOrigin = zm_safe_ground( origin ) + ( 0, 0, 28 );
	ent = spawn( "script_model", dropOrigin );
	if ( !isDefined( ent ) )
	{
		return;
	}
	if ( isDefined( level.zm_powerup_model ) && codol_isModelMounted( level.zm_powerup_model ) )
	{
		ent setModel( level.zm_powerup_model );
	}
	maps\mp\gametypes\_zm_audio::zm_play_fx( "powerup_on", dropOrigin );
	ent thread powerup_think( kind );
}

powerup_think( kind )
{
	level endon( "game_ended" );
	endTime = getTime() + 30000;
	while ( getTime() < endTime )
	{
		self rotateYaw( 36, 0.25 );
		players = zm_get_alive_players();
		for ( i = 0; i < players.size; i++ )
		{
			if ( distanceSquared( players[ i ].origin, self.origin ) <= 3600 )
			{
				maps\mp\gametypes\_zm_audio::zm_play_fx( "powerup_grab", self.origin );
				apply_powerup( kind, players[ i ] );
				self delete();
				return;
			}
		}
		wait 0.25;
	}
	if ( isDefined( self ) )
	{
		self delete();
	}
}

apply_powerup( kind, picker )
{
	players = zm_get_players();
	if ( kind == "max_ammo" )
	{
		for ( i = 0; i < players.size; i++ )
		{
			weps = players[ i ] getWeaponsListPrimaries();
			for ( w = 0; w < weps.size; w++ )
			{
				players[ i ] giveMaxAmmo( weps[ w ] );
			}
			players[ i ] iprintlnbold( "MAX AMMO!" );
		}
	}
	else if ( kind == "insta_kill" )
	{
		level.zm_insta_kill_active = true;
		level.zm_insta_kill_end = getTime() + int( zm_get_var( "zombie_powerup_insta_kill_time", 30.0 ) * 1000 );
		for ( i = 0; i < players.size; i++ )
		{
			players[ i ] iprintlnbold( "INSTA-KILL!" );
		}
		level thread clear_insta_kill();
	}
	else if ( kind == "double_points" )
	{
		level.zm_double_points_active = true;
		level.zm_double_points_end = getTime() + int( zm_get_var( "zombie_powerup_point_doubler_time", 30.0 ) * 1000 );
		for ( i = 0; i < players.size; i++ )
		{
			players[ i ] iprintlnbold( "DOUBLE POINTS!" );
		}
		level thread clear_double_points();
	}
	else if ( kind == "nuke" )
	{
		for ( i = 0; i < players.size; i++ )
		{
			players[ i ] add_points( 400 );
			players[ i ] iprintlnbold( "KABOOM! (+400)" );
		}
		for ( i = 0; i < level.zm_active_zombies.size; i++ )
		{
			z = level.zm_active_zombies[ i ];
			if ( isDefined( z ) && isAlive( z ) )
			{
				z.zm_bookkeeping_death = true;
				z doDamage( z.health + 1000, z.origin, picker, picker, "MOD_EXPLOSIVE", "none" );
			}
		}
	}
}

clear_insta_kill()
{
	level endon( "game_ended" );
	while ( getTime() < level.zm_insta_kill_end )
	{
		wait 0.5;
	}
	level.zm_insta_kill_active = false;
}

clear_double_points()
{
	level endon( "game_ended" );
	while ( getTime() < level.zm_double_points_end )
	{
		wait 0.5;
	}
	level.zm_double_points_active = false;
}
