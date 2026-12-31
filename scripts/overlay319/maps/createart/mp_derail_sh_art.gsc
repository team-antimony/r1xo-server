// r1xo independent 3.19 map-art wrapper for mp_derail_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1001, 9240.96, 0.788236, 0.87451, 1, 0.99582, 0,
		1, 0.992157, 0.992157, ( 1, 0.110764, 0.108179 ),
		9.4644, 56.2518, 0.81134, 0.29788, 41.7195, 71.3882 );
	VisionSetNaked( "mp_derail_sh", 0 );
}
