// r1xo independent 3.19 map-art wrapper for mp_mogadishu_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 3556.48, 1811.95, 0.811765, 0.74902, 0.635295, 0.291455, 0,
		0.49804, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 0, 0.0605098, -90, 180 );
	VisionSetNaked( "mp_mogadishu_sh", 0 );
}
