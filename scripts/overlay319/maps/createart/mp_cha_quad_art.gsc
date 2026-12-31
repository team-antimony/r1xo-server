// r1xo independent 3.19 map-art wrapper for mp_cha_quad.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1144.99, 8474.74, 0.839216, 0.850981, 0.870589, 0.48, 0, 0.88, 13, 86 );
	VisionSetNaked( "mp_cha_quad", 0 );
}
