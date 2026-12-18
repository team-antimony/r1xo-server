// Clean-room EMP killstreak handler.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\_utility;

init()
{
	level.teamEMPed[ "allies" ] = false;
	level.teamEMPed[ "axis" ] = false;
	level.empPlayer = undefined;
	level.empTimeRemaining = 0;

	level.killstreakFuncs[ "emp" ] = ::EMP_Use;
	level thread clearEMPOnGameEnd();
}

EMP_Use( lifeId, isKillstreak )
{
	team = self.pers[ "team" ];
	if ( !isDefined( team ) || ( level.teamBased && !isDefined( level.otherTeam[ team ] ) ) )
		return false;

	otherTeam = level.otherTeam[ team ];

	self maps\mp\_matchdata::logKillstreakEvent( "emp", self.origin );
	self notify( "used_emp" );

	if ( level.teamBased )
		level thread emp_jamTeam( otherTeam, self, 60.0 );
	else
		level thread emp_jamPlayers( self, 60.0 );

	self thread destroyActiveVehicles( self, false );
	return true;
}

emp_jamTeam( team, owner, duration )
{
	level notify( "emp_jam_" + team );
	level endon( "emp_jam_" + team );
	level endon( "game_ended" );

	level.teamEMPed[ team ] = true;
	remaining = int( duration );
	level.empTimeRemaining = remaining;
	level notify( "emp_update" );

	foreach ( player in level.players )
	{
		if ( isDefined( player ) && isDefined( player.pers[ "team" ] ) && player.pers[ "team" ] == team )
			player setEMPJammed( player isEMPed() );
	}

	while ( remaining > 0 )
	{
		wait( 1.0 );
		remaining--;
		level.empTimeRemaining = remaining;
	}

	level.teamEMPed[ team ] = false;
	level notify( "emp_update" );
	foreach ( player in level.players )
	{
		if ( isDefined( player ) && isDefined( player.pers[ "team" ] ) && player.pers[ "team" ] == team )
			player setEMPJammed( player isEMPed() );
	}
}

emp_jamPlayers( owner, duration )
{
	level notify( "emp_jam_ffa" );
	level endon( "emp_jam_ffa" );
	level endon( "game_ended" );

	level.empPlayer = owner;
	remaining = int( duration );
	level.empTimeRemaining = remaining;
	level notify( "emp_update" );

	foreach ( player in level.players )
	{
		if ( isDefined( player ) )
			player setEMPJammed( player isEMPed() );
	}

	while ( remaining > 0 && isDefined( owner ) )
	{
		wait( 1.0 );
		remaining--;
		level.empTimeRemaining = remaining;
	}

	level.empPlayer = undefined;
	level notify( "emp_update" );
	foreach ( player in level.players )
	{
		if ( isDefined( player ) )
			player setEMPJammed( player isEMPed() );
	}
}

clearEMPOnGameEnd()
{
	level waittill( "game_ended" );

	level.teamEMPed[ "allies" ] = false;
	level.teamEMPed[ "axis" ] = false;
	level.empPlayer = undefined;
	level.empTimeRemaining = 0;
	level notify( "emp_update" );

	foreach ( player in level.players )
	{
		if ( isDefined( player ) )
			player setEMPJammed( false );
	}
}

destroyActiveVehicles( attacker, destroyAll )
{
	if ( !isDefined( destroyAll ) )
		destroyAll = false;

	destroyEnemyUAVs( attacker, destroyAll );
	destroyEnemyRCBombs( attacker, destroyAll );
	destroyEnemyTurrets( attacker, destroyAll );
	destroyEnemyAircraft( attacker, destroyAll );
	destroyEnemyEquipment( attacker, destroyAll );
}

isEMPTarget( ent, attacker, destroyAll )
{
	if ( !isDefined( ent ) )
		return false;
	if ( destroyAll || !isDefined( attacker ) )
		return true;
	if ( isDefined( ent.owner ) && ent.owner == attacker )
		return false;
	if ( level.teamBased && isDefined( attacker.team ) && isDefined( ent.team ) && ent.team == attacker.team )
		return false;
	if ( level.teamBased && isDefined( attacker.team ) && isDefined( ent.owner ) && isDefined( ent.owner.team ) && ent.owner.team == attacker.team )
		return false;
	return true;
}

destroyEnemyUAVs( attacker, destroyAll )
{
	if ( !isDefined( level.uavModels ) )
		return;

	if ( level.teamBased )
	{
		teams = [];
		if ( destroyAll || !isDefined( attacker ) || !isDefined( attacker.team ) || !isDefined( level.otherTeam[ attacker.team ] ) )
		{
			teams[ 0 ] = "allies";
			teams[ 1 ] = "axis";
		}
		else
		{
			teams[ 0 ] = level.otherTeam[ attacker.team ];
		}

		foreach ( team in teams )
		{
			if ( !isDefined( level.uavModels[ team ] ) )
				continue;

			foreach ( uav in level.uavModels[ team ] )
			{
				if ( !isDefined( uav ) )
					continue;

				uav.health = 0;
				uav notify( "death" );
			}
		}
		return;
	}

	foreach ( uav in level.uavModels )
	{
		if ( !isEMPTarget( uav, attacker, destroyAll ) )
			continue;

		uav.health = 0;
		uav notify( "death" );
	}
}

