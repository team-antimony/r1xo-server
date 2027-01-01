// r1xo independent 3.19 map-art wrapper for mp_district.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1024, 5000, 0.501961, 0.501961, 0.501961, 0.710938, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 1, 0, 90 );
	VisionSetNaked( "mp_district", 0 );
}
