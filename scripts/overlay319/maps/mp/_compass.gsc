// Clean-room multiplayer minimap bounds setup.
// SPDX-License-Identifier: AGPL-3.0-or-later

setupMiniMap( material )
{
	requiredMapAspectRatio = getDvarFloat( "scr_RequiredMapAspectratio" );
	if ( requiredMapAspectRatio <= 0 )
		requiredMapAspectRatio = 1.0;

	corners = getEntArray( "minimap_corner", "targetname" );
	if ( corners.size != 2 )
	{
		if ( !isDefined( level.mapSize ) || level.mapSize <= 0 )
			level.mapSize = 4000.0;
		codolprintln( "^1Error: Not enough or too many minimap_corner entities (" + corners.size + ")" );
		return;
	}

	c0 = ( corners[ 0 ].origin[ 0 ], corners[ 0 ].origin[ 1 ], 0 );
	c1 = ( corners[ 1 ].origin[ 0 ], corners[ 1 ].origin[ 1 ], 0 );

	north = ( cos( getNorthYaw() ), sin( getNorthYaw() ), 0 );
	west = ( 0 - north[ 1 ], north[ 0 ], 0 );
	bounds = computeNorthWestSouthEast( c0, c1, north, west );
	bounds = applyRequiredAspectRatio( bounds[ 0 ], bounds[ 1 ], north, west, requiredMapAspectRatio );

	nw = bounds[ 0 ];
	se = bounds[ 1 ];
	finalDiag = se - nw;
	spanW = abs( vectorDot( finalDiag, west ) );
	spanN = abs( vectorDot( finalDiag, north ) );
	level.mapSize = spanW;
	if ( spanN > level.mapSize )
		level.mapSize = spanN;
	if ( level.mapSize <= 0 )
		level.mapSize = 4000.0;

	setMiniMap( material, nw[ 0 ], nw[ 1 ], se[ 0 ], se[ 1 ] );
}

computeNorthWestSouthEast( c0, c1, north, west )
{
	diff = c1 - c0;
	bounds = [];
	if ( vectorDot( diff, west ) > 0 )
	{
		if ( vectorDot( diff, north ) > 0 )
		{
			bounds[ 0 ] = c1;
			bounds[ 1 ] = c0;
		}
		else
		{
			side = vecScale( north, vectorDot( diff, north ) );
			bounds[ 0 ] = c1 - side;
			bounds[ 1 ] = c0 + side;
		}
	}
	else if ( vectorDot( diff, north ) > 0 )
	{
		side = vecScale( north, vectorDot( diff, north ) );
		bounds[ 0 ] = c0 + side;
		bounds[ 1 ] = c1 - side;
	}
	else
	{
		bounds[ 0 ] = c0;
		bounds[ 1 ] = c1;
	}
	return bounds;
}

applyRequiredAspectRatio( nw, se, north, west, requiredMapAspectRatio )
{
	bounds = [];
	bounds[ 0 ] = nw;
	bounds[ 1 ] = se;
	if ( requiredMapAspectRatio <= 0 )
		return bounds;

	diag = se - nw;
	eastLen = abs( vectorDot( diag, west ) );
	southLen = abs( vectorDot( diag, north ) );
	if ( southLen <= 0 || eastLen <= 0 )
		return bounds;

	aspect = eastLen / southLen;
	if ( aspect < requiredMapAspectRatio )
	{
		pad = ( ( requiredMapAspectRatio * southLen ) - eastLen ) * 0.5;
		bounds[ 0 ] = nw + vecScale( west, pad );
		bounds[ 1 ] = se - vecScale( west, pad );
	}
	else if ( aspect > requiredMapAspectRatio )
	{
		pad = ( ( eastLen / requiredMapAspectRatio ) - southLen ) * 0.5;
		bounds[ 0 ] = nw + vecScale( north, pad );
		bounds[ 1 ] = se - vecScale( north, pad );
	}
	return bounds;
}

vecScale( v, s )
{
	return ( v[ 0 ] * s, v[ 1 ] * s, v[ 2 ] * s );
}
