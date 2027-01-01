// r1xo independent 3.19 map-art wrapper for mp_dwarf_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 23100, 130513, 0.701961, 0.792157, 0.890197, 0.03047, 0,
		0.89804, 0.89804, 0.850981, ( 0.405204, 1, 0.832407 ),
		0, 117.207, 1, 1, 15.8447, 69.5624 );
	VisionSetNaked( "mp_dwarf_sh", 0 );
}
