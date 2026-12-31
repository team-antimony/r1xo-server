// r1xo independent 3.19 map-art wrapper for mp_rust_long.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 512, 2832, 0.54902, 0.466667, 0.380393, 0.5, 0, 1, 75, 80 );
	VisionSetNaked( "mp_rust_long", 0 );
}
