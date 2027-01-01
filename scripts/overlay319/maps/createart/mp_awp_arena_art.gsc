// r1xo independent 3.19 map-art wrapper for mp_awp_arena.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1078, 19635.8, 0.670589, 0.807844, 1, 1, 0,
		1, 0.607844, 0.113726, ( 1, 0.110764, 0.108179 ),
		9.4644, 56.2518, 5.99168, 0.28457, 50.8077, 73.289 );
	VisionSetNaked( "mp_awp_arena", 0 );
}
