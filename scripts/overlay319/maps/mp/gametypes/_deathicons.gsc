// Clean-room multiplayer team death-icon HUD module.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	if ( !level.teamBased )
		return;

	precacheShader( "headicon_dead" );
	level thread onPlayerConnect();
}

onPlayerConnect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		player.selfDeathIcons = [];
	}
}

addDeathicon( entity, dyingplayer, team, timeout )
{
	if ( !level.teamBased )
		return;
	if ( !isDefined( entity ) || !isDefined( dyingplayer ) )
		return;

	iconOrg = entity.origin;
	dyingplayer endon( "spawned_player" );
	dyingplayer endon( "disconnect" );

	wait( 0.05 );

	if ( isDefined( dyingplayer.lastDeathIcon ) )
		dyingplayer.lastDeathIcon destroy();

	newdeathicon = newTeamHudElem( team );
	newdeathicon.x = iconOrg[ 0 ];
	newdeathicon.y = iconOrg[ 1 ];
	newdeathicon.z = iconOrg[ 2 ] + 54;
	newdeathicon.alpha = 0.61;
	newdeathicon.archived = true;
	newdeathicon setShader( "headicon_dead", 7, 7 );
	newdeathicon setWayPoint( true, false );

	dyingplayer.lastDeathIcon = newdeathicon;
	newdeathicon thread destroySlowly( timeout );
}

destroySlowly( timeout )
{
	self endon( "death" );

	if ( isDefined( timeout ) && timeout > 0 )
		wait( timeout );

	self fadeOverTime( 1.0 );
	self.alpha = 0;
	wait( 1.0 );
	self destroy();
}
