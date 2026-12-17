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
	}
	else
	{
		foreach ( uav in level.uavModels )
		{
			if ( !isDefined( uav ) )
				continue;

			if ( !destroyAll && isDefined( attacker ) && isDefined( uav.owner ) && uav.owner == attacker )
				continue;

			uav.health = 0;
			uav notify( "death" );
		}
	}
}
