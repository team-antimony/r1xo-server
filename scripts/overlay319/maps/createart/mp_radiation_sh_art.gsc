// r1xo independent 3.19 map-art wrapper for mp_radiation_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 128, 6100, 0.325491, 0.501961, 0.627451, 0.460806, 0, 1, 0, 90 );
	VisionSetNaked( "mp_radiation_sh", 0 );
}
