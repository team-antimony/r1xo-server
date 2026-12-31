// r1xo independent 3.19 map-art wrapper for mp_firingrange.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 460, 5984, 0.454902, 0.490197, 0.537255, 0.359375, 0, 0.55, 70, 75 );
	VisionSetNaked( "mp_firingrange", 0 );
}
