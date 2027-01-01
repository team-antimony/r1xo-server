// r1xo independent 3.19 map-art wrapper for mp_carbon_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 512, 6145, 0.360785, 0.37255, 0.376471, 0.715, 0,
		0.505883, 0.47451, 0.376471, ( 0.617, -0.783, 0.071 ),
		0, 28.1, 1.5, 0.28457, 50.8077, 73.289 );
	VisionSetNaked( "mp_carbon_sh", 0 );
}
