// Clean-room multiplayer minimap bounds setup.
// SPDX-License-Identifier: AGPL-3.0-or-later

materialForMap( mapname )
{
	if ( !isDefined( mapname ) || mapname == "" )
		mapname = getDvar( "mapname" );
	mapname = toLower( mapname );

	if ( mapname == "mp_ambush_sh" )
	{
		if ( toLower( getDvar( "g_gametype" ) ) == "cha" )
			return "compass_map_mp_convoy_cha";
		return "compass_map_mp_convoy";
	}
	if ( mapname == "mp_bridge" )
		return "compass_map_so_bridge";
	if ( mapname == "mp_con_spring" )
		return "compass_map_contingency";
	if ( mapname == "mp_crash_tropical" )
		return "compass_map_mp_crash_dlc";
	if ( mapname == "mp_district" )
		return "compass_map_mp_citystreets";
	if ( mapname == "mp_hunted_spring" )
		return "compass_map_hunted";
	if ( mapname == "mp_overgrown" )
		return "compass_map_mp_overgrown_dlc";
	if ( mapname == "mp_deathmarch_chap1_c" )
		return "compass_map_mp_deathmarch_chap1_c_1";
	if ( mapname == "mp_deathmarch_chap1_d" )
		return "compass_map_mp_deathmarch_chap1_d_1";

	return "compass_map_" + mapname;
}

setupMiniMap( material )
{
	mapname = toLower( getDvar( "mapname" ) );
	if ( !isDefined( material ) || material == "" || toLower( material ) == ( "compass_map_" + mapname ) )
		material = materialForMap( mapname );

	requiredMapAspectRatio = getDvarFloat( "scr_RequiredMapAspectratio" );
	if ( requiredMapAspectRatio <= 0 )
	{
		if ( isDefined( level.requiredMapAspectRatio ) )
			requiredMapAspectRatio = level.requiredMapAspectRatio;
		else
			requiredMapAspectRatio = 1.0;
	}

	corners = deduplicateCorners( getEntArray( "minimap_corner", "targetname" ) );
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

deduplicateCorners( rawCorners )
{
	corners = [];
	for ( i = 0; i < rawCorners.size; i++ )
	{
		corner = rawCorners[ i ];
		if ( !hasCornerAt( corners, corner.origin ) )
			corners[ corners.size ] = corner;
	}
	return corners;
}

hasCornerAt( corners, origin )
{
	for ( i = 0; i < corners.size; i++ )
	{
		dx = abs( origin[ 0 ] - corners[ i ].origin[ 0 ] );
		dy = abs( origin[ 1 ] - corners[ i ].origin[ 1 ] );
		if ( dx < 1.0 && dy < 1.0 )
			return true;
	}
	return false;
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
