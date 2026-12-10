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
		println( "^1Error: Not enough or too many minimap_corner entities (" + corners.size + ")" );
		return;
	}

	c0 = ( corners[ 0 ].origin[ 0 ], corners[ 0 ].origin[ 1 ], 0 );
	c1 = ( corners[ 1 ].origin[ 0 ], corners[ 1 ].origin[ 1 ], 0 );

	diff = c1 - c0;
	north = ( cos( getNorthYaw() ), sin( getNorthYaw() ), 0 );
	west = ( 0 - north[ 1 ], north[ 0 ], 0 );

	if ( vectorDot( diff, west ) > 0 )
	{
		if ( vectorDot( diff, north ) > 0 )
		{
			nw = c1;
			se = c0;
		}
		else
		{
			side = vecScale( north, vectorDot( diff, north ) );
			nw = c1 - side;
			se = c0 + side;
		}
	}
	else
	{
		if ( vectorDot( diff, north ) > 0 )
		{
			side = vecScale( north, vectorDot( diff, north ) );
			nw = c0 + side;
			se = c1 - side;
		}
		else
		{
			nw = c0;
			se = c1;
		}
	}

	if ( requiredMapAspectRatio > 0 )
	{
		northLen = distance( nw, se );
		diag = se - nw;
		eastLen = abs( vectorDot( diag, west ) );
		southLen = abs( vectorDot( diag, north ) );
		if ( southLen > 0 && eastLen > 0 )
		{
			aspect = eastLen / southLen;
			if ( aspect < requiredMapAspectRatio )
			{
				pad = ( ( requiredMapAspectRatio * southLen ) - eastLen ) * 0.5;
				nw = nw + vecScale( west, pad );
				se = se - vecScale( west, pad );
			}
			else if ( aspect > requiredMapAspectRatio )
			{
				pad = ( ( eastLen / requiredMapAspectRatio ) - southLen ) * 0.5;
				nw = nw + vecScale( north, pad );
				se = se - vecScale( north, pad );
			}
		}
	}

	setMiniMap( material, nw[ 0 ], nw[ 1 ], se[ 0 ], se[ 1 ] );
}

vecScale( v, s )
{
	return ( v[ 0 ] * s, v[ 1 ] * s, v[ 2 ] * s );
}
