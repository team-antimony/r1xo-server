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
}

EMP_Use( lifeId )
{
	team = self.pers[ "team" ];
	otherTeam = level.otherTeam[ team ];

	if ( level.teamBased )
		level thread emp_jamTeam( otherTeam, self, 60.0 );
	else
		level thread emp_jamPlayers( self, 60.0 );

	self thread destroyActiveVehicles( self );
	return true;
}

emp_jamTeam( team, owner, duration )
{
	level notify( "emp_jam_" + team );
	level endon( "emp_jam_" + team );
	level endon( "game_ended" );

	level.teamEMPed[ team ] = true;
	level.empTimeRemaining = int( duration );

	foreach ( player in level.players )
	{
		if ( isDefined( player ) && player.pers[ "team" ] == team )
			player setEMPJammed( true );
	}

	while ( level.empTimeRemaining > 0 )
	{
		wait( 1.0 );
		level.empTimeRemaining--;
	}

	level.teamEMPed[ team ] = false;
	foreach ( player in level.players )
	{
		if ( isDefined( player ) && player.pers[ "team" ] == team )
			player setEMPJammed( false );
	}
}

emp_jamPlayers( owner, duration )
{
	level notify( "emp_jam_ffa" );
	level endon( "emp_jam_ffa" );
	level endon( "game_ended" );

	level.empPlayer = owner;
	level.empTimeRemaining = int( duration );

	foreach ( player in level.players )
	{
		if ( isDefined( player ) && player != owner )
			player setEMPJammed( true );
	}

	while ( level.empTimeRemaining > 0 )
	{
		wait( 1.0 );
		level.empTimeRemaining--;
	}

	level.empPlayer = undefined;
	foreach ( player in level.players )
	{
		if ( isDefined( player ) )
			player setEMPJammed( false );
	}
}

destroyActiveVehicles( attacker )
{
	if ( isDefined( level.uavModels ) )
	{
		foreach ( uav in level.uavModels )
		{
			if ( isDefined( uav ) )
				uav notify( "death" );
		}
	}
}
