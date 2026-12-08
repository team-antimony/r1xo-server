// Clean-room multiplayer 3D world-space objective point HUD icons.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.objPointNames = [];
	level.objPoints = [];

	if ( level.splitscreen )
		level.objPointSize = 15;
	else
		level.objPointSize = 8;

	level.objPoint_alpha_default = 0.85;
	level.objPointScale = 1.0;
}

createTeamObjpoint( name, origin, team, shader, alpha, scale )
{
	if ( team != "allies" && team != "axis" && team != "all" )
		return undefined;

	oldObjPoint = getObjPointByName( name );
	if ( isDefined( oldObjPoint ) )
		deleteObjPoint( oldObjPoint );

	if ( team == "all" )
		objPoint = newHudElem();
	else
		objPoint = newTeamHudElem( team );

	objPoint.name = name;
	objPoint.x = origin[ 0 ];
	objPoint.y = origin[ 1 ];
	objPoint.z = origin[ 2 ];
	objPoint.team = team;
	objPoint.isFlashing = false;
	objPoint.isShown = true;
	objPoint.fadeWhenTargeted = true;
	objPoint.archived = false;

	objPoint setWayPoint( true, true );

	if ( isDefined( shader ) )
		objPoint setShader( shader, level.objPointSize, level.objPointSize );
	else
		objPoint setShader( "objpoint_default", level.objPointSize, level.objPointSize );

	if ( isDefined( alpha ) )
		objPoint.alpha = alpha;
	else
		objPoint.alpha = level.objPoint_alpha_default;
	objPoint.baseAlpha = objPoint.alpha;

	objPoint.index = level.objPointNames.size;
	level.objPoints[ name ] = objPoint;
	level.objPointNames[ level.objPointNames.size ] = name;

	return objPoint;
}

deleteObjPoint( oldObjPoint )
{
	if ( !isDefined( oldObjPoint ) )
		return;

	name = oldObjPoint.name;
	if ( isDefined( name ) && isDefined( level.objPoints[ name ] ) )
	{
		level.objPoints[ name ] = undefined;
		newNames = [];
		for ( i = 0; i < level.objPointNames.size; i++ )
		{
			if ( level.objPointNames[ i ] != name )
				newNames[ newNames.size ] = level.objPointNames[ i ];
		}
		level.objPointNames = newNames;
	}

	oldObjPoint destroy();
}

getObjPointByName( name )
{
	if ( isDefined( level.objPoints ) && isDefined( level.objPoints[ name ] ) )
		return level.objPoints[ name ];

	return undefined;
}

getObjPointByIndex( index )
{
	if ( isDefined( level.objPointNames ) && isDefined( level.objPointNames[ index ] ) )
		return level.objPoints[ level.objPointNames[ index ] ];

	return undefined;
}

updateOrigin( origin )
{
	if ( self.x != origin[ 0 ] )
		self.x = origin[ 0 ];
	if ( self.y != origin[ 1 ] )
		self.y = origin[ 1 ];
	if ( self.z != origin[ 2 ] )
		self.z = origin[ 2 ];
}

startFlashing()
{
	self endon( "stop_flashing_thread" );
	if ( self.isFlashing )
		return;

	self.isFlashing = true;
	while ( self.isFlashing )
	{
		self fadeOverTime( 0.75 );
		self.alpha = 0.35 * self.baseAlpha;
		wait( 0.75 );

		self fadeOverTime( 0.75 );
		self.alpha = self.baseAlpha;
		wait( 0.75 );
	}
	self.alpha = self.baseAlpha;
}

stopFlashing()
{
	if ( !self.isFlashing )
		return;

	self.isFlashing = false;
	self notify( "stop_flashing_thread" );
	self.alpha = self.baseAlpha;
}
