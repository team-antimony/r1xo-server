// r1xo independent 3.19 map-art wrapper for mp_arkaden_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1550, 13965, 0.631373, 0.69804, 0.721569, 0.264091, 0,
		0.850981, 0.741177, 0.611765, ( 0.230612, 0.972645, 0.0277892 ),
		0, 69, 0.96, 0, 0, 90 );
	VisionSetNaked( "mp_arkaden_sh", 0 );
}
