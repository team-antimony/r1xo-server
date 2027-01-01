// r1xo independent 3.19 map-art wrapper for mp_abandon_sh_mk.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 531.024, 4571.55, 0.207844, 0.215687, 0.278432, 0.302374, 0,
		0.486275, 0.266667, 0.262746, ( 1, -0.746559, 0.105169 ),
		0.726707, 109.921, 1, 1, 72.5858, 87.6471 );
	VisionSetNaked( "mp_abandon_sh_mk", 0 );
}
