// r1xo independent 3.19 map-art wrapper for mp_subbase_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 400, 5233.4, 0.525491, 0.552942, 0.57255, 0.322, 0,
		0.94902, 0.870589, 0.670589, ( -0.693325, -0.704178, 0.153081 ),
		2, 36.7513, 0.391181, 0, 0, 90 );
	VisionSetNaked( "mp_subbase_sh", 0 );
}
