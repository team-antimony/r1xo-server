// r1xo independent 3.19 map-art wrapper for mp_overwatch_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 10240, 74632, 0.501961, 0.501961, 0.501961, 1, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0.492188, 48, 90 );
	VisionSetNaked( "mp_overwatch_sh", 0 );
}
