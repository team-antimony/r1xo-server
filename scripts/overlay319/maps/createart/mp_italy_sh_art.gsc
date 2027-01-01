// r1xo independent 3.19 map-art wrapper for mp_italy_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 6027, 38306, 0.509804, 0.54902, 0.588236, 0.91, 0,
		0.690197, 0.733334, 0.792157, ( -0.0355, -0.939, 0.34 ),
		25, 75, 3.07, 0.390625, 0, 90 );
	VisionSetNaked( "mp_italy_sh", 0 );
}
