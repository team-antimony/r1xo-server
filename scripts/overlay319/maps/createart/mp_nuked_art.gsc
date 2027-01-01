// r1xo independent 3.19 map-art wrapper for mp_nuked.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 555, 7253, 0.542157, 0.576471, 0.611765, 0.25, 0,
		1.0, 0.937255, 0.819608, ( -0.666079, -0.524775, 0.530048 ),
		40, 60, 1, 0.7, 60, 80 );
	VisionSetNaked( "mp_nuked", 0 );
}
