// Clean-room multiplayer friendly headicon handler.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	if ( !level.teamBased )
		return;

	if ( getDvar( "scr_drawfriend" ) == "" )
		setDvar( "scr_drawfriend", "0" );

	level.drawfriend = getDvarInt( "scr_drawfriend" );
	level thread onPlayerConnect();
}

onPlayerConnect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread onPlayerSpawned();
		player thread onPlayerKilled();
	}
}

onPlayerSpawned()
{
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "spawned_player" );
		self updateFriendIcon();
	}
}

onPlayerKilled()
{
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "killed_player" );
		self.headicon = "";
	}
}

updateFriendIcon()
{
	if ( level.drawfriend && isDefined( self.pers[ "team" ] ) && ( self.pers[ "team" ] == "allies" || self.pers[ "team" ] == "axis" ) )
	{
		if ( isDefined( game[ "headicon_" + self.pers[ "team" ] ] ) )
			self.headicon = game[ "headicon_" + self.pers[ "team" ] ];
		self.headiconteam = self.pers[ "team" ];
	}
	else
	{
		self.headicon = "";
	}
}
