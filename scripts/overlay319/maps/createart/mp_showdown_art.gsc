// r1xo independent 3.19 map-art wrapper for mp_showdown.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 512, 2952, 0.62353, 0.596079, 0.517648, 1, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0.734375, 18, 90 );
	VisionSetNaked( "mp_showdown", 0 );
}
