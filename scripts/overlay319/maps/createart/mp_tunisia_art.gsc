// r1xo independent 3.19 map-art wrapper for mp_tunisia.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 300, 51908.3, 0.729412, 0.792157, 0.890197, 0.482049, 0,
		0.89804, 0.89804, 0.850981, ( 0.405204, 1, 0.832407 ),
		0, 117.207, 0.99777, 1, 38.3343, 92.2561 );
	VisionSetNaked( "mp_tunisia", 0 );
}
