// r1xo independent 3.19 map-art wrapper for mp_mission_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1024, 5000, 0.513726, 0.439216, 0.305883, 1, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0.695313, 66, 86 );
	VisionSetNaked( "mp_mission_sh", 0 );
}
