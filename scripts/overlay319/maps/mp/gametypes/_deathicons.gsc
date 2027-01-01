// Clean-room teammate death-icon marker module for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	if ( !level.teamBased )
		return;
	precacheShader( "headicon_dead" );
	level thread watchPlayers();
}

watchPlayers()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		player.r1xo_deathIcon = undefined;
		player thread clearOnDisconnect();
	}
}

onPlayerConnect()
{
	self.r1xo_deathIcon = undefined;
}

clearOnDisconnect()
{
	self waittill( "disconnect" );
	if ( isDefined( self.r1xo_deathIcon ) )
	{
		self.r1xo_deathIcon destroy();
		self.r1xo_deathIcon = undefined;
	}
}

addDeathicon( entity, dyingplayer, team, timeout )
{
	if ( !level.teamBased || !isDefined( entity ) || !isDefined( dyingplayer ) )
		return;
	if ( !isDefined( team ) || ( team != "allies" && team != "axis" ) )
		return;
	if ( !isDefined( timeout ) || timeout <= 0 )
		timeout = 5.0;

	if ( isDefined( dyingplayer.r1xo_deathIcon ) )
	{
		dyingplayer.r1xo_deathIcon destroy();
		dyingplayer.r1xo_deathIcon = undefined;
	}

	marker = newTeamHudElem( team );
	marker.x = entity.origin[ 0 ];
	marker.y = entity.origin[ 1 ];
	marker.z = entity.origin[ 2 ] + 54;
	marker.alpha = 0.65;
	marker.archived = true;
	marker setShader( "headicon_dead", 7, 7 );
	marker setWaypoint( true, false );

	dyingplayer.r1xo_deathIcon = marker;
	marker thread fadeAndRelease( dyingplayer, timeout );
}

fadeAndRelease( owner, duration )
{
	level endon( "game_ended" );
	wait duration;
	if ( !isDefined( self ) )
		return;
	self fadeOverTime( 0.8 );
	self.alpha = 0;
	wait 0.8;
	if ( isDefined( owner ) && isDefined( owner.r1xo_deathIcon ) && owner.r1xo_deathIcon == self )
		owner.r1xo_deathIcon = undefined;
	if ( isDefined( self ) )
		self destroy();
}
