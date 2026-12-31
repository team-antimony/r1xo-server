// r1xo independent 3.19 map-art wrapper for mp_bootleg_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 541, 5000, 0.509804, 0.560785, 0.568628, 1, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 0, 0, 0, 90 );
	VisionSetNaked( "mp_bootleg_sh", 0 );
}
