// r1xo independent 3.19 map-art wrapper for mp_strike_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 495, 66666, 0.560785, 0.854902, 0.988236, 0.31272, 0,
		0.458824, 0.737255, 1, ( -0.262385, -0.763411, 0.590218 ),
		0, 180, 1.1858, 0, 18.8208, 0.641683 );
	VisionSetNaked( "mp_strike_sh", 0 );
}
