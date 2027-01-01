// r1xo independent 3.19 map-art wrapper for mp_ambush_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 300, 4000, 0.741177, 0.62353, 0.505883, 0.705168, 0, 1, 58, 120 );
	VisionSetNaked( "mp_ambush_sh", 0 );
}
