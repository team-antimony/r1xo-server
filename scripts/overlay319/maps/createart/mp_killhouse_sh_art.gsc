// r1xo independent 3.19 map-art wrapper for mp_killhouse_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 475, 7000, 0.37255, 0.509804, 0.509804, 0.209564, 0,
		0.741177, 0.784314, 0.862746, ( 0.262241, 0.859253, 0.439219 ),
		0, 60.9776, 0.371848, 0, 0, 90 );
	VisionSetNaked( "mp_killhouse_sh", 0 );
}
