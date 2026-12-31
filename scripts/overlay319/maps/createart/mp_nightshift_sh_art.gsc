// r1xo independent 3.19 map-art wrapper for mp_nightshift_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1024, 10241, 0.607844, 0.709804, 0.866667, 0.6, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 1, 0, 90 );
	VisionSetNaked( "mp_nightshift_sh", 0 );
}
