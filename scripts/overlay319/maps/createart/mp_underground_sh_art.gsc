// r1xo independent 3.19 map-art wrapper for mp_underground_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1200, 8000, 0.741177, 0.780393, 0.82353, 0.28871, 0,
		0.866667, 0.858824, 0.74902, ( -0.713395, -0.188907, 0.67482 ),
		10, 40.7289, 1.85315, 0, 0, 90 );
	VisionSetNaked( "mp_underground_sh", 0 );
}
