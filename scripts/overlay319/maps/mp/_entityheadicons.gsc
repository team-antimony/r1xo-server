// Clean-room entity headicon manager (team & player overhead icons on equipment/killstreaks).
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	if ( !isDefined( level.initedEntityHeadIcons ) )
	{
		level.initedEntityHeadIcons = true;
		level.entityHeadIcons = [];
		precacheShader( "waypoint_defend" );
	}
}

setTeamHeadIcon( team, offset )
{
	if ( !level.teamBased )
		return;

	if ( !isDefined( self.entityHeadIconTeam ) )
	{
		self.entityHeadIconTeam = "none";
		self.entityHeadIcon = undefined;
	}

	if ( isDefined( self.entityHeadIcon ) )
		self.entityHeadIcon destroy();

	self.entityHeadIconTeam = team;
	if ( isDefined( offset ) )
		self.entityHeadIconOffset = offset;
	else
		self.entityHeadIconOffset = ( 0, 0, 0 );

	if ( team == "none" )
		return;

	headIcon = newTeamHudElem( team );
	headIcon.archived = true;
	headIcon.x = self.origin[ 0 ] + self.entityHeadIconOffset[ 0 ];
	headIcon.y = self.origin[ 1 ] + self.entityHeadIconOffset[ 1 ];
	headIcon.z = self.origin[ 2 ] + self.entityHeadIconOffset[ 2 ];
	headIcon.alpha = 0.8;
	headIcon setShader( "waypoint_defend", 6, 6 );
	headIcon setWayPoint( false, false );

	self.entityHeadIcon = headIcon;
	self thread keepIconPositioned();
	self thread destroyHeadIconsOnDeath();
}

setPlayerHeadIcon( player, offset )
{
	if ( level.teamBased )
		return;

	if ( isDefined( self.entityHeadIcon ) )
		self.entityHeadIcon destroy();

	if ( !isDefined( player ) )
		return;

	if ( isDefined( offset ) )
		self.entityHeadIconOffset = offset;
	else
		self.entityHeadIconOffset = ( 0, 0, 0 );

	headIcon = newClientHudElem( player );
	headIcon.archived = true;
	headIcon.x = self.origin[ 0 ] + self.entityHeadIconOffset[ 0 ];
	headIcon.y = self.origin[ 1 ] + self.entityHeadIconOffset[ 1 ];
	headIcon.z = self.origin[ 2 ] + self.entityHeadIconOffset[ 2 ];
	headIcon.alpha = 0.8;
	headIcon setShader( "waypoint_defend", 6, 6 );
	headIcon setWayPoint( false, false );

	self.entityHeadIcon = headIcon;
	self thread keepIconPositioned();
	self thread destroyHeadIconsOnDeath();
}

setHeadIcon( owner, shader, offset, width, height, archived, delay, horiz, vert, fade, constantSize )
{
	if ( isDefined( self.entityHeadIcon ) )
		self.entityHeadIcon destroy();

	if ( !isDefined( owner ) || !isDefined( shader ) || shader == "" )
		return;

	if ( !isDefined( offset ) )
		offset = ( 0, 0, 0 );
	if ( !isDefined( width ) )
		width = 10;
	if ( !isDefined( height ) )
		height = 10;

	if ( isPlayer( owner ) )
		headIcon = newClientHudElem( owner );
	else
		headIcon = newTeamHudElem( owner );

	headIcon.archived = true;
	if ( isDefined( archived ) )
		headIcon.archived = archived;

	headIcon.x = self.origin[ 0 ] + offset[ 0 ];
	headIcon.y = self.origin[ 1 ] + offset[ 1 ];
	headIcon.z = self.origin[ 2 ] + offset[ 2 ];
	headIcon.alpha = 0.85;
	headIcon setShader( shader, width, height );
	headIcon setWayPoint( isDefined( constantSize ) && constantSize, false );

	self.entityHeadIconOffset = offset;
	self.entityHeadIcon = headIcon;
	self thread keepIconPositioned();
	self thread destroyHeadIconsOnDeath();
}

keepIconPositioned()
{
	self endon( "kill_entity_headicon_thread" );
	self endon( "death" );

	pos = self.origin;
	while ( isDefined( self.entityHeadIcon ) )
	{
		if ( pos != self.origin )
		{
			pos = self.origin;
			self.entityHeadIcon.x = pos[ 0 ] + self.entityHeadIconOffset[ 0 ];
			self.entityHeadIcon.y = pos[ 1 ] + self.entityHeadIconOffset[ 1 ];
			self.entityHeadIcon.z = pos[ 2 ] + self.entityHeadIconOffset[ 2 ];
		}
		wait( 0.05 );
	}
}

destroyHeadIconsOnDeath()
{
	self notify( "destroyHeadIconsOnDeath" );
	self endon( "destroyHeadIconsOnDeath" );
	self waittill( "death" );

	if ( isDefined( self.entityHeadIcon ) )
	{
		self.entityHeadIcon destroy();
		self.entityHeadIcon = undefined;
	}
}
