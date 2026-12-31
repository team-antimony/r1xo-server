// r1xo independent 3.19 map-art wrapper for mp_fallen_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1034.32, 14869, 0.47451, 0.537255, 0.54902, 0.313545, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 0, 0, 0, 90 );
	VisionSetNaked( "mp_fallen_sh", 0 );
}
