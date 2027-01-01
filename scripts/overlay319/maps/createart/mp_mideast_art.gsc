// r1xo independent 3.19 map-art wrapper for mp_mideast.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1100, 10000, 0.850981, 0.878432, 0.94902, 1, 0, 0, 0, 90 );
	VisionSetNaked( "mp_mideast", 0 );
}
