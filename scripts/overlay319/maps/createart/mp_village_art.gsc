// r1xo independent 3.19 map-art wrapper for mp_village.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	if ( getDvar( "g_gametype" ) == "spy" )
	{
		setExpFog( 0, 312, 0.168628, 0.239216, 0.286275, 1, 0,
			0.784314, 0.827451, 0.866667, ( 0, -0.5, -1 ),
			29.8948, 0, 6.00362, 0.992973, -90, 50 );
	}
	else
	{
		setExpFog( 663.66, 10493.4, 0.490197, 0.57255, 0.658824, 0.194041, 0,
			0.764706, 0.835295, 0.878432, ( -0.29, 0.95, 0.98 ),
			37.5054, 57.9701, 1.38229, 0.894831, 20, 98 );
	}
	VisionSetNaked( "mp_village", 0 );
}
