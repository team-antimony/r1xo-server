// Clean-room multiplayer spectate permission controller.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.spectateOverride[ "allies" ] = spawnStruct();
	level.spectateOverride[ "axis" ] = spawnStruct();
	level thread onPlayerConnect();
}

onPlayerConnect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread onJoinedTeam();
		player thread onJoinedSpectators();
		player thread onSpectatingClient();
	}
}

onJoinedTeam()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "joined_team" );
		self setSpectatePermissions();
	}
}

onJoinedSpectators()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "joined_spectators" );
		self setSpectatePermissions();
	}
}

onSpectatingClient()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "spectating_cycle" );
		self setSpectatePermissions();
	}
}

updateSpectateSettings()
{
	level endon( "game_ended" );

	for ( i = 0; i < level.players.size; i++ )
		level.players[ i ] setSpectatePermissions();
}

getOtherTeam( team )
{
	if ( team == "allies" )
		return "axis";
	return "allies";
}

setSpectatePermissions()
{
	team = self.sessionteam;
	spectateType = maps\mp\gametypes\_tweakables::getTweakableValue( "game", "spectatetype" );

	if ( spectateType == 0 )
	{
		self allowSpectateTeam( "allies", false );
		self allowSpectateTeam( "axis", false );
		self allowSpectateTeam( "freelook", false );
		self allowSpectateTeam( "none", false );
		return;
	}

	if ( spectateType == 1 )
	{
		if ( !level.teamBased )
		{
			self allowSpectateTeam( "allies", true );
			self allowSpectateTeam( "axis", true );
			self allowSpectateTeam( "none", true );
			self allowSpectateTeam( "freelook", false );
		}
		else if ( isDefined( team ) && ( team == "allies" || team == "axis" ) )
		{
			self allowSpectateTeam( team, true );
			self allowSpectateTeam( getOtherTeam( team ), false );
			self allowSpectateTeam( "freelook", false );
			self allowSpectateTeam( "none", false );
		}
		else
		{
			self allowSpectateTeam( "allies", false );
			self allowSpectateTeam( "axis", false );
			self allowSpectateTeam( "freelook", false );
			self allowSpectateTeam( "none", false );
		}
		return;
	}

	self allowSpectateTeam( "allies", true );
	self allowSpectateTeam( "axis", true );
	self allowSpectateTeam( "freelook", true );
	self allowSpectateTeam( "none", true );
}
