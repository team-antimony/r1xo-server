// r1xo independent 3.19 map-art wrapper for mp_backlot_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1536, 4097, 0.639216, 0.560785, 0.345099, 0.320313, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 1, 45, 80 );
	VisionSetNaked( "mp_backlot_sh", 0 );
}
