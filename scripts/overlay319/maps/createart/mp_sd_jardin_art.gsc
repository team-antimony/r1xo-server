// r1xo independent 3.19 map-art wrapper for mp_sd_jardin.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 30672, 56200, 0.670589, 0.792157, 0.890197, 0.25, 0,
		1, 0.960785, 0.819608, ( 0.405204, 1, 0.832407 ),
		0, 117.207, 1, 1, 15.8447, 69.5624 );
	VisionSetNaked( "mp_sd_jardin", 0 );
}
