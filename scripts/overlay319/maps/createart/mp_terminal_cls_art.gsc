// r1xo independent 3.19 map-art wrapper for mp_terminal_cls.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 510.545, 5560.9, 0.654902, 0.77255, 0.858824, 0.45, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0.460938, 44.5397, 86.3625 );
	VisionSetNaked( "mp_terminal_cls", 0 );
}
