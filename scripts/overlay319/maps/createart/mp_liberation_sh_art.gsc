// r1xo independent 3.19 map-art wrapper for mp_liberation_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1053.84, 23677.5, 0.568628, 0.701961, 0.827451, 0.135068, 0,
		1, 0.960785, 0.878432, ( -0.0564, 0.347, 0.936 ),
		0, 63.15, 0.1, 0, 0, 90 );
	VisionSetNaked( "mp_liberation_sh", 0 );
}
