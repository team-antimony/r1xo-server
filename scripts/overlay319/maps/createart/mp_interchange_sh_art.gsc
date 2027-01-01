// r1xo independent 3.19 map-art wrapper for mp_interchange_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 921, 3727, 0.505883, 0.509804, 0.521569, 1, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0, 0, 90 );
	VisionSetNaked( "mp_interchange_sh", 0 );
}