destroyEnemyRCBombs( attacker, destroyAll )
{
	rcbombs = getEntArray( "rcbomb", "targetname" );
	foreach ( rc in rcbombs )
	{
		if ( !isEMPTarget( rc, attacker, destroyAll ) )
			continue;
		if ( isDefined( rc.detonated ) && rc.detonated )
			continue;
		if ( isDefined( rc.owner ) )
		{
			watcher = rc.owner maps\mp\killstreaks\_rcbomb_watchers::getWeaponObjectWatcher( "rcbomb" );
			if ( isDefined( watcher ) )
			{
				watcher thread maps\mp\killstreaks\_rcbomb_watchers::waitAndDetonate( rc, 0.05, attacker );
				continue;
			}
		}
		rc thread maps\mp\killstreaks\_rcbomb::blowup( attacker );
	}
}

destroyEnemyTurrets( attacker, destroyAll )
{
	turrets = getEntArray( "misc_turret", "classname" );
	foreach ( turret in turrets )
	{
		if ( !isDefined( turret ) || !isDefined( turret.sentryType ) )
			continue;
		if ( !isEMPTarget( turret, attacker, destroyAll ) )
			continue;
		if ( isDefined( attacker ) && isPlayer( attacker ) )
			turret notify( "damage", 99999, attacker, ( 0, 0, 1 ), turret.origin, "MOD_EXPLOSIVE", "", "", "", 0, "emp_grenade_mp" );
		else
			turret notify( "death" );
	}
}

destroyEnemyAircraft( attacker, destroyAll )
{
	if ( isDefined( level.helis ) )
	{
		foreach ( heli in level.helis )
		{
			if ( !isEMPTarget( heli, attacker, destroyAll ) )
				continue;
			if ( isDefined( attacker ) && isPlayer( attacker ) && isDefined( heli.damageCallback ) )
			{
				heli.largeProjectileDamage = true;
				heli [[ heli.damageCallback ]]( attacker, attacker, 999999, 0, "MOD_EXPLOSIVE", "stinger_mp", heli.origin, ( 0, 0, 1 ), "none", 0, 0, "" );
			}
			else
			{
				heli.damageTaken = 999999;
				heli notify( "death" );
			}
		}
	}

	if ( isDefined( level.missileDrones ) )
	{
		foreach ( drone in level.missileDrones )
		{
			if ( !isEMPTarget( drone, attacker, destroyAll ) )
				continue;
			if ( isDefined( attacker ) && isPlayer( attacker ) )
				drone notify( "damage", 99999, attacker, ( 0, 0, 1 ), drone.origin, "MOD_EXPLOSIVE" );
			else
				drone detonate();
		}
	}

	foreach ( player in level.players )
	{
		if ( !isDefined( player ) || !isDefined( player.r1DisposalRobot ) )
			continue;
		robot = player.r1DisposalRobot;
		if ( !isEMPTarget( robot, attacker, destroyAll ) )
			continue;
		robot thread maps\mp\killstreaks\_disposal_robot::disposalRobotDestroy( attacker );
	}
}

destroyEnemyEquipment( attacker, destroyAll )
{
	destroyEnemyEquipmentList( attacker, destroyAll );
	destroyEnemyPlayerEquipment( attacker, destroyAll );
}

destroyEnemyEquipmentList( attacker, destroyAll )
{
	if ( isDefined( level.scramblers ) )
	{
		foreach ( item in level.scramblers )
		{
			if ( isEMPTarget( item, attacker, destroyAll ) )
				maps\mp\equipment\_scrambler::destroy( item );
		}
	}
	if ( isDefined( level.portableRadars ) )
	{
		foreach ( item in level.portableRadars )
		{
			if ( isEMPTarget( item, attacker, destroyAll ) )
				maps\mp\equipment\_portable_radar::destroyRadar( item );
		}
	}
	if ( isDefined( level.tacticalTraps ) )
	{
		foreach ( item in level.tacticalTraps )
		{
			if ( isEMPTarget( item, attacker, destroyAll ) )
				maps\mp\equipment\_tactical_traps::destroyTrap( item );
		}
	}
	if ( isDefined( level.fieldGear ) )
	{
		foreach ( item in level.fieldGear )
		{
			if ( isEMPTarget( item, attacker, destroyAll ) )
				maps\mp\equipment\_field_gear::destroyGear( item );
		}
	}
	if ( isDefined( level.decoyGrenades ) )
	{
		foreach ( item in level.decoyGrenades )
		{
			if ( isEMPTarget( item, attacker, destroyAll ) )
				maps\mp\equipment\_decoy::destroyDecoy( item );
		}
	}
}

destroyEnemyPlayerEquipment( attacker, destroyAll )
{
	foreach ( player in level.players )
	{
		if ( !isDefined( player ) )
			continue;
		if ( isDefined( player.setSpawnPoint ) && isEMPTarget( player.setSpawnPoint, attacker, destroyAll ) )
			maps\mp\perks\_perkfunctions::deleteTI( player.setSpawnPoint );
		if ( isDefined( player.equipmentMines ) )
		{
			foreach ( mine in player.equipmentMines )
			{
				if ( isEMPTarget( mine, attacker, destroyAll ) )
					maps\mp\equipment\_bouncingbetty::destroy( mine );
			}
		}
		destroyPlayerExplosiveArray( player.claymorearray, attacker, destroyAll );
		destroyPlayerExplosiveArray( player.c4array, attacker, destroyAll );
	}
}

destroyPlayerExplosiveArray( items, attacker, destroyAll )
{
	if ( !isDefined( items ) )
		return;
	foreach ( item in items )
	{
		if ( !isEMPTarget( item, attacker, destroyAll ) )
			continue;
		item maps\mp\equipment\_pickup::close();
		if ( isDefined( attacker ) && isPlayer( attacker ) )
			item detonate( attacker );
		else
			item detonate();
	}
}
